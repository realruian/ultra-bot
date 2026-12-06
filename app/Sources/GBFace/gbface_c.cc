// gb_face.cc 的 C 包装：画进 RGB565（和板子同一条路），再转成 RGBA 给 App
#include "gbface_c.h"
#include "gb_face.h"
#include <vector>

namespace bloub { const Pt* TearShape(int& n) { n = 0; return nullptr; } }   // gb 表情用不到「!」水滴（同 face-gb/shim.cc）

struct GbfPlayer { gb::Player pl; std::vector<uint16_t> buf; };

extern "C" {
int gbf_load(const uint8_t* data, size_t size) { return gb::LoadBlob(data, size) ? 1 : 0; }
void* gbf_new(void) { return new GbfPlayer(); }
void gbf_free(void* p) { delete static_cast<GbfPlayer*>(p); }
void gbf_set(void* p, int state, float now) {
    if (state < 0 || state >= (int)gb::S::Count) state = 0;
    static_cast<GbfPlayer*>(p)->pl.Set((gb::S)state, now);
}
void gbf_draw(void* p, float now, int size, uint8_t* rgba, uint32_t bg, uint32_t eye) {
    auto* g = static_cast<GbfPlayer*>(p);
    g->buf.assign((size_t)size * size, 0);
    // 和 play.cc / 板子一样按 466 圆屏的界面坐标算（球 240、能画到 227），再按 unit 放大到缓冲区；
    // 球比屏大一点 = 满屏是底色、眼睛挖空，App 外面再裁成圆
    const float half = size / 2.0f, unit = size / 462.0f;
    g->pl.Advance(now, 240, 227);
    g->pl.Draw(g->buf.data(), size, size, size, bloub::Rect{0, 0, size - 1, size - 1}, half, half, unit, bg, eye);
    for (size_t i = 0; i < (size_t)size * size; i++) {
        uint16_t c = g->buf[i];
        uint8_t r = (c >> 11) & 31, gg = (c >> 5) & 63, b = c & 31;
        rgba[i * 4 + 0] = (uint8_t)((r << 3) | (r >> 2));
        rgba[i * 4 + 1] = (uint8_t)((gg << 2) | (gg >> 4));
        rgba[i * 4 + 2] = (uint8_t)((b << 3) | (b >> 2));
        rgba[i * 4 + 3] = 255;
    }
}
}
