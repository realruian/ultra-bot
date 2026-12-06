// StopWatch 外壳 v2 —— 外形同 v1（整球 + 矮底座），改了里面：
//   前后壳：磁铁 → 旋转卡口（3 个卡耳 + 斜坡，拧到底越拧越紧、自己不会退）；止口加高加厚
//   按键柱：左右键法兰恢复 1.0（v1 是凑旧槽的 0.25）
//   6 点：弯头 USB-C 线的大空腔（前壳 + 后壳法兰都挖开），外面的后壳出线口仍是 14×7
//   去掉：磁铁孔、撬口；本体按键凸起的推入通道从 v1 的 4:30 / 7:30 挪到按键处（10:30 / 1:30 / 7:30）
// 单位 mm。
//
// 用法：
//   openscad -o stl/front.stl -D 'PART="front"' shell_v2.scad
//   PART 见文件末尾
//
// 坐标（头部局部）：球心在原点，屏幕朝 -Y，上 +Z，从正面看右手边是 +X。
// 侧面开孔用“钟点角”定位：从正面看，12 点 = 0°，顺时针增加（3 点 = 90°）。

PART = "assembly";
// 渲染专用：球面网格的经纬线改成绕前后轴（和分模线 V 槽、正面倒圆同轴），槽边、倒圆边是整齐的圆，不出锯齿破面。打印件不开（只影响网格走向，形状不变）
RENDER_ALIGN = false;
SIM_D = 0.3;        // 干涉模拟：按键柱往里压的距离
RHO = 0; DY = 0;
T = 12; YAW = 0; ROLL = 0;   // 底座导向模拟：仰角 / 绕竖轴转 / 左右摆    // 卡口模拟：后壳绕 Y 转 RHO 度（插入时 = TWIST，锁住 = 0）、往后退 DY
KEY_I = 0;          // PART="asm_key" 时选第几个按键柱（0 左键 / 1 右键 / 2 电源键）
$fn = 96;

// ---------- StopWatch 本体（官方尺寸图 C152-StopWatch-model-size + 官方 STL） ----------
PUCK_D   = 51.95;   // 外径
PUCK_T   = 15.50;   // 总厚
GLASS_D  = 49.40;   // 正面玻璃外径（尺寸图量）
CLR      = 0.20;    // 本体与槽的单边间隙（11-30 试装 0.3 偏松，改 0.2）
// 本体侧面的按键是凸起（左右键到半径 27.7、电源键 26.6），比本体槽 PR 大：槽壁上从后面挖到按键的纵向通道，本体才推得进去。
// v1 写的是 135 / 225，但 2D 朝 +Y 画、转完落在 315 / 45，其实挖对了；v2 第一版当成「挖错位置」删了，试装件本体推不进（12-03）。[钟点角, 通道半径, 半角]
BUMP_CH = [[315, 27.7 + 0.4, 13], [45, 27.7 + 0.4, 13], [225, 26.6 + 0.4, 8]];

// ---------- 球 ----------
R        = 39;      // 球半径（Ø78）
WALL     = 2.4;     // 后壳壁厚（12-03 曾减到 1.6 省 24 分钟；12-04 用户高精度打、不在乎时间 → 回 2.4，更结实）
FACE_Y   = -24.9;   // 正面切平面位置（离球心），切面圆半径约 30
LIP      = 1.2;     // 前沿压边厚度（压住本体外圈）
OPEN_D   = 48.0;    // 正面开口直径：压住玻璃外圈 0.7mm（1.75 寸显示区约 Ø44.5，不挡）
FOAM     = 1.0;     // 本体背面到分模面的缝，垫 1mm EVA 泡棉压紧
FLANGE_T = 6.5;     // 后壳在分模面处的实心法兰厚度（v1 4.0；卡口的槽开在里面，加厚）
FLANGE_IN= 21.5;    // 法兰内孔半径（法兰内圈压在本体背面外圈的泡棉上；背面喇叭网在半径 20 以内，不挡）

// ---------- 前后壳：旋转卡口 ----------
// 前壳分模面上立一圈止口环（插进后壳的环形槽，负责对中），环顶外侧 3 个卡耳。
// 装：后壳先转 +TWIST，让它的 3 个竖槽对准卡耳，推到底；再把后壳拧回 0（从后面看顺时针）。
// 卡耳滑进槽里的斜坡：越往里斜坡越高，拧到 0 时前后壳分模面正好贴紧，再拧就顶死。
// 斜坡 0.5 / 20°（约 2.7°），比 PLA 摩擦角小得多，自锁，不会自己拧松。
// 不做「咔」的卡点：要么得在分模面留缝，要么要打很薄的弹片（顺层纹受力，易断）。
// 卡耳角度不对称（0 / 115 / 245），只有一个方向插得进去（代替 v1 的防转键）。
COL_RI   = 28.2;    // 止口环内半径
COL_RO   = 29.8;    // 止口环外半径（壁厚 1.6，v1 是 1.0）
COL_H    = 4.2;     // 止口环高度（v1 1.0）
COL_G    = 0.15;    // 止口环外圈和后壳槽的单边间隙（v1 0.2，合盖偏松）—— 对中靠这一圈
COL_GI   = 0.3;     // 止口环内圈的间隙（不靠它对中，放宽免得过定位）
LUG_ANG  = [0, 115, 245];   // 卡耳中心（锁住时，钟点角）；避开 6 点的线腔
LUG_W    = 12;      // 卡耳宽（角度）
LUG_RO   = 30.8;    // 卡耳外半径（伸出止口环 1.0）
LUG_Y0   = 2.4;     // 卡耳底面（锁住时）离分模面
LUG_T    = 1.6;     // 卡耳厚
LUG_G    = 0.3;     // 卡耳径向间隙、竖槽两侧间隙（角度换成 mm 约 0.27）。12-03 试装：一开始插不进，稍修卡耳后顺畅，定不改（卡耳打印时外伸 1mm 悬空，可能要修一下毛边）
TWIST    = 20;      // 拧的角度
RAMP     = 0.5;     // 斜坡在 TWIST 角度内升高的量 = 刚插进去时分模面的缝
END_G    = 1;       // 槽尽头比卡耳多留的角度（正常拧到分模面贴紧就停，碰不到尽头）
ROOF     = 4.4;     // 后壳槽顶离分模面
BORE_D   = 4.5;     // 后壳环形槽深
k_RAMP   = RAMP / TWIST;   // 每度升高

// ---------- 细节圆角 ----------
HOLE_R = 1.0;       // 方孔四角圆角
EDGE_F = 0.8;       // 孔口外缘的圆角（按键孔、麦克风孔、出线口）
HOLE_EDGE = false;  // 12-03 定孔口都不倒圆角（强度优先）；true = 恢复 0.8 圆角
FACE_F = 1.5;       // 正面切面和球面交界处的圆角
SEAM_V = 0.45;      // （旧）分模线 V 槽半宽；SEAM_SHADOW=false 时用
// ---------- 12-03 晚 精致化（定 A–E，颜色不改） ----------
// A 按键：方块 → 胶囊（两头全圆，和横槽、出线口同一种圆头），顶面顺球面、只高出 0.25
KEY_RR = 99;        // 按键孔 / 按键柱圆角（99 = 全圆头）
// B 分模线：V 槽 → 0.8 宽的阴影线（矩形浅槽），上 / 左 / 右三组侧槽去掉，改从阴影线里出声
SEAM_SHADOW = true;
SEAM_W = 0.5;       // 阴影线前半：前壳边缘往里退的高度（直壁，前壳分模面朝上打，不悬空）
SEAM_D = 0.8;       // 阴影线深（径向）；后半是 45° 斜面（后壳分模面朝下打，不悬空）
SV_SEAM = false;    // 12-03 晚用户：侧槽要留（人在正面说话，收音 / 出声）→ false = 用侧槽；阴影线只是线     // 阴影线出声：后壳法兰外圈挖轴向通道（半径 SVS_R0 → 阴影线底），前壳分模面对应位置挖 0.5 浅槽，声音从阴影线里出来
SVS_R0 = 35.0;      // 通道内半径（卡口槽到 31.1，留 3.9）
SVS_POCKET = 0.5;   // 前壳分模面浅槽深（= SEAM_W，通道经它通到阴影线）
SVS_ARCS = [[-62, 62], [72, 132], [228, 288]];   // 钟点角范围：上 / 右 / 左，避开 6 点线腔（后壳 138–202）
SVS_SEG = 14; SVS_RIB = 4;    // 每段 SVS_SEG°、段间留 SVS_RIB° 的筋
// C 底座：试过矮 10 + 内凹 + 竖纹，用户说太复杂、不如原来 → 恢复原样
// D 屏幕外圈：正面刻一圈 V 形细线（宽 0.8、深 0.4、45° 两壁，前壳正面朝下打也不用支撑），把 6mm 宽的黑边分成内 2 + 外 3，看起来窄
// （试过整圈台阶：正面朝下打时外圈会悬空 3mm，打不好，不用）
FACE_RING_R = 27.2; // 细线中心半径（屏幕开口倒角外沿 25）
FACE_RING_W = 0.8;  // 细线宽（深 = 宽 / 2）
FACE_RING = false;  // 12-03 晚用户：没必要，不要
// 12-03 用户：细节加倒角
KEY_TOP_F = 0.25;   // 按键柱顶面边缘圆角（= KEY_PROUD）
// 喇叭网 / 侧槽槽口不倒角：12-03 定，倒了槽间的筋变细、强度低
SEAT_F    = 2.0;    // 底座球窝口圆角（球窝口本来就是约 120° 的钝边，1 几乎看不出，用 2）
BASE_CH   = 0.6;    // 底座贴桌面那圈底边 45° 倒角（顺便抵消第一层外扩）      // 分模线做成一道细 V 槽，看起来是刻意的线而不是缝

// ---------- 侧面：按键（打印按键柱）/ 出声缝 / USB-C ----------
// [钟点角, 离正面的深度, 宽(切向), 高(沿厚度方向), 类型, 按键柱起点半径, 法兰厚, 法兰槽外沿半径]
// 位置按官方产品照片（正面朝上的侧视图）量，±0.5；官方尺寸图的顶/底视图是转了 180° 画的，别直接照抄。
// 按键柱起点半径 = 按键顶面半径（官方 STL 放进本模型做干涉模拟量出）+ 0.1：
//   左右键是本体上半径 27.7 的两块凸起（官方 STL 里最大的两块，就在 10:30 / 1:30）；电源键顶面 26.5。
// 11-30 第一版按键柱起点用错（左右 26.7 和按键重叠 1.0，电源 27.8 差 1.3 够不着），按不下去。
// v1 的左右键法兰只有 0.25（凑已打好的前壳的槽，3 层，易断）。v2 前壳重打，恢复 1.0，槽外沿 = 起点 + 法兰 + 0.05（同 ballbot v3）。
// 电源键 2.4 / 29.2 不动（试过能按，也不薄）。
// 摆放：USB-C 朝正下方，和固件里“左上 / 右上 / 下方”一致，屏幕画面是正的。
SIDE_HOLES = [
  [315, 8.1, 8.8, 6.4, "key", 27.8, 1.0, 28.85],   // KEYA 黄（左上，呼出 / 挂断）；12-03 晚 7.4×7.2 方 → 8.8×6.4 胶囊
  [ 45, 8.1, 8.8, 6.4, "key", 27.8, 1.0, 28.85],   // KEYB 蓝（右上，音量 / 长按设置）
  [225, 6.8, 8.2, 5.6, "key", 26.6, 2.40, 29.2],   // 电源键 红（左下 7:30，扁）
  [164, 6.9, 1.8, 1.8, "mic", 0, 0, 0],            // 麦克风：USB-C 右边那条小竖缝（官方背面丝印 MIC 指这里）
];
KEY_CLR = 0.25;     // 按键柱和孔的单边间隙
KEY_FL  = 1.2;      // 按键柱内端法兰外伸（防止从外面掉出去）
// 法兰厚、法兰槽外沿见 SIDE_HOLES 后两列；按键柱往里只受按键挡，往外留 0.05（左右）/ 0.2（电源）
KEY_PROUD = 0.25;   // 按键柱顶面高出球面（12-03 晚 0.4 → 0.25，更贴球面）
USB_ANGLE = 180;    // USB-C 口在 6 点
USB_DEPTH = 6.8;    // USB-C 口中心离正面的深度
// 弯头 USB-C 线的空腔（用户 12-03 定：里面看不见，开大）：前壳 6 点切向 ±CAV_W/2 全挖到只剩外皮 CAV_WALL，
// 从 CAV_Y0 一直通到分模面；后壳法兰在 6 点挖一个扇形（考虑拧 TWIST 时线跟着前壳转）。
CAV_W    = 16;      // 切向宽
CAV_WALL = 0.8;     // 空腔外面剩的球壳厚（12-03 用户：这块变薄；1.6 → 0.8 = 两道线）
CAV_MIN  = 0.8;     // 弯头底角那一小块按弯头形状再往下挖，最薄留到这个数。12-03 第一版 0.3：打出来裂了（比一道线还细），定回 0.8 = 不再额外削薄；0.8 顶不顶弯头先打 fit_cab 试（开窗是备选）
CAV_Y0   = -22.5;   // 空腔前沿（正面压边后面留 1.2 本体槽）
CAV_A    = 22;      // 后壳法兰扇形半角（锁住时 180±22，再往插入方向多开 TWIST）
// 用户的弯头线（上下弯，扁线）。A、B 卡尺量的；C、D、E 从照片按 B 的比例估，±0.5
// 12-03 实测（插在本体上）：整体长 H 59.8 → 圆头外面离本体中心 33.8 = 本体外 7.85（插头没插满）；前沿离插头侧面 F 1.8 → 离插头中心约 3.1。
// 但按实测改替身后，模拟说 0.3 的前壳就碰，实物不碰 → 替身形状和实物还对不上，下面仍用旧估计，以 fit_cab 实物试装为准。
CAB_W  = 12;        // A：弯头圆头的宽（切向）
CAB_H  = 6.9;       // B：圆头从本体侧面往外的厚度（径向）
CAB_F  = 4.55;      // C：插头中心到圆头前沿（往屏幕那侧）
CAB_B  = 11.6;      // D：插头中心到尾巴末端（往后）
CAB_E  = 4.5;       // E：尾巴那段的厚度
CAB_TW = 8;         // 尾巴的宽（没量，估）
CAB_RF = 1.5;       // 圆头底边圆角（照片估）
CAB_D  = 3.0;       // 扁线厚（白膜里画成圆线）
CAB_G  = 0.2;       // 弯头和挖的槽之间留的间隙

// ---------- 后壳喇叭网（本体喇叭在背面上半部，网孔在后壳背面中心偏上） ----------
// 12-03 用户：装上后壳声音小很多 → 定「开口最多」：背面网开大并正对喇叭 + 上 / 左 / 右三组侧面横槽（不做导声筒）。
// 本体喇叭孔阵（官方模型）在背面 12 点、离中心约 16 → 正后方往上 asin(16/39) ≈ 24°（v2 第一版 -15 没对正）
GRILLE_DOWN = -24;  // 网孔中心往下偏的角度（负 = 往上）
GRILLE_D    = 26;   // 背面横槽网所在圆的直径（12-03 前 14）
GRILLE_HOLE = 1.6; GRILLE_PITCH = 3.0; GRILLE_RINGS = 2;   // 中心 1 + 6 + 12 = 19 个孔
GRILLE_SLOTS = true;    // 12-03 定改横槽：5 条（宽 1.6、间距 3，在 Ø14 圆里）；false = 原来 19 个圆孔

// ---------- 后部 USB-C 母座（FPC 延长线的另一头） ----------
BACK_USB_DOWN = 13;          // 出线口在后壳正后方往下偏的角度。12-03 用户：28° 太靠下，线护套顶桌面、球抬不了头（只能再抬 9°）→ 上移 15° 到 13°（可再抬约 24°，离喇叭网约 11）
BACK_USB_W = 14; BACK_USB_H = 7;   // 12-02 定：原 9.6×3.8 只够 FPC 母座，带护套的 Type-C 线穿不出去；苹果规范保护壳 USB-C 开口建议 12.45×6.60，定 14×7

// ---------- 底座 ----------
TILT     = 12;      // 屏幕朝上仰的角度（球能在底座上转，这只是默认摆放）
BASE_D1  = 60;      // 底面直径
BASE_D2  = 50;      // 顶面直径
BASE_H   = 12;
SEAT_R   = R + 0.4; // 球窝半径
SEAT_RIM = 20;      // 球窝在顶面的开口半径
// 12-03 晚用户：球在底座上只能前后点头、不能左右摆 / 原地转 →
// 底座球窝底立一条前后向的凸筋（GUIDE_L 长），球底（后壳）沿前后那条大圆开一道槽，凸筋卡在槽里。
// 槽两头就是点头的限位：仰角 TILT_MIN～TILT_MAX（上限按出线口：默认 12° 时还能再抬约 24°）。
TILT_MIN = 4;  TILT_MAX = 25;   // 槽长 = 点头范围 + 凸筋，要在任何角度都藏在球窝里（球窝遮住球底约 30° 以内）→ 范围最多约 23°。12-03 晚第一版 3–36 + 凸筋 12：仰高了槽头从底座前沿露出来
GUIDE_W  = 2.0;     // 凸筋宽
GUIDE_L  = 8.0;     // 凸筋长（前后，沿球面弧长）；12 时槽太长会露出来（用户），6：原地转约晃 3°；12-04 实打后用户要长点 → 8（槽头最远到球底 27.5°，球窝遮约 30°）
GUIDE_G  = 0.10;    // 槽比凸筋每边宽 0.1（12-04 由 0.15 收紧，同舵机卡槽 0.1 紧配不晃；太紧就砂一下凸筋）
GUIDE_D  = 0.8;     // 槽深（后壳壁 1.6 → 槽处里面加厚 GUIDE_BOSS，槽底剩 ≥ 0.8 + GUIDE_BOSS）
GUIDE_BOSS = 0;     // 槽背面（壳内）加厚。壁 1.6 时要 1.2；壁回 2.4 后槽底已剩 1.6，不用加厚
GUIDE_IN = 0.6;     // 凸筋伸进槽里的深度（球窝和球之间本来有 0.4 空，凸筋高 = 0.4 + 0.6 = 1.0，槽底留 0.2）
WEIGHT_D = 40; WEIGHT_H = 0;   // 底部配重槽（放钢垫圈）。12-04 用户：底座要重、不买钢片 → 0 = 不开槽，底座实心（切片 100% 填充）

// ---------- 推导量 ----------
PR          = PUCK_D/2 + CLR;
PUCK_FRONT  = FACE_Y + LIP;
PUCK_BACK   = PUCK_FRONT + PUCK_T;
SPLIT       = PUCK_BACK + FOAM;
CENTER_Z    = BASE_H + sqrt(SEAT_R*SEAT_R - SEAT_RIM*SEAT_RIM);

echo(str("切面圆半径 = ", sqrt(R*R - FACE_Y*FACE_Y)));
echo(str("本体正面处球壁 = ", sqrt(R*R - PUCK_FRONT*PUCK_FRONT) - PR));
echo(str("分模面 y = ", SPLIT, "，整机高 ≈ ", CENTER_Z + R));

// 沿 +Y 方向的圆柱
module ycyl(r, y0, y1, r2 = undef) {
  translate([0, y0, 0]) rotate([-90, 0, 0])
    cylinder(r1 = r, r2 = (r2 == undef ? r : r2), h = y1 - y0);
}
// 在钟点角 a 方向，从半径 r0 往外伸出的一块
module radial(a, r0, len, w, y0, y1, round = false) {
  rotate([0, a, 0])
    if (round) translate([0, (y0 + y1) / 2, r0]) cylinder(d = w, h = len);
    else       translate([-w / 2, y0, r0]) cube([w, y1 - y0, len]);
}
// 绕 Y 轴的扇形环柱：钟点角 a0→a1、半径 r0→r1、y0→y1（弧按 0.5° 一段，r=31 时弦误差 0.001）
module ysector(a0, a1, r0, r1, y0, y1) {
  n = max(2, ceil(abs(a1 - a0) / 0.5));
  pts = concat([for (i = [0 : n]) let (a = a0 + (a1 - a0) * i / n) [r1 * sin(a), -r1 * cos(a)]],
               [for (i = [n : -1 : 0]) let (a = a0 + (a1 - a0) * i / n) [r0 * sin(a), -r0 * cos(a)]]);
  translate([0, y0, 0]) rotate([-90, 0, 0]) linear_extrude(y1 - y0) polygon(pts);
}

// ---------- 圆角开孔 ----------
module rrect2d(w, h, r) {
  rr = max(0.01, min(r, w/2 - 0.01, h/2 - 0.01));
  offset(r = rr) square([max(0.02, w - 2*rr), max(0.02, h - 2*rr)], center = true);
}
module hole2d(w, h, round, e, r = HOLE_R) {
  if (round) circle(d = w + 2*e); else rrect2d(w + 2*e, h + 2*e, r + e);
}
// 孔口外缘圆角：在以 +Z 为球面法线的坐标系里，沿四分之一圆一层层放大孔形（sy = 沿 Y 的拉伸）
module edge_fillet(w, h, round, sy = 1, r = HOLE_R) {
  n = 6;
  sag = R - sqrt(R*R - pow(max(w, h*sy)/2 + EDGE_F, 2));
  z0 = R - sag/2;
  for (k = [0 : n-1]) hull() for (j = [k, k+1]) {
    t = EDGE_F * j / n;
    e = EDGE_F - sqrt(EDGE_F*EDGE_F - pow(EDGE_F - t, 2));
    translate([0, 0, z0 - t]) linear_extrude(0.01) scale([1, sy]) hole2d(w, h, round, e, r);
  }
  hull() for (z = [z0, z0 + 3])
    translate([0, 0, z]) linear_extrude(0.01) scale([1, sy]) hole2d(w, h, round, EDGE_F, r);
}
// 侧面开孔：孔身沿径向正对本体上的孔，孔口圆角沿球面法线做
module side_hole(a, yc, w, h, round, r = HOLE_R) {
  Ro  = sqrt(R*R - yc*yc);
  phi = asin(-yc / R);
  rotate([0, a, 0]) {
    translate([0, yc, PR - 1]) linear_extrude(Ro - PR + 4) hole2d(w, h, round, 0, r);
    if (HOLE_EDGE) rotate([phi, 0, 0]) edge_fillet(w, h, round, 1 / cos(phi), r);
  }
}
// 本体按键凸起的推入通道：从本体正面一直通到分模面
module bump_channels() for (c = BUMP_CH)
  rotate([0, c[0], 0]) translate([0, PUCK_FRONT, 0]) rotate([-90, 0, 0])
    linear_extrude(SPLIT - PUCK_FRONT + 0.01)
      intersection() {
        circle(c[1], $fn = 160);
        polygon([[0, 0], [60*sin(-c[2]), -60*cos(-c[2])], [0, -60], [60*sin(c[2]), -60*cos(c[2])]]);   // rotate([-90,0,0]) 把 2D 的 -Y 转到 +Z
      }
// 按键孔内侧的法兰槽：从腔内一侧放进按键柱，法兰卡在槽里，外面拔不出来
module key_pocket(a, yc, w, h, rp) {
  rotate([0, a, 0]) translate([0, yc, PR - 1])
    linear_extrude(rp - PR + 1)
      hole2d(w + 2*KEY_FL + 0.5, h + 2*KEY_FL + 0.5, false, 0, KEY_RR);
}
// 按键柱：内端顶住本体按键，外端略高出球面
module key_cap(a, yc, w, h, r0, ft) {
  rotate([0, a, 0]) intersection() {
    union() {
      translate([0, yc, r0]) linear_extrude(R) hole2d(w - 2*KEY_CLR, h - 2*KEY_CLR, false, 0, KEY_RR);
      translate([0, yc, r0]) linear_extrude(ft) hole2d(w + 2*KEY_FL, h + 2*KEY_FL, false, 0, KEY_RR);
    }
    // 顶面：球面 R+KEY_PROUD，边缘倒 KEY_TOP_F 圆角（分 6 层，每层孔形往里收）
    rotate([0, -a, 0]) union() {
      sphere(R + KEY_PROUD - KEY_TOP_F, $fn = 160);
      for (k = [1 : 6]) let (s = KEY_TOP_F * k / 6, e = KEY_TOP_F - sqrt(KEY_TOP_F*KEY_TOP_F - pow(s - KEY_TOP_F/12, 2)))
        intersection() {
          sphere(R + KEY_PROUD - KEY_TOP_F + s, $fn = 160);
          rotate([0, a, 0]) translate([0, yc, r0]) linear_extrude(R) hole2d(w - 2*KEY_CLR - 2*e, h - 2*KEY_CLR - 2*e, false, 0, KEY_RR);
        }
    }
  }
}
// 后壳喇叭网
module grille() rotate([-GRILLE_DOWN, 0, 0]) rotate([-90, 0, 0])
  if (GRILLE_SLOTS) let (n = floor((GRILLE_D/2 - 2) / GRILLE_PITCH)) for (j = [-n : n]) let (h = j * GRILLE_PITCH, L = 2 * sqrt(GRILLE_D*GRILLE_D/4 - h*h))
    let (x = (L - GRILLE_HOLE) / 2) {
      translate([0, h, R - WALL - 6]) hull() for (s = [-1, 1]) translate([s * x, 0, 0]) cylinder(d = GRILLE_HOLE, h = WALL + 10, $fn = 24);
    }
  else for (ring = [0 : GRILLE_RINGS], k = [0 : max(0, 6*ring - 1)]) {
    ang = ring == 0 ? 0 : 360 * k / (6*ring);
    translate([ring * GRILLE_PITCH * cos(ang), ring * GRILLE_PITCH * sin(ang), R - WALL - 2])
      cylinder(d = GRILLE_HOLE, h = WALL + 4, $fn = 24);
  }
// 侧面出声槽：上 / 左 / 右三组，在后壳法兰后面（分模面往后 SV_Y），都是水平的槽（和背面网一样横着）
SIDE_VENTS = SV_SEAM ? [] : [0, 90, 270];   // 钟点角：12 / 3 / 9 点（12-03 晚改从阴影线出声，去掉）
SV_Y = 14;           // 槽组中心在分模面后多少：法兰到 SPLIT + 6.5，留 1.5，槽从 SPLIT + 8 开始；3 / 9 点的槽沿前后长 12 → 中心 +14
SV_N = 4; SV_L = 10; // 每组 4 条、每条长 10（12-04 由 12 改短）
SV_W = 1.6; SV_PITCH = 3.6;   // 槽宽 / 间距 → 隔条 2.0（12-04 原来同背面网 1.6 / 3.0，隔条 1.4：侧面槽打印时是竖的，隔条每层都是孤立小块，实打断了一根）
module side_vents() for (a = SIDE_VENTS)
  rotate([0, a, 0]) rotate([-asin((SPLIT + SV_Y) / R), 0, 0])   // 局部 +Z = 槽组中心的法向
    for (j = [0 : SV_N - 1]) let (h = (j - (SV_N - 1) / 2) * SV_PITCH)
      let (u = (SV_L - SV_W) / 2, e0 = a == 0 ? [-u, h] : [h, -u], e1 = a == 0 ? [u, h] : [h, u]) {
        // 12 点那组：槽沿 X（左右）、往前后排；3 / 9 点：槽沿前后（局部 Y）、往上下排 —— 在世界里都是水平的
        translate([0, 0, R - WALL - 4]) hull() for (e = [e0, e1]) translate([e[0], e[1], 0]) cylinder(d = SV_W, h = WALL + 8, $fn = 24);
      }
// 正面切面外缘倒圆：在 (半径, -y) 剖面里画出要去掉的角，再绕 Y 轴旋转一圈
module face_fillet() {
  f  = FACE_F;
  yc = FACE_Y + f - 0.05;   // 圆心略往外 0.05，倒圆不和正面相切（相切会出一圈非流形边）
  rc = sqrt(pow(R - f, 2) - yc*yc);
  rk = sqrt(R*R - FACE_Y*FACE_Y);
  s  = R / (R - f);
  rotate([90, 0, 0]) rotate_extrude($fn = RENDER_ALIGN ? $fn : $fn * 2) difference() {
    polygon([[rc, -FACE_Y + 0.4], [rk + 0.6, -FACE_Y + 0.4], [rc*s + 0.4, -yc*s + 0.4], [rc, -yc]]);
    translate([rc, -yc]) circle(f, $fn = 48);
  }
}
// ---------- 6 点弯头线空腔 ----------
// 前壳：切向 ±CAV_W/2、6 点那一侧，从 CAV_Y0 到分模面全挖空，只留外皮 CAV_WALL
module cavity_front(y1 = SPLIT + 0.01) intersection() {
  translate([-CAV_W/2, CAV_Y0, -60]) cube([CAV_W, y1 - CAV_Y0, 55]);
  sphere(R - CAV_WALL, $fn = 160);
}
// 后壳法兰：6 点扇形。插进去时后壳转了 +TWIST，线在后壳里的位置是 180 - TWIST，所以往小角度多开 TWIST
module cavity_rear() intersection() {
  ysector(180 - CAV_A - TWIST, 180 + CAV_A, FLANGE_IN - 0.01, R, SPLIT - 0.01, SPLIT + FLANGE_T + 0.01);
  sphere(R - WALL, $fn = 160);
}
// 弯头（插在 6 点的 USB 口上）：圆头 = 绕插头轴的椭圆柱（宽 A、前后 2C、厚 B、底边圆角），尾巴 = 往后到 D、厚 E。g = 往外放大
module elbow_head(g = 0) {
  yu = PUCK_FRONT + USB_DEPTH;
  r0 = PUCK_D/2;
  translate([0, yu, -r0 + 0.5]) mirror([0, 0, 1]) scale([(CAB_W/2 + g) / (CAB_F + g), 1, 1]) hull() {
    cylinder(r = CAB_F + g, h = 0.01, $fn = 64);
    translate([0, 0, CAB_H + 0.5 + g - CAB_RF]) rotate_extrude($fn = 64) translate([CAB_F + g - CAB_RF, 0]) circle(CAB_RF, $fn = 24);
  }
  hull() for (y = [yu, yu + CAB_B + g - 1], x = [-1, 1] * (CAB_TW/2 + g - 1))
    translate([x, y, -(r0 + CAB_E + g)]) cylinder(r = 1, h = CAB_E + g + 0.5, $fn = 24);
}
// 弯头线替身（检查 / 白膜用）：弯头 + 往后拐的线，从后壳出线口出去
module cable_dummy() {
  yu = PUCK_FRONT + USB_DEPTH;
  r0 = PUCK_D/2;
  elbow_head();
  zc = -(r0 + CAB_E / 2);
  ye = R * cos(BACK_USB_DOWN);   // 出线口中心
  ze = -R * sin(BACK_USB_DOWN);
  hull() { translate([0, yu + CAB_B - 0.5, zc]) sphere(d = CAB_D, $fn = 24);
           translate([0, SPLIT + 8, zc + 1]) sphere(d = CAB_D, $fn = 24); }
  hull() { translate([0, SPLIT + 8, zc + 1]) sphere(d = CAB_D, $fn = 24);
           translate([0, ye * 0.9, ze * 0.9]) sphere(d = CAB_D, $fn = 24); }
  hull() { translate([0, ye * 0.9, ze * 0.9]) sphere(d = CAB_D, $fn = 24);
           translate([0, ye * 1.15, ze * 1.15]) sphere(d = CAB_D, $fn = 24); }
}

// ---------- 旋转卡口 ----------
// 前壳：止口环 + 3 个卡耳（卡耳底面带斜坡，每 1° 一级台阶，一级 0.025）
module lug(a) for (d = [-LUG_W/2 : 1 : LUG_W/2 - 1])
  let (y = SPLIT + LUG_Y0 + k_RAMP * (d + 0.5))
    ysector(a + d, a + d + 1, COL_RO - 0.8, LUG_RO, y, y + LUG_T);
module collar() difference() {
  union() {
    difference() { ycyl(COL_RO, SPLIT - 0.01, SPLIT + COL_H, undef, $fn = 360); ycyl(COL_RI, SPLIT - 1, SPLIT + COL_H + 1, $fn = 360); }
    for (a = LUG_ANG) lug(a);
  }
  translate([-CAV_W/2, SPLIT - 1, -60]) cube([CAV_W, COL_H + 2, 55]);   // 6 点让线过去
}
// 后壳：环形槽 + 每个卡耳一条竖槽（在锁住位置往回 TWIST）+ 一段带斜坡底的横槽
LUG_SG = LUG_G / LUG_RO * 180 / PI;   // 竖槽两侧间隙换成角度
module bayonet_cuts() {
  // 竖槽、横槽从 COL_RO - 0.9 挖起，和环形槽重叠（否则环形槽的多边形和扇形之间会夹一条 0.006 的薄片）
  difference() { ycyl(COL_RO + COL_G, SPLIT - 0.01, SPLIT + BORE_D, undef, $fn = 360); ycyl(COL_RI - COL_GI, SPLIT - 1, SPLIT + BORE_D + 1, $fn = 360); }
  for (a = LUG_ANG) {
    ae = a - TWIST;
    ysector(ae - LUG_W/2 - LUG_SG, ae + LUG_W/2 + LUG_SG, COL_RO - 0.9, LUG_RO + LUG_G, SPLIT - 0.01, SPLIT + BORE_D);
    // 横槽：后壳角度 p 处的底 = 锁住时卡耳底面在该角度的高度（每级取低端，锁住时留 0.0125）
    for (p = [ae - LUG_W/2 : 1 : a + LUG_W/2 + END_G - 1])
      ysector(p, p + 1, COL_RO - 0.9, LUG_RO + LUG_G, SPLIT + LUG_Y0 + k_RAMP * (p - a), SPLIT + BORE_D);
  }
}

module head_cuts() {
  // 正面开口（外缘倒角 1mm）+ 切面外缘倒圆
  ycyl(OPEN_D/2 + 1.0, FACE_Y - 0.01, FACE_Y + 1.0, OPEN_D/2);
  ycyl(OPEN_D/2, FACE_Y, PUCK_FRONT + 0.01);
  face_fillet();
  // 本体槽
  ycyl(PR, PUCK_FRONT, SPLIT + 0.01);
  bump_channels();
  // 法兰内孔 + 后腔
  ycyl(FLANGE_IN, SPLIT - 0.01, SPLIT + FLANGE_T + 0.01);
  intersection() {
    sphere(R - WALL);
    translate([-50, SPLIT + FLANGE_T, -50]) cube(100);
  }
  // 侧面开孔（圆角孔形 + 孔口圆角）
  for (h = SIDE_HOLES) {
    side_hole(h[0], PUCK_FRONT + h[1], h[2], h[3], h[4] == "mic", h[4] == "key" ? KEY_RR : HOLE_R);
    if (h[4] == "key") key_pocket(h[0], PUCK_FRONT + h[1], h[2], h[3], h[7]);
  }
  grille();
  side_vents();
  // 6 点弯头线空腔（前壳 + 后壳法兰）
  cavity_front();
  cavity_rear();
  // 弯头底角：按弯头形状 + CAB_G 再往外挖，最薄留 CAV_MIN（只在前壳）
  intersection() { elbow_head(CAB_G); sphere(R - CAV_MIN, $fn = 200); translate([-50, -50, -50]) cube([100, 50 + SPLIT, 100]); }
  // 后部 USB-C 线出口（跑道形，两头全圆角；12-02 起按 Type-C 线护套开，线从里面直接穿出来）
  rotate([-BACK_USB_DOWN, 0, 0]) rotate([-90, 0, 0]) {
    translate([0, 0, R - WALL - 1.5]) linear_extrude(WALL + 4) hole2d(BACK_USB_W, BACK_USB_H, false, 0, BACK_USB_H/2);
    if (HOLE_EDGE) edge_fillet(BACK_USB_W, BACK_USB_H, false, 1, BACK_USB_H/2);
  }
  // 后壳卡口槽
  bayonet_cuts();
  Rs = sqrt(R*R - SPLIT*SPLIT);
  if (SEAM_SHADOW) {
    // 分模线阴影线：前半直壁（前壳边缘退 SEAM_W），后半 45° 斜面；剖面（半径, -y）
    rotate([90, 0, 0]) rotate_extrude($fn = RENDER_ALIGN ? $fn : $fn * 2)
      polygon([[Rs - SEAM_D, -(SPLIT - SEAM_W)], [Rs + 2, -(SPLIT - SEAM_W)], [Rs + 2, -(SPLIT + SEAM_D + 2)], [Rs - SEAM_D, -SPLIT]]);
    if (SV_SEAM) seam_vents(Rs);
  } else
    // （旧）分模线 V 槽
    rotate([90, 0, 0]) rotate_extrude($fn = RENDER_ALIGN ? $fn : $fn * 2)
      polygon([[Rs - SEAM_V, -SPLIT], [Rs + 1, -SPLIT + SEAM_V + 1], [Rs + 1, -SPLIT - SEAM_V - 1]]);
  // 正面细线圈（45° V 槽）
  if (FACE_RING) rotate([90, 0, 0]) rotate_extrude($fn = RENDER_ALIGN ? $fn : $fn * 2)
    polygon([[FACE_RING_R - FACE_RING_W/2, -FACE_Y + 0.01], [FACE_RING_R + FACE_RING_W/2, -FACE_Y + 0.01], [FACE_RING_R, -FACE_Y - FACE_RING_W/2]]);
}
// 阴影线出声通道：后壳法兰外圈挖轴向通道（半径 SVS_R0 → SVS_R1，从后腔通到分模面；外面离 45° 斜面留 0.8），
// 前壳分模面同位置挖 SVS_POCKET 高的浅槽，一直通到阴影线前半的直壁里。声音：后腔 → 通道 → 浅槽 → 阴影线。外面只看得到那一圈线。
SVS_R1 = 36.7;
// 前壳浅槽整段连通（分段的话段间的筋从阴影线里看得见，像虚线）；后壳通道分段，筋留在里面
module seam_vents(Rs) for (arc = SVS_ARCS) {
  for (a0 = [arc[0] : SVS_SEG + SVS_RIB : arc[1] - SVS_SEG])
    ysector(a0, a0 + SVS_SEG, SVS_R0, SVS_R1, SPLIT - SVS_POCKET, SPLIT + FLANGE_T + 1);
  ysector(arc[0], arc[1], SVS_R0, Rs - SEAM_D + 0.05, SPLIT - SVS_POCKET, SPLIT);
}

// 导向槽：在头部局部坐标里，x = 0 那个平面上、从球底（-Z）往后（+Y）转 φ 的一段弧
GUIDE_HA = GUIDE_L / 2 / (SEAT_R - 1) * 180 / PI;          // 凸筋半长换成角度
GUIDE_A0 = TILT_MIN - GUIDE_HA - 0.5;  GUIDE_A1 = TILT_MAX + GUIDE_HA + 0.5;
module guide_arc(r0, r1, w, a0, a1)
  rotate([0, 90, 0]) rotate([0, 0, a0]) rotate_extrude(angle = a1 - a0, $fn = 360)
    translate([r0, -w/2]) square([r1 - r0, w]);
module guide_groove() guide_arc(R - GUIDE_D, R + 1, GUIDE_W + 2*GUIDE_G, GUIDE_A0, GUIDE_A1);
module guide_boss()   if (GUIDE_BOSS > 0) guide_arc(R - WALL - GUIDE_BOSS, R - WALL + 0.01, GUIDE_W + 2*GUIDE_G + 3, GUIDE_A0 - 3, GUIDE_A1 + 3);
// 底座上的凸筋（世界坐标，在球窝底，前后向），顶面是和球同心的球面，两头圆
module guide_rib() translate([0, 0, CENTER_Z]) intersection() {
  difference() { sphere(SEAT_R + 0.3, $fn = 240); sphere(R - GUIDE_IN, $fn = 240); }   // 外面只多 0.3 埋进球窝面，不碰底下配重槽
  translate([0, 0, -SEAT_R - 2]) linear_extrude(10) offset(r = 0.3, $fn = 16) square([GUIDE_W - 0.6, GUIDE_L - 0.6], center = true);   // 方头（圆头时有效长度短，原地转晃 5°）
}

module head() {
  difference() {
    intersection() {
      if (RENDER_ALIGN) rotate([90, 0, 0]) sphere(R); else sphere(R);
      translate([-50, FACE_Y, -50]) cube(100);
    }
    head_cuts();
  }
}

module front_shell() union() {
  intersection() { head(); translate([-50, FACE_Y - 1, -50]) cube([100, SPLIT - FACE_Y + 1, 100]); }
  collar();
}
module rear_shell()  intersection() {
  difference() { union() { head(); intersection() { guide_boss(); sphere(R - 0.01); } } guide_groove(); }
  translate([-50, SPLIT, -50]) cube(100);
}

module base() union() {
  guide_rib();
  difference() {
    union() {
      cylinder(d1 = BASE_D1, d2 = BASE_D2, h = BASE_H - 1.5);
      translate([0, 0, BASE_H - 1.5]) cylinder(d1 = BASE_D2, d2 = BASE_D2 - 3, h = 1.5);
    }
    translate([0, 0, CENTER_Z]) sphere(SEAT_R);
    if (WEIGHT_H > 0) translate([0, 0, -0.01]) cylinder(d = WEIGHT_D, h = WEIGHT_H);
    // 球窝口圆角：圆角圆心离球心 SEAT_R + SEAT_F、离顶面 SEAT_F
    let (dz = CENTER_Z - BASE_H + SEAT_F, rc = sqrt(pow(SEAT_R + SEAT_F, 2) - dz*dz), k = SEAT_R / (SEAT_R + SEAT_F))
      rotate_extrude($fn = 160) difference() {
        polygon([[rc, BASE_H - SEAT_F], [rc, BASE_H + 0.02], [SEAT_RIM - 0.5, BASE_H + 0.02], [rc * k, CENTER_Z - dz * k]]);
        translate([rc, BASE_H - SEAT_F]) circle(SEAT_F, $fn = 48);
      }
    // 底边倒角
    rotate_extrude($fn = 160) polygon([[BASE_D1/2 - BASE_CH, -0.01], [BASE_D1/2 + 0.5, -0.01], [BASE_D1/2 + 0.5, BASE_CH + 0.01], [BASE_D1/2 - (BASE_D1 - BASE_D2)/2 * BASE_CH / (BASE_H - 1.5) - 0.001, BASE_CH + 0.01]]);
  }
}

// 本体替身（只用于预览）
module puck_dummy() {
  color("#2a2c30") ycyl(PUCK_D/2, PUCK_FRONT, PUCK_BACK);
  color("#111418") ycyl(GLASS_D/2, PUCK_FRONT - 0.3, PUCK_FRONT + 0.5);
}

module place_head() translate([0, 0, CENTER_Z]) rotate([-TILT, 0, 0]) children();

// 官方本体 STL 摆到本模型坐标（用 USB-C、挂绳孔、麦克风对准；STL 的 x=15 是正面，玻璃另加 0.5）。干涉模拟和渲染用
module body_official() intersection() {
  multmatrix([[0, 0, -1, 0], [-1, 0, 0, PUCK_FRONT + 15.5], [0, 1, 0, 0], [0, 0, 0, 1]]) import("../v1-整球底座/官方结构文件/StopWatch-官方结构.stl");
  sphere(35);   // 去掉 STL 里离群的一块
}
SEC_A = 45;
module sec_half() rotate([0, SEC_A, 0]) translate([-200, -100, -100]) cube([200, 200, 200]);
// 按键柱往里压 d（mm），模拟按下
module keys_pressed(d) for (h = SIDE_HOLES) if (h[4] == "key")
  rotate([0, h[0], 0]) translate([0, 0, -d]) rotate([0, -h[0], 0]) key_cap(h[0], PUCK_FRONT + h[1], h[2], h[3], h[5], h[6]);

// 带圆角的本体外形（只用于渲染）：背面边缘圆角 5，正面边缘圆角 0.8
module puck_round() {
  translate([0, PUCK_FRONT, 0]) rotate([-90, 0, 0])
    rotate_extrude($fn = 128) hull() {
      square([0.1, PUCK_T]);
      translate([PUCK_D/2 - 0.8, 0.8]) circle(0.8, $fn = 24);
      translate([PUCK_D/2 - 5, PUCK_T - 5]) circle(5, $fn = 48);
    }
}

module assembly() {
  color("#e9e7e2") base();
  translate([0, 0, CENTER_Z]) rotate([-TILT, 0, 0]) {
    color("#f4f3ef") front_shell();
    color("#f4f3ef") rear_shell();
    puck_dummy();
    color("#d8d6d0") keys();
    color("#333") cable_dummy();
  }
}
module keys() for (h = SIDE_HOLES) if (h[4] == "key") key_cap(h[0], PUCK_FRONT + h[1], h[2], h[3], h[5], h[6]);
// 打印摆放：法兰朝下排成一排
module keys_print() for (i = [0 : len(SIDE_HOLES) - 1]) let (h = SIDE_HOLES[i]) if (h[4] == "key")
  translate([i * 14, 0, -h[5]]) rotate([0, -h[0], 0]) translate([0, -(PUCK_FRONT + h[1]), 0])
    key_cap(h[0], PUCK_FRONT + h[1], h[2], h[3], h[5], h[6]);

// 卡口试装件只留的窄环
FIT_R0 = 26.5; FIT_R1 = 34;
module fit_ring(y0, y1) difference() { ycyl(FIT_R1, y0, y1); ycyl(FIT_R0, y0 - 1, y1 + 1); }

// 打印摆放：前壳正面朝下、后壳分模面朝下，都不用支撑
if (PART == "front")      translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) front_shell();
else if (PART == "rear")  translate([0, 0, -SPLIT]) rotate([90, 0, 0]) rear_shell();
else if (PART == "base")  base();
else if (PART == "keys")  keys_print();
// 整机一盘：前壳 / 后壳 / 底座 / 3 个按键柱，按打印方向摆好（X2D 热床 256×256 内）
else if (PART == "plate") {
  translate([-48,  35, 0]) translate([0, 0, -SPLIT]) rotate([90, 0, 0]) rear_shell();
  translate([ 45,  35, 0]) translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) front_shell();
  translate([ 45, -45, 0]) base();
  translate([-62, -45, 0]) keys_print();
}
// 卡口试装一盘：前壳分模面附近一圈（带止口环和卡耳）+ 后壳法兰一圈 + 按键试装圈 + 3 个按键柱
else if (PART == "fit_bay") {   // 只有卡口两环
  translate([-42, 0, 0]) translate([0, 0, -(SPLIT - 3)]) rotate([90, 0, 0]) intersection() { front_shell(); fit_ring(SPLIT - 3, SPLIT + 10); }
  translate([ 42, 0, 0]) translate([0, 0, -SPLIT]) rotate([90, 0, 0]) intersection() { rear_shell(); fit_ring(SPLIT - 1, SPLIT + BORE_D + 1.5); }
}
else if (PART == "fit_key_ring_only")   // 只有按键试装圈（带本体按键的推入通道）：本体放进去试推入、按键
  translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) intersection() { front_shell(); ycyl(PR + 4.0, FACE_Y - 1, SPLIT - 0.01); }
else if (PART == "fit_key_ring") {   // 只有按键试装圈 + 3 个按键柱
  translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) intersection() { front_shell(); ycyl(PR + 4.0, FACE_Y - 1, SPLIT - 0.01); }
  translate([50, -8, 0]) keys_print();
}
// 弯头试装件：前壳 6 点那一段（球心以下 15 起），带本体槽和弯头线腔；本体靠重力落在 6 点 = 弯头离壳最近的位置。正面朝下打
else if (PART == "fit_cab")
  translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) intersection() { front_shell(); translate([-50, FACE_Y - 1, -60]) cube([100, SPLIT - FACE_Y + 1, 60 - 15]); }
else if (PART == "fit_plate") {
  // 只留卡口那一圈：半径 FIT_R0～FIT_R1 的窄环（省时间；手感、松紧和整机一样）
  translate([-42, 42, 0]) translate([0, 0, -(SPLIT - 3)]) rotate([90, 0, 0]) intersection() { front_shell(); fit_ring(SPLIT - 3, SPLIT + 10); }
  translate([ 42, 42, 0]) translate([0, 0, -SPLIT]) rotate([90, 0, 0]) intersection() { rear_shell(); fit_ring(SPLIT - 1, SPLIT + BORE_D + 1.5); }
  translate([-30, -42, 0]) translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) intersection() { front_shell(); ycyl(PR + 4.0, FACE_Y - 1, SPLIT - 0.01); }
  translate([ 20, -50, 0]) keys_print();
}
// 卡口 / 线腔模拟（头部局部坐标）
else if (PART == "sim_bay")   intersection() { front_shell(); rotate([0, RHO, 0]) translate([0, DY, 0]) rear_shell(); }   // 应为空
else if (PART == "sim_cab_f") intersection() { front_shell(); cable_dummy(); }   // 应为空：弯头不碰前壳
else if (PART == "sim_cab_r") intersection() { rotate([0, RHO, 0]) rear_shell(); cable_dummy(); ycyl(40, -40, SPLIT + FLANGE_T + 3); }   // 应为空：拧的全程线不碰后壳法兰（出线口那段线是软的，拧时跟着摆，不查）
else if (PART == "sim_body")  intersection() { front_shell(); body_official(); }   // 应为空：本体不碰前壳
else if (PART == "sim_ins")   intersection() { front_shell(); translate([0, DY, 0]) body_official(); }   // 应为空：本体从后面推进去的全程（DY = 离装好位置还差多少）
// 底座导向：球按仰角 T、绕竖轴转 YAW、左右摆 ROLL 放在底座上，和底座的交集。点头全程应为空，转 / 摆应碰
else if (PART == "sim_seat")  intersection() { base(); translate([0, 0, CENTER_Z]) rotate([0, ROLL, 0]) rotate([0, 0, YAW]) rotate([-T, 0, 0]) union() { front_shell(); rear_shell(); } }
else if (PART == "guide_view") { color("#bbb") base(); translate([0, 0, 28]) place_head() { color("#888") front_shell(); color("#888") rear_shell(); } }   // 示意：球抬起 28，看凸筋和槽
else if (PART == "sim_cab_rr") intersection() { rear_shell(); cable_dummy(); }   // 应为空：线和整个后壳（含导向槽加厚）
else if (PART == "sim_bodyr") intersection() { rear_shell(); body_official(); }    // 应为空
else if (PART == "cable")     cable_dummy();
// 试装一盘：试装圈 + 3 个按键柱（按键柱排在圈外右侧）
else if (PART == "fit_keys") {
  translate([0, 0, -FACE_Y]) rotate([90, 0, 0]) intersection() { front_shell(); ycyl(PR + 4.0, FACE_Y - 1, SPLIT + 1); }
  translate([42, -14, 0]) keys_print();
}
// 快速试装圈：只保留前壳里半径 PR+4 以内的部分（本体槽 + 正面压边 + 按键孔），用来试贴合度
else if (PART == "fit")   translate([0, 0, -FACE_Y]) rotate([90, 0, 0])
                            intersection() { front_shell(); ycyl(PR + 4.0, FACE_Y - 1, SPLIT + 1); }
// 渲染用：按装配位置摆好的单个零件（给 Blender 导入）
else if (PART == "asm_front") place_head() front_shell();
else if (PART == "asm_rear")  place_head() rear_shell();
else if (PART == "asm_puck")  place_head() puck_round();
else if (PART == "asm_cable") place_head() cable_dummy();
else if (PART == "asm_base")  base();
else if (PART == "loc_front") front_shell();   // 头部局部坐标（白膜里的爆炸图用）
else if (PART == "loc_rear")  rear_shell();
else if (PART == "loc_keys")  keys();
else if (PART == "loc_body")  body_official();
else if (PART == "loc_cable") cable_dummy();
else if (PART == "loc_glass") ycyl(GLASS_D/2, PUCK_FRONT - 0.25, PUCK_FRONT + 0.6);
else if (PART == "asm_keys")  place_head() keys();
else if (PART == "asm_key")   place_head() let (h = SIDE_HOLES[KEY_I]) key_cap(h[0], PUCK_FRONT + h[1], h[2], h[3], h[5], h[6]);   // 单个按键柱，-D KEY_I=0/1/2
else if (PART == "asm_body")  place_head() body_official();
else if (PART == "sim_rest")  intersection() { body_official(); keys(); }                  // 应为空：装上不碰按键
else if (PART == "sim_press") intersection() { body_official(); keys_pressed(SIM_D); }     // 压 SIM_D 后碰到的部分 = 按键被按下
else if (PART == "sim_shell") intersection() { front_shell(); keys_pressed(SIM_D); }       // 应为空：压下去不刮前壳
else if (PART == "sim_out")   intersection() { front_shell(); keys_pressed(-SIM_D); }      // 往外拉 SIM_D，碰到 = 法兰卡住
// 剖面（渲染用）：过 SEC_A 钟点角那个按键的轴线切开，只留一半；头部局部坐标，不摆到底座上
else if (PART == "sec_front") intersection() { front_shell(); sec_half(); }
else if (PART == "sec_body")  intersection() { body_official(); sec_half(); }
else if (PART == "sec_keys")  intersection() { keys(); sec_half(); }
else if (PART == "asm_glass") place_head() ycyl(GLASS_D/2, PUCK_FRONT - 0.25, PUCK_FRONT + 0.6);
else if (PART == "section")difference() { assembly(); translate([0, -100, -10]) cube([100, 200, 200]); }
else if (PART == "thin") intersection() { elbow_head(CAB_G); difference() { sphere(R + 1, $fn = 200); sphere(R - CAV_WALL, $fn = 200); } }
else                      assembly();
