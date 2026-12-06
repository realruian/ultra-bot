// 声音：列设备、截某个 App 的声音（进程 tap，macOS 14.4+）、往某个输出设备放声音
//
// 坑：截系统声音必须由带 NSAudioCaptureUsageDescription 的 App 申请，
// 从终端直接跑截到的全是静音且不报错；第一次打开 BlackHole 会弹麦克风授权。

import AVFoundation
import CoreAudio
import Foundation

public enum Audio {
    static func addr(_ sel: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func objectList(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector,
                           _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
        var a = addr(sel, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(obj, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &ids)
        return ids
    }

    static func stringProp(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
        var a = addr(sel)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &value) == noErr, let v = value else { return "" }
        return v.takeRetainedValue() as String
    }

    static func channelCount(_ dev: AudioObjectID, _ scope: AudioObjectPropertyScope) -> Int {
        var a = addr(kAudioDevicePropertyStreamConfiguration, scope)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(dev, &a, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: 16)
        defer { raw.deallocate() }
        AudioObjectGetPropertyData(dev, &a, 0, nil, &size, raw)
        let list = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return list.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    public struct Device { public let id: AudioObjectID; public let name: String; public let uid: String; public let ins: Int; public let outs: Int }

    public static func devices() -> [Device] {
        objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices).map {
            Device(id: $0, name: stringProp($0, kAudioObjectPropertyName), uid: stringProp($0, kAudioDevicePropertyDeviceUID),
                   ins: channelCount($0, kAudioObjectPropertyScopeInput), outs: channelCount($0, kAudioObjectPropertyScopeOutput))
        }
    }

    public struct Process { public let id: AudioObjectID; public let pid: pid_t; public let bundle: String; public let running: Bool }

    public static func processes() -> [Process] {
        objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList).map { p in
            var pid: pid_t = 0
            var a = addr(kAudioProcessPropertyPID)
            var size = UInt32(MemoryLayout<pid_t>.size)
            AudioObjectGetPropertyData(p, &a, 0, nil, &size, &pid)
            var running: UInt32 = 0
            var b = addr(kAudioProcessPropertyIsRunningOutput)
            size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(p, &b, 0, nil, &size, &running)
            return Process(id: p, pid: pid, bundle: stringProp(p, kAudioProcessPropertyBundleID), running: running != 0)
        }
    }

    /// 某个 App（按 bundle 前缀）此刻正在用哪些输入设备录音，返回设备名；没在录音返回空数组。
    /// 用来查 Grok Bot 通话时的麦克风是不是 BlackHole：它自己的设置里存的是打乱过的设备号，读不出来，
    /// 但系统知道每个进程正在用哪个设备（2026-11-30 实测：通话中返回 ["BlackHole 2ch"]）。
    public static func inputDevicesInUse(bundlePrefix: String) -> [String] {
        var names: [String] = []
        for p in objectList(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyProcessObjectList) {
            guard stringProp(p, kAudioProcessPropertyBundleID).hasPrefix(bundlePrefix) else { continue }
            var running: UInt32 = 0
            var a = addr(kAudioProcessPropertyIsRunningInput)
            var size = UInt32(MemoryLayout<UInt32>.size)
            AudioObjectGetPropertyData(p, &a, 0, nil, &size, &running)
            guard running != 0 else { continue }
            names += objectList(p, kAudioProcessPropertyDevices, kAudioObjectPropertyScopeInput)
                .map { stringProp($0, kAudioObjectPropertyName) }
        }
        return names
    }

    public static func hasDevice(named name: String) -> Bool {
        devices().contains { $0.name.localizedCaseInsensitiveContains(name) }
    }

    static func defaultOutputUID() -> String {
        var a = addr(kAudioHardwarePropertyDefaultSystemOutputDevice)
        var dev = AudioObjectID(0)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &dev)
        return stringProp(dev, kAudioDevicePropertyDeviceUID)
    }
}

struct BridgeError: LocalizedError {
    let errorDescription: String?
    init(_ msg: String) { errorDescription = msg }
}

/// 截某个 App 的声音。bundlePrefix 为 "*" 时截全部进程。onBuffer 在 tap 自己的队列上回调，buffer 只在回调内有效。
public final class AppTap {
    private var tapID = AudioObjectID(0)
    private var aggID = AudioObjectID(0)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "xiaoyuan.tap")
    public let format: AVAudioFormat

    public init(bundlePrefix: String, mute: Bool, onBuffer: @escaping (AVAudioPCMBuffer) -> Void) throws {
        let desc: CATapDescription
        if bundlePrefix == "*" {
            desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        } else {
            let procs = Audio.processes().filter { $0.bundle.hasPrefix(bundlePrefix) }
            guard !procs.isEmpty else { throw BridgeError("没有 \(bundlePrefix) 的声音进程") }
            desc = CATapDescription(stereoMixdownOfProcesses: procs.map { $0.id })
        }
        desc.uuid = UUID()
        desc.isPrivate = true
        desc.muteBehavior = mute ? .mutedWhenTapped : .unmuted
        var err = AudioHardwareCreateProcessTap(desc, &tapID)
        guard err == noErr else { throw BridgeError("建 tap 失败 \(err)") }

        var fmtAddr = Audio.addr(kAudioTapPropertyFormat)
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        AudioObjectGetPropertyData(tapID, &fmtAddr, 0, nil, &size, &asbd)
        guard let f = AVAudioFormat(streamDescription: &asbd) else {
            AudioHardwareDestroyProcessTap(tapID)
            throw BridgeError("读不到 tap 格式")
        }
        format = f

        let outUID = Audio.defaultOutputUID()
        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "xiaoyuan-tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        err = AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID)
        guard err == noErr else {
            AudioHardwareDestroyProcessTap(tapID)
            throw BridgeError("建聚合设备失败 \(err)")
        }
        let fmt = format
        err = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, queue) { _, inData, _, _, _ in
            guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, bufferListNoCopy: inData, deallocator: nil) else { return }
            onBuffer(buf)
        }
        guard err == noErr, let pid = procID else {
            AudioHardwareDestroyAggregateDevice(aggID)
            AudioHardwareDestroyProcessTap(tapID)
            throw BridgeError("建 IOProc 失败 \(err)")
        }
        AudioDeviceStart(aggID, pid)
    }

    public func stop() {
        if let pid = procID {
            AudioDeviceStop(aggID, pid)
            AudioDeviceDestroyIOProcID(aggID, pid)
            procID = nil
            queue.sync {}
        }
        if aggID != 0 { AudioHardwareDestroyAggregateDevice(aggID); aggID = 0 }
        if tapID != 0 { AudioHardwareDestroyProcessTap(tapID); tapID = 0 }
    }

    deinit { stop() }
}

/// 往某个输出设备放声音（名字里包含 deviceName 的第一个输出设备）。
/// 放音引擎要用主线程：调用方不能把主线程堵住（App 里主线程本来就空着）。
///
/// 2026-11-30：Mac 的声音设备一变（iPhone 连续互通麦克风出现、耳机连上等），系统会把 AVAudioEngine 停掉，
/// 不报错。以前引擎只在启动时开一次，停了以后写进 BlackHole 的全是静音 → Grok 听不到人说话，
/// 只说一句开场白就不再回应，要重启 App 才好。现在每次放音前检查，停了就重新绑 BlackHole、重开。
/// 2026-12-02：AirPods 连上 / 断开时，系统把引擎的输出**改到新的默认输出**，引擎照常在跑、也不发配置变更通知 →
/// 板子收到的人声从 Mac 扬声器 / AirPods 放出来（板子麦克风再收进去就是回声），BlackHole 里没声音、Grok 听不到。
/// 所以放音前还要看输出单元当前绑的是不是 BlackHole，不是就绑回去。
public final class DevicePlayer {
    // 2026-12-02：输出被系统改走后，在原引擎上 stop → 重绑设备 → start，日志说成功、读设备也是 BlackHole，
    // 实际一点声音都不出（录 BlackHole 全是 0，Grok 一句也听不到）。所以出问题就整套引擎扔掉重建。
    private var engine = AVAudioEngine()
    private var player = AVAudioPlayerNode()
    public let format: AVAudioFormat
    let deviceName: String
    private var configChanged = false
    private var lastRestartTry = Date.distantPast
    private var boundID: AudioObjectID = 0
    private var observer: NSObjectProtocol?
    /// 引擎被系统停掉、重开时回调（给桥写日志）
    public var onRestart: ((String) -> Void)?
    /// 12-03 审查：排队等着放的声音上限（秒）。手表的声音 WiFi 卡一下后会一起涌来，以前全排上慢慢放，
    /// 多出来的延迟一直留到挂断（Grok 一直晚半拍听到）。超过上限就丢掉新来的，等队列放下去再收
    public var maxQueued: Double = 0.3
    /// 开始丢的时候回调一次（给桥写日志），参数是当时排着的秒数
    public var onDrop: ((Double) -> Void)?
    private let qLock = NSLock()
    private var queuedFrames: Int64 = 0
    private var gen = 0          // flush / 重建后，旧的放完回调不再扣数
    private var dropping = false

    public init(deviceName: String, format: AVAudioFormat) throws {
        self.format = format
        self.deviceName = deviceName
        try build()
    }

    deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
    }

    /// 新建引擎 + 播放节点，绑到 BlackHole，开始播放
    private func build() throws {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        engine.stop()
        let e = AVAudioEngine()
        let p = AVAudioPlayerNode()
        guard let dev = Audio.devices().first(where: { $0.outs > 0 && $0.name.localizedCaseInsensitiveContains(deviceName) }) else {
            throw BridgeError("找不到输出设备 \(deviceName)")
        }
        var devID = dev.id
        guard let unit = e.outputNode.audioUnit,
              AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                   &devID, UInt32(MemoryLayout<AudioObjectID>.size)) == noErr else {
            throw BridgeError("切换输出设备失败")
        }
        e.attach(p)
        e.connect(p, to: e.mainMixerNode, format: format)
        try e.start()
        p.play()
        engine = e
        player = p
        boundID = dev.id
        qLock.lock(); gen += 1; queuedFrames = 0; dropping = false; qLock.unlock()
        configChanged = false
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: e, queue: nil) { [weak self] _ in
            self?.configChanged = true
        }
    }

    /// 输出单元现在实际绑的设备（读不到返回 0）
    private func currentDevice() -> AudioObjectID {
        guard let unit = engine.outputNode.audioUnit else { return 0 }
        var dev: AudioObjectID = 0
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &dev, &size) == noErr else { return 0 }
        return dev
    }

    /// 引擎停了、设备变过、或输出被系统改到别的设备，就整套重建；1 秒内最多试一次
    private func ensureRunning() {
        let cur = currentDevice()
        let moved = cur != 0 && cur != boundID
        guard configChanged || moved || !engine.isRunning || !player.isPlaying else { return }
        guard Date().timeIntervalSince(lastRestartTry) > 1 else { return }
        lastRestartTry = Date()
        let movedTo = moved ? (Audio.devices().first(where: { $0.id == cur })?.name ?? "设备 \(cur)") : ""
        let why = moved ? "输出被系统改到了「\(movedTo)」" : (configChanged ? "声音设备变了" : "放音引擎停了")
        do {
            try build()
            onRestart?("\(why)，已重建放音引擎、重新打开 \(deviceName)")
        } catch {
            onRestart?("\(why)，重开 \(deviceName) 失败：\(error.localizedDescription)")
        }
    }

    public func schedule(_ buf: AVAudioPCMBuffer, completion: (() -> Void)? = nil) {
        ensureRunning()
        let n = Int64(buf.frameLength)
        let limit = Int64(maxQueued * format.sampleRate)
        qLock.lock()
        let queued = queuedFrames
        if queued + n > limit && queued > 0 {
            let first = !dropping
            dropping = true
            qLock.unlock()
            if first { onDrop?(Double(queued) / format.sampleRate) }
            return
        }
        dropping = false
        queuedFrames += n
        let g = gen
        qLock.unlock()
        player.scheduleBuffer(buf) { [weak self] in
            if let self {
                self.qLock.lock()
                if self.gen == g { self.queuedFrames = max(0, self.queuedFrames - n) }
                self.qLock.unlock()
            }
            completion?()
        }
    }

    /// 丢掉还没放的声音（接通 / 挂断时调，免得上一通积压的话带进下一通）
    public func flush() {
        qLock.lock(); gen += 1; queuedFrames = 0; dropping = false; qLock.unlock()
        player.stop()
        player.play()
    }
}
