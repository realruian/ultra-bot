// superbot 12-03：Grok Bot 客户端头像动画的播放 / 绘制。说明见 gb_face.h
#pragma GCC optimize("O2")

#include "gb_face.h"

#include <algorithm>
#include <cmath>
#include <cstring>

#ifdef ESP_PLATFORM
#include <esp_log.h>
#include <esp_partition.h>
#define TAG "GbFace"
#endif

namespace gb {

namespace {

// 和 export.mjs 的 STATES 同一顺序、同样的名字
const char* const kNames[(int)S::Count] = {
    "idle", "listening", "thinking", "streaming", "sleeping", "waking", "bored", "drowsy", "happy", "excited",
    "laughing", "proud", "curious", "playful", "shy", "surprised", "suspicious", "angry", "confused", "sad",
    "scared", "approving", "orbit", "humming", "notifying", "dragging", "showcase", "alerting", "failed", "finished",
};

constexpr float kBallClient = 72;    // 客户端 240 画布里球的半径
constexpr float kHalfBlink = 0.09f;  // 换状态：眼睛合上 / 睁开各这么久
constexpr uint32_t kOffset = 0x600000;  // 在 assets 分区里的偏移（6MB；前面是小智的资源，约 3MB）

struct StateInfo {
    uint32_t first = 0;
    uint16_t n = 0;
    float ext = kBallClient;
    bool ok = false;
};

const uint8_t* g_blob = nullptr;
const uint32_t* g_index = nullptr;
const uint8_t* g_data = nullptr;
float g_fps = 30, g_q = 32;
StateInfo g_states[(int)S::Count];

inline uint32_t U32(const uint8_t* p) { uint32_t v; memcpy(&v, p, 4); return v; }
inline uint16_t U16(const uint8_t* p) { uint16_t v; memcpy(&v, p, 2); return v; }
inline int16_t I16(const uint8_t* p) { int16_t v; memcpy(&v, p, 2); return v; }

inline float EaseInOut(float t) { return t < 0.5f ? 2 * t * t : 1 - 2 * (1 - t) * (1 - t); }

}  // namespace

bool LoadBlob(const uint8_t* p, size_t size) {
    if (size < 32 || memcmp(p, "GBF1", 4) != 0) return false;
    const uint32_t n = U32(p + 8), idx = U32(p + 20), data = U32(p + 24), total = U32(p + 28);
    if (total > size || idx >= total || data > total) return false;
    g_fps = (float)U32(p + 12);
    g_q = (float)U32(p + 16);
    for (auto& s : g_states) s = StateInfo{};
    for (uint32_t i = 0; i < n; i++) {
        const uint8_t* e = p + 32 + i * 32;
        char name[21] = {0};
        memcpy(name, e, 20);
        for (int k = 0; k < (int)S::Count; k++) {
            if (strcmp(name, kNames[k]) == 0) {
                StateInfo& st = g_states[k];
                st.first = U32(e + 20);
                st.n = U16(e + 24);
                memcpy(&st.ext, e + 28, 4);
                st.ok = st.n > 0;
            }
        }
    }
    if (!g_states[(int)S::Idle].ok) return false;
    g_index = (const uint32_t*)(p + idx);
    g_data = p + data;
    g_blob = p;
    return true;
}

bool Load() {
#ifdef ESP_PLATFORM
    const esp_partition_t* part =
        esp_partition_find_first(ESP_PARTITION_TYPE_DATA, ESP_PARTITION_SUBTYPE_ANY, "assets");
    if (part == nullptr || part->size <= kOffset + 32) {
        ESP_LOGW(TAG, "no assets partition");
        return false;
    }
    uint8_t head[32];
    if (esp_partition_read(part, kOffset, head, sizeof(head)) != ESP_OK || memcmp(head, "GBF1", 4) != 0) {
        ESP_LOGW(TAG, "no Grok face data at assets+0x%x (not flashed?) -> bloub face", (unsigned)kOffset);
        return false;
    }
    uint32_t total = U32(head + 28);
    if (total > part->size - kOffset) return false;
    const void* p = nullptr;
    esp_partition_mmap_handle_t h;
    if (esp_partition_mmap(part, kOffset, total, ESP_PARTITION_MMAP_DATA, &p, &h) != ESP_OK) {
        ESP_LOGE(TAG, "mmap failed");
        return false;
    }
    bool ok = LoadBlob((const uint8_t*)p, total);
    ESP_LOGI(TAG, "Grok face data %s (%u KB)", ok ? "ok" : "BAD", (unsigned)(total / 1024));
    return ok;
#else
    return g_blob != nullptr;
#endif
}

bool Ready() { return g_blob != nullptr; }

float Player::Duration(S s) {
    const StateInfo& st = g_states[(int)s];
    return st.ok ? st.n / g_fps : 0;
}

void Player::Set(S s, float now) {
    if (!g_states[(int)s].ok) s = S::Idle;
    if (trans_) {
        if (now - trans_t0_ < kHalfBlink) {  // 还在合眼：直接改目标
            next_ = s;
            return;
        }
        if (s == next_) return;  // 睁眼途中（next_ 就是马上 / 已经换上的那个），目标没变
    } else if (s == cur_) {
        return;
    }
    trans_ = true;
    trans_t0_ = now;
    next_ = s;
}

void Player::Advance(float now, float ball, float fit) {
    squash_ = 1;
    if (trans_) {
        float u = now - trans_t0_;
        if (u < kHalfBlink) {
            squash_ = 1 - 0.92f * EaseInOut(u / kHalfBlink);
        } else {
            if (cur_ != next_) {
                cur_ = next_;
                start_ = trans_t0_ + kHalfBlink;
            }
            if (u < 2 * kHalfBlink) squash_ = 0.08f + 0.92f * EaseInOut((u - kHalfBlink) / kHalfBlink);
            else trans_ = false;
        }
    }
    const StateInfo& st = g_states[(int)cur_];
    if (!st.ok) {
        frame_ = nullptr;
        return;
    }
    int i = (int)floorf(std::max(0.0f, now - start_) * g_fps) % st.n;
    frame_ = g_data + g_index[st.first + i];
    // 缩放：球按 ball 铺满；这个状态最远画到 ext，放不下就整体缩小（渐变，不跳）
    float target = std::min(ball / kBallClient, fit / std::max(1.0f, st.ext));
    k_ = k_ == 0 ? target : k_ + (target - k_) * 0.12f;
    gx_ += (gaze_tx_ - gx_) * 0.2f;
    gy_ += (gaze_ty_ - gy_) * 0.2f;
}

// 解一帧：对每个要画的形状回调 f(contours, counts, nc, white, alpha)，坐标已经换成目标缓冲区像素
template <class F>
void Player::ForEach(float ox, float oy, float unit, F&& f) const {
    if (frame_ == nullptr) return;
    static bloub::Pt pts[2][160];
    const uint8_t* p = frame_;
    const int n = *p++;
    const float s = k_ * unit / g_q;  // 存的整数 → 目标像素
    const float bx = ox + gx_ * unit, by = oy + gy_ * unit;
    for (int k = 0; k < n; k++) {
        const uint8_t type = p[0], white = p[1], alpha = p[2];
        if (type == 0) {
            const int np = U16(p + 4);
            const uint8_t* q = p + 6;
            p = q + np * 4;
            const int m = std::min(np, 160);
            float cy = 0;
            if (white >= 128 && squash_ < 0.999f) {
                for (int i = 0; i < m; i++) cy += I16(q + i * 4 + 2);
                cy /= std::max(1, m);
            }
            for (int i = 0; i < m; i++) {
                float x = I16(q + i * 4), y = I16(q + i * 4 + 2);
                if (white >= 128) y = cy + (y - cy) * squash_;
                pts[0][i] = {bx + x * s, by + y * s};
            }
            const bloub::Pt* cs[1] = {pts[0]};
            int ns[1] = {m};
            f(cs, ns, 1, white, alpha);
        } else {
            const float cx = I16(p + 4), cyy = I16(p + 6), r = I16(p + 8), ri = I16(p + 10);
            p += 12;
            const float rpx = r * s;
            const int m = std::clamp((int)(rpx * 0.6f), 24, 96);
            const float sq = white >= 128 ? squash_ : 1;
            for (int i = 0; i < m; i++) {
                const float a = (float)i / m * 6.2831853f;
                pts[0][i] = {bx + (cx + cosf(a) * r) * s, by + (cyy + sinf(a) * r * sq) * s};
                if (ri > 0) pts[1][m - 1 - i] = {bx + (cx + cosf(a) * ri) * s, by + (cyy + sinf(a) * ri * sq) * s};
            }
            const bloub::Pt* cs[2] = {pts[0], pts[1]};
            int ns[2] = {m, m};
            f(cs, ns, ri > 0 ? 2 : 1, white, alpha);
        }
    }
}

Bounds Player::Measure(float ox, float oy, float unit) const {
    Bounds b;
    ForEach(ox, oy, unit, [&](const bloub::Pt* const* cs, const int* ns, int nc, int white, int alpha) {
        if (white < 6 || alpha < 3) return;
        for (int c = 0; c < nc; c++) {
            for (int i = 0; i < ns[c]; i++) {
                b.x1 = std::min(b.x1, cs[c][i].x);
                b.y1 = std::min(b.y1, cs[c][i].y);
                b.x2 = std::max(b.x2, cs[c][i].x);
                b.y2 = std::max(b.y2, cs[c][i].y);
            }
        }
    });
    if (!b.Empty()) {
        const float pad = 2 * unit;
        b.x1 -= pad; b.y1 -= pad; b.x2 += pad; b.y2 += pad;
    }
    return b;
}

void Player::Draw(uint16_t* buf, int stride, int w, int h, const bloub::Rect& clip, float ox, float oy, float unit,
                  uint32_t bg, uint32_t eye) const {
    bloub::ClearRect(buf, stride, clip, bg);
    ForEach(ox, oy, unit, [&](const bloub::Pt* const* cs, const int* ns, int nc, int white, int alpha) {
        if (white < 6 || alpha < 3) return;  // 球色 = 背景色：不用画
        bloub::FillContours(buf, stride, w, h, clip, cs, ns, nc, bloub::Mix(bg, eye, white / 255.0f), alpha / 255.0f);
    });
}

}  // namespace gb
