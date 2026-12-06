// superbot 12-03：Grok Bot 客户端的头像动画（0.78.1，RongleCat/grok-bot-avatar-engine 提取的渲染器）。
//
// 动画在 Mac 上用客户端自己的引擎逐帧算好、导出成轮廓（表情导出工具，未开源），
// 烧在 assets 分区偏移 6MB 处（绝对地址 0x1000000）。板子这边只负责：按状态挑帧、换状态时眨一下眼遮住跳变、
// 按屏幕缩放、用 bloub 的光栅化画出来。数据不在（没烧）时 Ready() = false，表情退回 bloub。
//
// 配色：满屏的球 = 背景色（看不见），挖空的眼睛 = 眼睛色；球缩成小图形（三个点、「!」等）时图形渐变成眼睛色。
#pragma once

#include "bloub_render.h"

#include <cstddef>
#include <cstdint>

namespace gb {

// 设备用到的状态（名字和客户端状态表一致，导出时同一份列表）
enum class S : uint8_t {
    Idle, Listening, Thinking, Streaming, Sleeping, Waking, Bored, Drowsy, Happy, Excited, Laughing, Proud,
    Curious, Playful, Shy, Surprised, Suspicious, Angry, Confused, Sad, Scared, Approving, Orbit, Humming,
    Notifying, Dragging, Showcase, Alerting, Failed, Finished, Count
};

bool Load();   // 映射数据（开机调一次）
bool LoadBlob(const uint8_t* p, size_t size);  // 直接给数据（Mac 预览用）
bool Ready();

struct Bounds {
    float x1 = 1e9f, y1 = 1e9f, x2 = -1e9f, y2 = -1e9f;
    bool Empty() const { return x2 < x1; }
};

class Player {
public:
    // 想要的状态。和现在不同就眨一下眼换过去（0.18 秒）
    void Set(S s, float now);
    S state() const { return cur_; }
    float Age(float now) const { return now - start_; }  // 现在这个状态放了多久
    static float Duration(S s);                          // 录了多长（循环一遍）
    // 每帧开头调一次：挑帧、算缩放。ball = 球半径（像素），fit = 能画到的半径
    void Advance(float now, float ball, float fit);
    // 眼睛跟手指：偏移（像素，按球半径的比例给）
    void SetGaze(float gx, float gy) { gaze_tx_ = gx; gaze_ty_ = gy; }
    void Rebase(float shift) { start_ -= shift; trans_t0_ -= shift; }
    // 这一帧画到的范围（ox, oy = 球心；unit = 1 个缩放单位对应几像素，界面坐标传 1、原生图传 k）
    Bounds Measure(float ox, float oy, float unit) const;
    void Draw(uint16_t* buf, int stride, int w, int h, const bloub::Rect& clip, float ox, float oy, float unit,
              uint32_t bg, uint32_t eye) const;

private:
    S cur_ = S::Idle, next_ = S::Idle;
    float start_ = 0;
    bool trans_ = false;
    float trans_t0_ = 0;
    const uint8_t* frame_ = nullptr;
    float squash_ = 1;      // 眨眼遮挡：眼睛（白的东西）竖向压扁
    float k_ = 0;           // 客户端像素 → 屏幕像素
    float gx_ = 0, gy_ = 0, gaze_tx_ = 0, gaze_ty_ = 0;
    template <class F> void ForEach(float ox, float oy, float unit, F&& f) const;
};

}  // namespace gb
