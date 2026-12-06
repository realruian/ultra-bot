#!/usr/bin/env python3
"""
不接 Jarvis，假装成服务器测 GVB 桥：开始通话 → 放一句测试语音 → 收 Jarvis 的回答存成 wav → 挂断。

用法（Jarvis App 要开着，它里面带接线桥）：
  python3 test-bridge.py [要说的话] [输出.wav]
默认说"Jarvis，我是田哥，现在在测试，你听得清吗？简单回我一句就行。"，回答存到 /tmp/gvb-test-reply.wav。
测试语音用 macOS say 合成，发音不一定准，不影响测通路。
"""
import json
import os
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave

TEXT = sys.argv[1] if len(sys.argv) > 1 else "Jarvis，我是田哥，现在在测试，你听得清吗？简单回我一句就行。"
OUT = sys.argv[2] if len(sys.argv) > 2 else "/tmp/gvb-test-reply.wav"
WAIT_REPLY_S = 30

# 合成测试语音，转成 16k 单声道 s16le（和 Jarvis 上行一样）
tmp = tempfile.mkdtemp(prefix="gvb-test-")
aiff, pcm = os.path.join(tmp, "q.aiff"), os.path.join(tmp, "q.pcm")
subprocess.run(["say", "-v", "Tingting", "-r", "190", "-o", aiff, TEXT], check=True)
subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", aiff,
                "-ac", "1", "-ar", "16000", "-f", "s16le", pcm], check=True)
question = open(pcm, "rb").read()

s = socket.create_connection(("127.0.0.1", 47800))
lock = threading.Lock()


def send(kind: bytes, payload: bytes = b""):
    with lock:
        s.sendall(kind + struct.pack(">I", len(payload)) + payload)


got = bytearray()
events = []
t0 = time.time()


def recv_exact(n):
    buf = b""
    while len(buf) < n:
        c = s.recv(n - len(buf))
        if not c:
            raise ConnectionError
        buf += c
    return buf


def reader():
    try:
        while True:
            head = recv_exact(5)
            body = recv_exact(struct.unpack(">I", head[1:])[0])
            if head[:1] == b"A":
                got.extend(body)
            else:
                ev = json.loads(body)
                events.append(ev)
                print(f"{time.time() - t0:5.1f}s  事件 {ev}", flush=True)
    except (ConnectionError, OSError):
        pass


threading.Thread(target=reader, daemon=True).start()
send(b"S", json.dumps({"bot": "Jarvis"}, ensure_ascii=False).encode())
while not any(e.get("event") in ("call_started", "error") for e in events) and time.time() - t0 < 15:
    time.sleep(0.1)
if not any(e.get("event") == "call_started" for e in events):
    sys.exit("没接通，看上面的事件和 GVB 日志")


def stream(seconds, data=b""):
    """按实时速度每 20ms 发一包（640 字节），data 发完就发静音"""
    end, i = time.time() + seconds, 0
    while time.time() < end:
        chunk = data[i:i + 640].ljust(640, b"\0")
        i += 640
        send(b"A", chunk)
        time.sleep(0.02)


stream(4)  # 等开场白
print(f"{time.time() - t0:5.1f}s  开始说话：{TEXT}", flush=True)
stream(len(question) / 32000 + 0.1, question)
stream(WAIT_REPLY_S)
send(b"H")
time.sleep(3)
s.close()

with wave.open(OUT, "wb") as w:
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(24000)
    w.writeframes(bytes(got))
print(f"收到 Jarvis 声音 {len(got) / 48000:.1f} 秒 → {OUT}")
