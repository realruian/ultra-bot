// bloub 一帧的光栅化（板子和 Mac 预览共用）：4 条子扫描线 + 横向精确覆盖率的抗锯齿多边形填充
// 固件整体按体积优化（-Os）；这两个文件是每帧都跑的浮点密集代码，单独按速度优化
#pragma GCC optimize("O2")

#include "bloub_render.h"

#include <algorithm>
#include <cmath>
#include <cstring>

namespace bloub {

namespace {

// ---------------- 光栅化：4 条子扫描线 + 横向精确覆盖率的抗锯齿多边形填充 ----------------

struct Paint {
    uint32_t color = 0;
    bool gradient = false;
    float x1 = 0, y1 = 0, dx = 0, dy = 0, inv_len2 = 0;
    uint32_t stops[3] = {0, 0, 0};

    static Paint Solid(uint32_t c) {
        Paint p;
        p.color = c;
        return p;
    }
    static Paint Linear(float x1, float y1, float x2, float y2, const uint32_t s[3]) {
        Paint p;
        p.gradient = true;
        p.x1 = x1;
        p.y1 = y1;
        p.dx = x2 - x1;
        p.dy = y2 - y1;
        float l2 = p.dx * p.dx + p.dy * p.dy;
        p.inv_len2 = l2 > 1e-6f ? 1.0f / l2 : 0;
        memcpy(p.stops, s, sizeof(p.stops));
        return p;
    }
    uint32_t At(float x, float y) const {
        if (!gradient) return color;
        float t = ((x - x1) * dx + (y - y1) * dy) * inv_len2;
        t = t < 0 ? 0 : (t > 1 ? 1 : t);
        uint32_t a, b;
        float k;
        if (t < 0.5f) { a = stops[0]; b = stops[1]; k = t * 2; }
        else { a = stops[1]; b = stops[2]; k = (t - 0.5f) * 2; }
        auto ch = [&](int s) {
            float va = (a >> s) & 0xFF, vb = (b >> s) & 0xFF;
            return ((uint32_t)(va + (vb - va) * k) & 0xFF) << s;
        };
        return ch(16) | ch(8) | ch(0);
    }
};

inline uint16_t To565Impl(uint32_t c) {
    return (uint16_t)(((c >> 8) & 0xF800) | ((c >> 5) & 0x07E0) | ((c >> 3) & 0x001F));
}

inline void BlendPx(uint16_t* p, uint32_t rgb, int a /*0..256*/) {
    if (a >= 256) {
        *p = To565Impl(rgb);
        return;
    }
    uint16_t d = *p;
    int dr = (d >> 11) & 31, dg = (d >> 5) & 63, db = d & 31;
    int sr = (rgb >> 19) & 31, sg = (rgb >> 10) & 63, sb = (rgb >> 3) & 31;
    dr += ((sr - dr) * a) >> 8;
    dg += ((sg - dg) * a) >> 8;
    db += ((sb - db) * a) >> 8;
    *p = (uint16_t)((dr << 11) | (dg << 5) | db);
}

uint32_t MixColor(uint32_t a, uint32_t b, float t) {
    auto ch = [&](int s) {
        float va = (a >> s) & 0xFF, vb = (b >> s) & 0xFF;
        return ((uint32_t)(va + (vb - va) * t) & 0xFF) << s;
    };
    return ch(16) | ch(8) | ch(0);
}

class Raster {
public:
    Raster(uint16_t* buf, int stride, int w, int h, const Rect& clip, float ox, float oy)
        : buf_(buf), stride_(stride), w_(w), h_(h), clip_(clip), ox_(ox), oy_(oy) {}

    void Clear(uint32_t color) {
        uint16_t c = To565Impl(color);
        for (int y = clip_.y1; y <= clip_.y2; y++) {
            uint16_t* row = buf_ + y * stride_;
            for (int x = clip_.x1; x <= clip_.x2; x++) row[x] = c;
        }
    }

    // pts 是以球心为原点的像素坐标；非零环绕规则
    void Fill(const Pt* pts, int n, const Paint& paint, float alpha) { FillMulti(&pts, &n, 1, paint, alpha); }

    // 多条轮廓一起填（非零环绕：反向的内圈 = 挖空，光环用）。superbot 12-03 加
    void FillMulti(const Pt* const* cs, const int* ns, int nc, const Paint& paint, float alpha) {
        if (alpha <= 0.004f) return;
        float minx = 1e9f, maxx = -1e9f, miny = 1e9f, maxy = -1e9f;
        for (int c = 0; c < nc; c++) {
            for (int i = 0; i < ns[c]; i++) {
                float x = cs[c][i].x + ox_, y = cs[c][i].y + oy_;
                minx = std::min(minx, x); maxx = std::max(maxx, x);
                miny = std::min(miny, y); maxy = std::max(maxy, y);
            }
        }
        if (minx > maxx) return;
        int x0 = std::max<int>(clip_.x1, (int)floorf(minx));
        int x1 = std::min<int>(std::min(clip_.x2, kMaxW - 2), (int)ceilf(maxx));
        int y0 = std::max<int>(clip_.y1, (int)floorf(miny));
        int y1 = std::min<int>(clip_.y2, (int)ceilf(maxy));
        if (x0 > x1 || y0 > y1) return;
        int alpha256 = (int)(alpha * 256 + 0.5f);

        // 每条边预先算好 y 范围和斜率：扫描时只做乘法（ESP32-S3 上浮点除法很慢）
        int ne = 0;
        for (int c = 0; c < nc; c++) {
          const Pt* pts = cs[c];
          const int n = ns[c];
          if (n < 3) continue;
          for (int i = 0; i < n && ne < kMaxEdges; i++) {
            const Pt& a = pts[i];
            const Pt& b = pts[i + 1 == n ? 0 : i + 1];
            if (a.y == b.y) continue;
            Edge& e = edges_[ne++];
            bool up = a.y < b.y;
            e.ymin = up ? a.y : b.y;
            e.ymax = up ? b.y : a.y;
            e.xmin = up ? a.x : b.x;
            e.slope = (b.x - a.x) / (b.y - a.y);
            e.dir = up ? 1 : -1;
          }
        }

        for (int y = y0; y <= y1; y++) {
            int lo = x1 + 1, hi = x0 - 1;
            for (int s = 0; s < 4; s++) {
                float sy = y + (s + 0.5f) * 0.25f - oy_;
                int nx = 0;
                for (int i = 0; i < ne; i++) {
                    const Edge& e = edges_[i];
                    if (sy < e.ymin || sy >= e.ymax) continue;
                    if (nx >= kMaxX) break;
                    xs_[nx] = e.xmin + (sy - e.ymin) * e.slope + ox_;
                    dir_[nx] = e.dir;
                    nx++;
                }
                // 插入排序（交点很少）
                for (int i = 1; i < nx; i++) {
                    float xv = xs_[i];
                    int dv = dir_[i], j = i - 1;
                    while (j >= 0 && xs_[j] > xv) {
                        xs_[j + 1] = xs_[j];
                        dir_[j + 1] = dir_[j];
                        j--;
                    }
                    xs_[j + 1] = xv;
                    dir_[j + 1] = dv;
                }
                int wind = 0;
                float start = 0;
                for (int i = 0; i < nx; i++) {
                    int before = wind;
                    wind += dir_[i];
                    if (before == 0 && wind != 0) start = xs_[i];
                    else if (before != 0 && wind == 0) AddSpan(start, xs_[i], x0, x1, lo, hi);
                }
            }
            if (lo > hi) continue;
            uint16_t* row = buf_ + y * stride_;
            for (int x = lo; x <= hi; x++) {
                float c = cov_[x];
                if (c <= 0) continue;
                cov_[x] = 0;
                if (c > 1) c = 1;
                int a = (int)(c * alpha256);
                if (a > 0) BlendPx(row + x, paint.At(x + 0.5f, y + 0.5f), a);
            }
        }
    }

    void Circle(float cx, float cy, float r, const Paint& paint, float alpha) {
        int n = std::clamp((int)(r * 0.9f), 16, 64);
        for (int i = 0; i < n; i++) {
            float a = (float)i / n * 6.2831853f;
            tmp_[i] = {cx + cosf(a) * r, cy + sinf(a) * r};
        }
        Fill(tmp_, n, paint, alpha);
    }

    Pt* tmp() { return tmp_; }

private:
    static constexpr int kMaxX = 64;
    static constexpr int kMaxEdges = 400;
    struct Edge {
        float ymin, ymax, xmin, slope;
        int dir;
    };
    static Edge edges_[kMaxEdges];
    uint16_t* buf_;
    int stride_, w_, h_;
    Rect clip_;
    float ox_, oy_;
    float xs_[kMaxX];
    int dir_[kMaxX];
    // superbot 12-03：原来 512，原生图 720 宽时 x≥512 写出界、踩坏旁边的数据 → 右眼斜条纹
    static constexpr int kMaxW = 1024;
    static float cov_[kMaxW];
    static Pt tmp_[400];

    void AddSpan(float xa, float xb, int x0, int x1, int& lo, int& hi) {
        const float w = 0.25f;
        xa = std::max(xa, (float)x0);
        xb = std::min(xb, (float)(x1 + 1));
        if (xb <= xa) return;
        int ia = (int)floorf(xa), ib = (int)floorf(xb);
        lo = std::min(lo, ia);
        hi = std::max(hi, std::min(ib, x1));
        if (ia == ib) {
            cov_[ia] += (xb - xa) * w;
            return;
        }
        cov_[ia] += (ia + 1 - xa) * w;
        for (int i = ia + 1; i < ib; i++) cov_[i] += w;
        if (ib <= x1) cov_[ib] += (xb - ib) * w;
    }
};
float Raster::cov_[Raster::kMaxW] = {0};
Pt Raster::tmp_[400];
Raster::Edge Raster::edges_[Raster::kMaxEdges];

// 胶囊（原版 capsulePath）按 2x2 矩阵变换后的轮廓
int CapsuleOutline(const bloub::RenderedEye& e, Pt* out) {
    float hw = std::max(e.w, 0.01f) / 2, hh = std::max(e.h, 0.01f) / 2;
    float r = std::min(hw, hh);
    const int steps = 10;
    const float cxs[4] = {hw - r, -(hw - r), -(hw - r), hw - r};
    const float cys[4] = {hh - r, hh - r, -(hh - r), -(hh - r)};
    int n = 0;
    for (int q = 0; q < 4; q++) {
        for (int i = 0; i <= steps; i++) {
            float a = (q + (float)i / steps) * 1.5707963f;
            float x = cxs[q] + cosf(a) * r, y = cys[q] + sinf(a) * r;
            out[n++] = {e.a * x + e.c * y + e.e, e.b * x + e.d * y + e.f};
        }
    }
    return n;
}

// 粗线（光环）：连续的同一侧（前 / 后）点连成一条带子，外轮廓 = 左偏移 + 右偏移倒序
template <typename F>
void ForEachRibbon(const bloub::RenderedArc& arc, bool behind, Pt* out, F&& draw) {
    const int N = 65;
    float hw = arc.width / 2;
    int i = 0;
    while (i < N) {
        while (i < N && arc.behind[i] != behind) i++;
        if (i >= N) break;
        int s = std::max(0, i - 1);  // 把交界点也带上，前后两段接得上
        while (i < N && arc.behind[i] == behind) i++;
        int e = std::min(N - 1, i);
        int m = e - s + 1;
        if (m < 2) continue;
        int n = 0;
        for (int k = s; k <= e; k++) {
            const Pt& p = arc.pts[k];
            const Pt& a = arc.pts[std::max(s, k - 1)];
            const Pt& b = arc.pts[std::min(e, k + 1)];
            float tx = b.x - a.x, ty = b.y - a.y, l = sqrtf(tx * tx + ty * ty);
            if (l < 1e-4f) l = 1e-4f;
            out[n++] = {p.x - ty / l * hw, p.y + tx / l * hw};
        }
        for (int k = e; k >= s; k--) {
            const Pt& p = arc.pts[k];
            const Pt& a = arc.pts[std::max(s, k - 1)];
            const Pt& b = arc.pts[std::min(e, k + 1)];
            float tx = b.x - a.x, ty = b.y - a.y, l = sqrtf(tx * tx + ty * ty);
            if (l < 1e-4f) l = 1e-4f;
            out[n++] = {p.x + ty / l * hw, p.y - tx / l * hw};
        }
        draw(out, n);
    }
}

}  // namespace

uint16_t To565(uint32_t rgb) { return To565Impl(rgb); }

uint32_t Mix(uint32_t a, uint32_t b, float t) { return MixColor(a, b, t); }

void ClearRect(uint16_t* buf, int stride, const Rect& clip, uint32_t color) {
    Raster r(buf, stride, 0, 0, clip, 0, 0);
    r.Clear(color);
}

void FillContours(uint16_t* buf, int stride, int w, int h, const Rect& clip, const Pt* const* cs, const int* ns, int nc,
                  uint32_t color, float alpha) {
    Raster r(buf, stride, w, h, clip, 0, 0);
    r.FillMulti(cs, ns, nc, Paint::Solid(color), alpha);
}

void RenderFrame(const Frame& f, uint16_t* buf, int stride, int w, int h, const Rect& clip,
                 float ox, float oy, float ball_radius, const Palette& pal) {
    Raster r(buf, stride, w, h, clip, ox, oy);
    r.Clear(pal.bg);
    Paint glyph = Paint::Solid(pal.glyph);
    Paint bg = Paint::Solid(pal.bg);
    Paint eye = Paint::Solid(pal.eye);
    // 身体颜色：有脸时是“球”的颜色，脸淡出（变成点、“!”）时渐变成字形色，黑底上才看得见
    Paint body = Paint::Solid(MixColor(pal.ball, pal.glyph, f.glyph));

    auto drawDots = [&]() {
        int nt = 0;
        const Pt* tear = bloub::TearShape(nt);
        for (int i = 0; i < f.nDots; i++) {
            const bloub::Dot& d = f.dots[i];
            Paint p = d.depth < 0 ? glyph : Paint::Solid(MixColor(pal.bg, pal.glyph, d.depth));
            if (d.tear) {
                float a = d.rot * 3.14159265f / 180, c = cosf(a), s = sinf(a);
                Pt* t = r.tmp();
                for (int k = 0; k < nt; k++) {
                    float x = tear[k].x * ball_radius, y = tear[k].y * ball_radius;
                    t[k] = {d.x + x * c - y * s, d.y + x * s + y * c};
                }
                r.Fill(t, nt, p, d.opacity);
            } else {
                r.Circle(d.x, d.y, d.r, p, d.opacity);
            }
        }
    };
    auto drawArcs = [&](bool behind) {
        for (int i = 0; i < f.nArcs; i++) {
            const bloub::RenderedArc& a = f.arcs[i];
            Paint g = Paint::Linear(a.gx1 + ox, a.gy1 + oy, a.gx2 + ox, a.gy2 + oy, a.stops);
            ForEachRibbon(a, behind, r.tmp(), [&](Pt* pts, int n) { r.Fill(pts, n, g, a.opacity); });
        }
    };

    drawArcs(true);
    if (f.dotsBehind) drawDots();
    // 小球和背景同色时画了也看不见，跳过（这是每帧最贵的一步：192 个顶点的多边形铺满整屏）
    if (!(pal.ball == pal.bg && f.glyph < 0.004f)) r.Fill(f.body, bloub::kBodyPts, body, f.bodyAlpha);
    for (int i = 0; i < f.nEyes; i++) {
        int n = CapsuleOutline(f.eyes[i], r.tmp());
        r.Fill(r.tmp(), n, eye, f.eyes[i].alpha * f.eyes[i].alpha);  // 平方：淡出更快，不留灰色残影
    }
    if (f.notif.on) {
        r.Circle(f.notif.x, f.notif.y, f.notif.notch, bg, 1);
        r.Circle(f.notif.x, f.notif.y, f.notif.r, Paint::Solid(pal.notif), 1);
    }
    if (!f.dotsBehind) drawDots();
    drawArcs(false);

}

}  // namespace bloub
