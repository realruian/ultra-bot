// bloub 一帧的光栅化：把引擎输出的 Frame 画进 RGB565 缓冲区。
// 不依赖 LVGL —— 板子（eyes_display.cc）和 Mac 上的预览工具（tools/face-preview）共用这一份，
// 所以预览图和板子上的画面是同一套代码画出来的。
#pragma once

#include "bloub_engine.h"

#include <cstdint>

namespace bloub {

struct Rect {
    int x1, y1, x2, y2;  // 含两端
};

struct Palette {
    uint32_t bg;     // 背景
    uint32_t ball;   // 带脸的小球
    uint32_t eye;    // 眼睛
    uint32_t glyph;  // 没有脸时的形状（思考的点、“!”、睡觉的小点、粒子）
    uint32_t notif;  // 通知小蓝点
};

uint16_t To565(uint32_t rgb);
uint32_t Mix(uint32_t a, uint32_t b, float t);  // a → b，t 0..1

// superbot 12-03（Grok 客户端表情用）：clip 清成 color；几条轮廓（缓冲区坐标）一起按非零规则填
void ClearRect(uint16_t* buf, int stride, const Rect& clip, uint32_t color);
void FillContours(uint16_t* buf, int stride, int w, int h, const Rect& clip, const Pt* const* cs, const int* ns, int nc,
                  uint32_t color, float alpha);

// 先把 clip 区域清成背景色，再画这一帧（只画 clip 以内）。(ox, oy) = 球心在缓冲区里的位置。
void RenderFrame(const Frame& f, uint16_t* buf, int stride, int w, int h, const Rect& clip,
                 float ox, float oy, float ball_radius, const Palette& pal);

}  // namespace bloub
