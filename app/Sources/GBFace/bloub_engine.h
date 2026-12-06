// bloub 动画引擎的 C++ 移植（只移植了 src/bot/ 的纯计算部分，不含 Vue 界面）
//
// 原项目：https://github.com/jeremy-prt/bloub （提交 b4bb3c1）
// MIT License, Copyright (c) 2026 Jérémy Perret
// 原项目说明：它复刻的是 x.ai 机器人头像的视觉行为，MIT 只覆盖代码，不覆盖被模仿的造型设计。
//
// 坐标约定与原项目一致：形状用“球半径 = 1”的单位描述，sample() 输出时乘以 scale（像素），
// 原点在球心，x 向右、y 向下。所有常数都是原作者逐帧测出来的，不要“取整美化”。
#pragma once

#include <cstdint>

namespace bloub {

constexpr int kSamples = 64;  // 径向轮廓采样数

struct Silhouette {
    float radii[kSamples];
    float rot = 0;  // 弧度
    float cx = 0, cy = 0;
    float sx = 1, sy = 1;
};

struct HeadGaze {
    float yaw = 0, pitch = 0, roll = 0;  // 度
};

struct EyeCfg {
    float w = 0, h = 0, open = 1, tilt = 0;
};

struct Dot {
    float x = 0, y = 0, r = 0, opacity = 1;
    float depth = -1;   // <0 = 纯墨色；0..1 = 和背景混色（爆开粒子）
    bool tear = false;  // “!” 的水滴形点
    float rot = 0;      // 水滴旋转（度）
};

enum class ArcKind : uint8_t { Ring, Swoosh, Comet };

struct ArcSpec {
    ArcKind kind;
    uint8_t index;
    float t;
    float opacity;
    float cx_override;  // NAN = 用种子自带的 cx
};

constexpr int kMaxDots = 12;
constexpr int kMaxArcs = 16;

struct Notif {
    bool on = false;
    float x = 0, y = 0, r = 0, notch = 0;
};

struct Pose {
    Silhouette sil;
    float offX = 0, offY = 0;
    HeadGaze gaze;
    float split = 0;
    EyeCfg eyes[2];
    float eyeAlpha = 1, bodyAlpha = 1;
    Dot dots[kMaxDots];
    int nDots = 0;
    ArcSpec arcs[kMaxArcs];
    int nArcs = 0;
    Notif notif;
    bool dotsBehind = false;
};

enum class State : uint8_t {
    Idle, Thinking, Wink, Wide, Alert, Notify, Exclaim, Sleep, Egg, Hexagon, Play, Orbit, Burst,
    Comet,
    Swirl,  // superbot 12-03 补：原版的界面过场（三个光环转一圈），表情回来时放
    Count
};

enum class Expr : uint8_t {
    Neutre, Attentif, Surpris, Excite, Heureux, Hilare, Colere, Triste, Effraye, Mefiant, Confus,
    Curieux, Fier, Timide, Blase, Somnolent, Count
};

struct Expression {
    HeadGaze gaze;
    float split;
    EyeCfg eyes[2];
};

struct Look {
    float yaw = 0, pitch = 0, mix = 0, spin = 0, wander = 1;
};

// ---------- 一帧的输出（像素坐标，原点在球心） ----------
struct Pt {
    float x, y;
};

constexpr int kBodyPts = kSamples * 3;  // Catmull-Rom 细分后的轮廓点数

struct RenderedEye {
    // 屏幕坐标 = (a*x + c*y + e, b*x + d*y + f)，x/y 是胶囊局部坐标
    float a, b, c, d, e, f;
    float w, h;  // 胶囊尺寸（像素）
    float alpha;
};

struct RenderedArc {
    Pt pts[65];
    bool behind[65];
    float width;
    float opacity;
    float gx1, gy1, gx2, gy2;  // 渐变轴
    uint32_t stops[3];         // 0xRRGGBB
};

struct Frame {
    Pt body[kBodyPts];
    float scale;  // 这一帧的小球半径（像素）
    float bodyAlpha;
    float eyeAlpha;
    // 1 = 这一刻身体是“字形”（三个点、“!”、小点）：没有脸而且身体小。
    // 黑底上字形用亮色画，带脸的球用近黑色画；身体大的时候永远不会变亮（避免整屏发白）。
    float glyph;
    RenderedEye eyes[2];
    int nEyes;
    Dot dots[kMaxDots];  // 已换算成像素
    int nDots;
    bool dotsBehind;
    RenderedArc arcs[kMaxArcs];
    int nArcs;
    Notif notif;  // 像素
};

const Pt* TearShape(int& n);  // “!” 水滴点的多边形（球半径单位）
float StateDuration(State s);
float StateMinDuration(State s);

class Engine {
public:
    explicit Engine(float scale);

    void SetState(State id, float now);
    void SetExpression(Expr e, float now);
    void SetLook(const Look* look, float now, float morph = 0.24f);  // nullptr = 回到状态自己的视线
    State state() const { return cur_; }
    float StateAge(float now) const { return now - tCur_; }

    void Sample(float now, Frame& out);
    // 把所有时间戳整体往前挪 delta 秒（float 时间太大会丢精度，长时间运行时用）
    void Rebase(float delta);
    // false = 身体完全不动（不漂移、不呼吸），全屏铺满时用，静止时就不用重画整个屏幕
    void SetFloat(bool on) { float_ = on; }
    // 加强球面感（本项目改动）：gain = 待机视线漂移幅度倍数；glances = 待机时偶尔把眼睛转到球的一侧
    // 看一会儿再转回来。眼睛离中心越远，被球面压扁、倾斜得越明显，立体感就出来了。
    void SetLiveliness(float gain, bool glances) { wanderGain_ = gain; glances_ = glances; }
    // 待机安静模式（本项目 11-30）：眨眼约 10 秒一次、转头约半分钟一次
    void SetCalm(bool on) { calm_ = on; }
    // 圆屏适配：full = 平时的小球半径（像素），usable = 屏幕内可用半径。
    // 设了以后每次切状态，小球会平滑缩放到让这个状态的全部内容（形状、通知点、光环…）都落在圆内。
    void SetFit(float full, float usable);
    float ScaleAt(float now) const;

private:
    float scale_;
    bool float_ = true;
    float wanderGain_ = 1;
    float gainNow_ = 1;
    bool calm_ = false;
    bool glances_ = false;
    double lifeBase_ = 0;       // Rebase 累计挪了多少秒：now + lifeBase_ = 生命感用的连续时间（12-02 审查 A7）
    float glanceW_ = 0;         // 转头的权重 0..1，渐变（12-02 审查 A8）
    bool glanceCalm_ = false;   // 转头日程现在按哪种模式算，等手上这一次放完才跟上 calm_
    float fitFull_ = 0, fitUsable_ = 0;
    float scaleFrom_ = 0, scaleTo_ = 0, scaleAt_ = -10;
    State cur_ = State::Idle;
    State prev_ = State::Idle;
    bool hasPrev_ = false;
    bool hasFrozen_ = false;
    Pose frozen_;
    float tCur_ = 0, tPrev_ = 0, blinkAt_ = -10;

    Expr exprId_ = Expr::Neutre;
    Expression expr_;
    Expression exprPrev_;
    bool hasExprPrev_ = false;
    float exprAt_ = -10;

    Look look_, lookPrev_;
    float lookAt_ = -10, lookMorph_ = 0.24f;

    Expression ExprAt(float now) const;
    Look LookAt(float now) const;
    void Posed(State s, float t, const Expression& expr, Pose& out) const;
    bool Origin(float now, const Expression& expr, Pose& out) const;
    void Composite(float now, Pose& out) const;
};

}  // namespace bloub
