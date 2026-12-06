"""superbot 整球（定稿，12-03）：照 StopWatch 外壳 v2 放大 —— 整球 + 正面切平露屏 + 前后两半旋转卡口（同 StopWatch v2：按进去拧 20° 锁、反拧打开；12-03 一度改成整圈卡扣，因为装上拆不下又改回，那版存 superbot_ball_整圈卡扣版.py）+ 防转夹爪 + 麦克风进声槽（两侧偏前）+ 喇叭托槽（单独打、粘在后半里）+ 矮底座（球窝）
用法：blender -b -P superbot_ball.py -- <view> <out.png> [采样] [边长]
view：hero_front / hero_back / hero_side / noshell（不放壳看内部）/ section（过中线剖开）/ explode / compare（和圆饼比大小）/ build
内部件（屏、主板、喇叭、按键模块、线）照搬 ../v2-圆饼/blender/superbot_c.py；坐标同那边：正面看 x 右、y 上、z 朝外，玻璃正面 z=0
"""
import bpy, bmesh, sys, os, math, glob
from mathutils import Vector, Matrix, Euler

a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else ["build"]
VIEW = a[0]; OUT = a[1] if len(a) > 1 else ""
SAMPLES = int(a[2]) if len(a) > 2 else 64; RES = int(a[3]) if len(a) > 3 else 720
HERE = os.path.dirname(os.path.abspath(__file__))

# ================= 参数 =================
SR = 63.0; WALL = 2.4; BACK_Z = -45.0; BACK_IN = BACK_Z + WALL          # 外壳
TAPE = 0.8; FACE_Z = -6.0 - TAPE                                          # VHB 泡棉胶厚，壳正面
FL_T = 2.0; FL_R0 = 50.0                                                  # 贴胶内圈：厚、内半径
SCREEN_T = 6.0; LENS_D = 123.5
BOSS = [(sx * 37.5, sy * 37.5) for sx in (-1, 1) for sy in (-1, 1)]      # 屏背板 4 个 M4 凸台 Ø7、高 4
PCB_Z = (-8.9, -10.5); COVER_Z = -15.1                                     # 主板 PCB、背面黑盖
SPK = (99.0, 44.1, 20.75); FOAM = 1.0; SPK_Y0 = -20.0
SPK_Z0 = -94.0; SPK_Z1 = SPK_Z0 + SPK[2]       # 喇叭后面 / 前面 z：12-03 从贴屏后挪到后半里面的托槽（喇叭圆朝后对出声横槽，离麦克风远；旧版 superbot_ball_喇叭贴屏后版.py）
DRV = [(20.5, 2.05, 17.0, "被动盆"), (-18.5, 2.05, 17.5, "喇叭")]          # 背面两个圆（照片估）
# 按键模块 HS-KEY1L（官方图 33×23，实测 33.6×22.95）
BP = (33.6, 22.95, 1.6); SW_U = 7.7; HOLE_U = 11.5; HOLE_V = 8.0; HOLE_D = 4.7
T = 9.6; CAP_D = 11.44; CAP_H = 4.22; SKIRT_D = 12.9
DX = 11.0; YC = 37.0                                                       # 两个按钮中心（整球：两块板各偏 6°，间距比圆饼 8.2 加大）
PCB_FACE = BACK_IN + T                                                     # 按键板背面（没元件那面）的 z = -33
# USB-C 弯头（左边那个口），线往左出、在壳里拐向背面，从后壳出
USBC = [(-31.4, -22.3), (-16.9, -7.9)]; USB_Y = 34.5; USB_Z = -12.1; CABLE_D = 3.5
HDR = (-36.3, 15.8, -27.1, -21.9)                                          # 40 针母座
def hcol(k): return -34.4 + (k - 1) * 2.54
ROW_IN, ROW_OUT = -23.2, -25.8

# ================= 工具 =================
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene
GROUPS = {}
def link(ob, grp):
    sc.collection.objects.link(ob); GROUPS.setdefault(grp, []).append(ob); return ob
def mesh_from_bm(name, bm, mat, grp):
    me = bpy.data.meshes.new(name); bm.to_mesh(me); bm.free()
    ob = bpy.data.objects.new(name, me); me.materials.append(mat); return link(ob, grp)
def prism(name, poly, z0, z1, mat, grp="front"):
    bm = bmesh.new(); vs = [bm.verts.new((x, y, z0)) for x, y in poly]; f = bm.faces.new(vs)
    if f.normal.z > 0: f.normal_flip()
    r = bmesh.ops.extrude_face_region(bm, geom=[f]); top = [v for v in r["geom"] if isinstance(v, bmesh.types.BMVert)]
    bmesh.ops.translate(bm, vec=(0, 0, z1 - z0), verts=top); bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_from_bm(name, bm, mat, grp)
def rrect(cx, cy, w, h, r, n=6):
    pts = []
    for (qx, qy, a0) in ((cx + w/2 - r, cy + h/2 - r, 0), (cx - w/2 + r, cy + h/2 - r, 90), (cx - w/2 + r, cy - h/2 + r, 180), (cx + w/2 - r, cy - h/2 + r, 270)):
        for i in range(n + 1):
            t = math.radians(a0 + 90 * i / n); pts.append((qx + r * math.cos(t), qy + r * math.sin(t)))
    return pts
def box(name, lo, hi, mat, grp="front", r=0.0):
    w, h = hi[0] - lo[0], hi[1] - lo[1]
    if r > 0: return prism(name, rrect((lo[0]+hi[0])/2, (lo[1]+hi[1])/2, w, h, min(r, w/2-0.01, h/2-0.01)), lo[2], hi[2], mat, grp)
    return prism(name, [(lo[0], lo[1]), (hi[0], lo[1]), (hi[0], hi[1]), (lo[0], hi[1])], lo[2], hi[2], mat, grp)
def circ(cx, cy, r, n=48): return [(cx + r * math.cos(2*math.pi*i/n), cy + r * math.sin(2*math.pi*i/n)) for i in range(n)]
def cyl(name, cx, cy, r, z0, z1, mat, grp="front", n=48): return prism(name, circ(cx, cy, r, n), z0, z1, mat, grp)
def lathe(name, prof, mat, grp, seg=160):
    """prof: [(r, z)] 闭合轮廓，绕 z 轴转一圈"""
    bm = bmesh.new(); vs = [bm.verts.new((r, 0, z)) for r, z in prof]
    es = [bm.edges.new((vs[i], vs[(i+1) % len(vs)])) for i in range(len(vs))]
    bmesh.ops.spin(bm, geom=vs + es, cent=(0, 0, 0), axis=(0, 0, 1), angle=2*math.pi, steps=seg, use_merge=True)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-4); bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    return mesh_from_bm(name, bm, mat, grp)
def xform(ob, M):
    ob.data.transform(M); ob.data.update(); return ob
def apply_mods(ob):
    dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg))
    ob.modifiers.clear(); old = ob.data; ob.data = me; bpy.data.meshes.remove(old)
def boolean(ob, cutters, op="DIFFERENCE"):
    col = bpy.data.collections.new("cut");
    for c in cutters:
        for cc in c.users_collection: cc.objects.unlink(c)
        col.objects.link(c)
    m = ob.modifiers.new("b", "BOOLEAN"); m.operation = op; m.solver = "EXACT"; m.operand_type = "COLLECTION"; m.collection = col
    apply_mods(ob)
    for c in cutters:
        for g in GROUPS.values():
            if c in g: g.remove(c)
        bpy.data.objects.remove(c)
    bpy.data.collections.remove(col)
def cutter(fn, *args, **kw):
    ob = fn(*args, **kw); [GROUPS[g].remove(ob) for g in GROUPS if ob in GROUPS[g]]; return ob
def bevel(ob, w, seg=3, angle=40):
    m = ob.modifiers.new("bv", "BEVEL"); m.width = w; m.segments = seg; m.limit_method = "ANGLE"; m.angle_limit = math.radians(angle)
    apply_mods(ob); return ob
def smooth(ob, angle=35):
    for p in ob.data.polygons: p.use_smooth = True
    try:
        ob.data.set_sharp_from_angle(angle=math.radians(angle))
    except Exception: pass
def wire(name, pts, r, mat, grp="wires"):
    cu = bpy.data.curves.new(name, "CURVE"); cu.dimensions = "3D"; cu.bevel_depth = r; cu.bevel_resolution = 3; cu.use_fill_caps = True
    sp = cu.splines.new("BEZIER"); sp.bezier_points.add(len(pts) - 1)
    for bp, p in zip(sp.bezier_points, pts): bp.co = p; bp.handle_left_type = bp.handle_right_type = "AUTO"
    ob = bpy.data.objects.new(name, cu); cu.materials.append(mat); return link(ob, grp)

# ================= 材质 =================
def mat(name, color, rough, metal=0.0, coat=0.0, spec=0.5, sheen=0.0, emit=None):
    m = bpy.data.materials.new(name); m.use_nodes = True; p = m.node_tree.nodes["Principled BSDF"]
    p.inputs["Base Color"].default_value = (*color, 1); p.inputs["Roughness"].default_value = rough; p.inputs["Metallic"].default_value = metal
    for k, v in (("Coat Weight", coat), ("Coat Roughness", 0.02), ("Specular IOR Level", spec), ("Sheen Weight", sheen)):
        if k in p.inputs: p.inputs[k].default_value = v
    if emit: p.inputs["Emission Color"].default_value = (*emit, 1); p.inputs["Emission Strength"].default_value = 3
    return m, p
PLA, pp = mat("壳·PLA白", (0.86, 0.85, 0.82), 0.44, sheen=0.15, spec=0.45)
nt = PLA.node_tree; tex = nt.nodes.new("ShaderNodeTexNoise"); tex.inputs["Scale"].default_value = 1800
bmp = nt.nodes.new("ShaderNodeBump"); bmp.inputs["Strength"].default_value = 0.06; bmp.inputs["Distance"].default_value = 0.00003
nt.links.new(tex.outputs["Fac"], bmp.inputs["Height"]); nt.links.new(bmp.outputs["Normal"], pp.inputs["Normal"])
pp.inputs["Subsurface Weight"].default_value = 0.08; pp.inputs["Subsurface Radius"].default_value = (1, .85, .7); pp.inputs["Subsurface Scale"].default_value = 0.0015
BLACK = os.environ.get("SB_BLACK") == "1"   # 12-06 产品图：哑光黑 PLA（实际打的颜色）
if BLACK:
    pp.inputs["Base Color"].default_value = (0.018, 0.018, 0.019, 1); pp.inputs["Roughness"].default_value = float(os.environ.get("SB_ROUGH", 0.5))
    pp.inputs["Subsurface Weight"].default_value = 0.0; pp.inputs["Sheen Weight"].default_value = 0.25
PLA2, _ = mat("卡扣·PLA白（浅蓝标出）", (0.55, 0.72, 0.92), 0.44, sheen=0.1)
GLASS, gp = mat("玻璃", (0.0, 0.0, 0.0), 0.06, coat=1.0, spec=0.8)
FRAME, _ = mat("屏框·黑铝", (0.02, 0.02, 0.022), 0.35, metal=0.6)
PLATE, _ = mat("屏背板·铝", (0.55, 0.56, 0.58), 0.35, metal=1.0)
PCBM, _ = mat("PCB 黑", (0.012, 0.014, 0.016), 0.45)
COVER, _ = mat("主板背盖·黑", (0.03, 0.03, 0.033), 0.55, metal=0.3)
METAL, _ = mat("端口·镍", (0.75, 0.75, 0.74), 0.22, metal=1.0)
GOLD, _ = mat("针·金", (0.9, 0.7, 0.35), 0.25, metal=1.0)
NYLON, _ = mat("插座·白", (0.85, 0.83, 0.78), 0.5)
BLACKP, _ = mat("塑料·黑", (0.02, 0.02, 0.02), 0.5)
RED, _ = mat("按键帽·红", (0.75, 0.04, 0.03), 0.35)
KAPTON, _ = mat("排线·黄", (0.55, 0.28, 0.03), 0.3, coat=0.5)
SPKM, _ = mat("喇叭壳", (0.025, 0.025, 0.028), 0.6)
RUBBER, _ = mat("橡胶边", (0.06, 0.06, 0.065), 0.65)
CONE, _ = mat("振膜", (0.12, 0.12, 0.13), 0.4, metal=0.3)
FOAMM, _ = mat("泡棉", (0.75, 0.75, 0.72), 0.9)
TAPEM, _ = mat("VHB 胶", (0.08, 0.08, 0.09), 0.7)
W_Y, _ = mat("线·黄", (0.85, 0.65, 0.02), 0.45); W_R, _ = mat("线·红", (0.7, 0.03, 0.02), 0.45); W_K, _ = mat("线·黑", (0.02, 0.02, 0.02), 0.45)
CABLE, _ = mat("USB 线", (0.03, 0.03, 0.03), 0.55)
LED, _ = mat("电源灯", (1.0, 0.05, 0.02), 0.3, emit=(1.0, 0.05, 0.02))
SMD, _ = mat("贴片", (0.15, 0.13, 0.1), 0.4)

# ================= 屏 =================
lathe("屏框", [(LENS_D/2 - 0.2, -0.6), (SR - 0.6, -0.6), (SR, -1.2), (SR, -SCREEN_T + 0.6), (SR - 0.6, -SCREEN_T), (LENS_D/2 - 3, -SCREEN_T), (LENS_D/2 - 3, -0.6)], FRAME, "front")
lathe("玻璃", [(0.01, 0.0), (LENS_D/2 - 0.5, 0.0), (LENS_D/2, -0.5), (LENS_D/2, -1.1), (0.01, -1.1)], GLASS, "front")
for i, (bx, by) in enumerate(BOSS):
    b = cyl(f"M4凸台{i}", bx, by, 3.5, -10.0, -SCREEN_T + 0.01, PLATE)
    boolean(b, [cutter(cyl, "孔", bx, by, 1.7, -11, -5, PLATE)])

EYE = bpy.data.materials.new("眼睛"); EYE.use_nodes = True; _n = EYE.node_tree; _n.nodes.clear()
_e = _n.nodes.new("ShaderNodeEmission"); _e.inputs["Color"].default_value = (0.30, 0.85, 1.0, 1); _e.inputs["Strength"].default_value = 1.5
_n.links.new(_e.outputs[0], _n.nodes.new("ShaderNodeOutputMaterial").inputs[0])
for sx in (-1, 1):
    prism(f"眼睛{sx}", rrect(sx * 21, 6, 19, 30, 9.4, 10), 0.01, 0.05, EYE, "eyes")
# ================= 主板（DXF 轮廓，正面看）=================
def board_poly():
    p = []
    p += [(x, y) for x, y in rrect(0, 0.05, 85.4, 55.9, 2.5)][::-1]  # 先拿圆角矩形的点，下面再拼底部凸出
    # 重新按顺时针拼：上边 → 右边 → 右下凹弧 → 底部凸出 → 左下凹弧 → 左边
    q = []
    q += [(-40.2, 28.0), (40.2, 28.0)]
    q += [(42.7 - 2.5 + 2.5 * math.cos(math.radians(a)), 25.5 + 2.5 * math.sin(math.radians(a))) for a in range(75, -1, -15)]
    q += [(42.7, -26.4), (41.2, -27.9), (38.0, -27.9)]
    q += [(38.0 - 5.6 * math.sin(math.radians(a)), -33.5 + 5.6 * math.cos(math.radians(a))) for a in range(10, 91, 10)]
    q += [(32.4, -36.1), (31.7, -36.8), (-31.7, -36.8), (-32.4, -36.1)]
    q += [(-38.0 + 5.6 * math.sin(math.radians(a)), -33.5 + 5.6 * math.cos(math.radians(a))) for a in range(90, -1, -10)]
    q += [(-41.2, -27.9), (-42.7, -26.4)]
    q += [(-42.7 + 2.5 - 2.5 * math.cos(math.radians(a)), 25.5 + 2.5 * math.sin(math.radians(a))) for a in range(0, 90, 15)]
    return q[::-1]
BOARD = board_poly()
prism("主板 PCB", BOARD, PCB_Z[1], PCB_Z[0], PCBM)
prism("主板支架", [(x * 0.94, y * 0.94) for x, y in BOARD], PCB_Z[0], -SCREEN_T - 0.01, PLATE)
cov = prism("主板背盖", [(x * 0.985, y * 0.985 - 0.2) for x, y in BOARD], COVER_Z, PCB_Z[1] - 0.01, COVER)
bevel(cov, 0.8, 2)
boolean(cov, [cutter(box, "c1", (HDR[0] - 1.5, HDR[2] - 1.5, -20), (HDR[1] + 1.5, HDR[3] + 1.5, -5), COVER),
              cutter(box, "c2", (32.0, -5.2, -20), (45, 12.4, -5), COVER),
              cutter(box, "c3", (21.5, -26.2, -20), (45, -15.2, -5), COVER),
              cutter(box, "c4", (-33, 21.5, -20), (-6.5, 30, -5), COVER),
              cutter(box, "c5", (-21.5, -40, -20), (-11.5, -30.8, -5), COVER), cutter(box, "c6", (11.5, -40, -20), (21.5, -30.8, -5), COVER)])
# 端口
box("USB-A", (33.2, -4.1, -15.6), (43.6, 11.4, PCB_Z[1]), METAL, r=0.6)
box("USB-A 舌", (34.5, 2.6, -13.3), (43.4, 4.6, -11.8), BLACKP)
for i, (x0, x1) in enumerate(USBC):
    box(f"USB-C{i+1}", (x0, 22.6, PCB_Z[1] - 3.2), (x1, 29.1, PCB_Z[1]), METAL, r=1.4)
box("TF 卡座", (22.5, -25.2, PCB_Z[1] - 1.5), (40.7, -16.2, PCB_Z[1]), METAL, r=0.3)
box("喇叭座", (-22.0, 23.0, PCB_Z[1] - 4.0), (-17.0, 27.7, PCB_Z[1]), NYLON, r=0.3)
for i, x in enumerate((-16.4, 16.4)):
    box(f"小座{i}", (x - 3.8, -37.0, PCB_Z[1] - 3.0), (x + 3.8, -32.2, PCB_Z[1]), NYLON, r=0.3)
for i, (x, y) in enumerate(((-39, 17), (39, 17), (-39, -17), (39, -10))):
    cyl(f"板螺丝{i}", x, y, 2.4, PCB_Z[1] - 1.6, PCB_Z[1], METAL, n=24)
# 40 针母座
hd = box("40 针母座", (HDR[0], HDR[2], COVER_Z), (HDR[1], HDR[3], PCB_Z[1]), BLACKP, r=0.2)
boolean(hd, [cutter(box, f"h{k}{r}", (hcol(k) - 0.5, yy - 0.5, COVER_Z - 1), (hcol(k) + 0.5, yy + 0.5, COVER_Z + 2), BLACKP)
             for k in range(1, 21) for r, yy in (("i", ROW_IN), ("o", ROW_OUT))])
# 屏排线（贴在背板上）
box("屏排线", (-21.0, -50.0, -SCREEN_T - 0.35), (-8.5, -36.8, -SCREEN_T - 0.05), KAPTON, r=1.0)
box("屏排线补强", (-19.6, -48.8, -SCREEN_T - 1.2), (-10.6, -40.0, -SCREEN_T - 0.35), KAPTON, r=0.8)
box("触摸排线", (-8.6, -45.0, -SCREEN_T - 0.3), (10.0, -36.8, -SCREEN_T - 0.05), KAPTON, r=0.8)

# ================= 喇叭 =================
sp = box("喇叭", (-SPK[0]/2, SPK_Y0, SPK_Z0), (SPK[0]/2, SPK_Y0 + SPK[1], SPK_Z1), SPKM, "spk", r=4.0)
bevel(sp, 1.0, 3, 50)
for x, y, r, nm in DRV:
    boolean(sp, [cutter(cyl, "坑", x, y, r, SPK_Z0 - 1, SPK_Z0 + 1.2, SPKM, n=64)])
    lathe(nm + "折环", [(r - 3.2, 0), (r - 0.2, 0), (r - 0.2, 0.6), (r - 1.7, 1.6), (r - 3.2, 0.6)], RUBBER, "spk", 64)
    lathe(nm + "盆", [(0.01, 0.3), (r - 3.2, 0.3), (r - 3.2, 0.6), (0.01, 0.9)], CONE, "spk", 64)
    for o in GROUPS["spk"][-2:]: xform(o, Matrix.Translation((x, y, SPK_Z0 + 1.2)) @ Matrix.Scale(-1, 4, (0, 0, 1)))
    if nm == "喇叭": cyl("防尘帽", x, y, 7.5, SPK_Z0 - 0.6, SPK_Z0 + 0.2, CONE, "spk", n=48)

# ================= 按键模块 ×2 =================
def btn_module(side):          # side=+1 右（正面看）、-1 左；局部 u 朝外、v 朝上、w 朝后
    cx = side * DX
    def L(u, v, w): return (cx + side * u, YC + v, PCB_FACE - w)
    def lbox(name, u0, u1, v0, v1, w0, w1, m, r=0.0, grp="btn"):
        p0, p1 = L(u0, v0, w1), L(u1, v1, w0)
        return box(name, (min(p0[0], p1[0]), min(p0[1], p1[1]), min(p0[2], p1[2])), (max(p0[0], p1[0]), max(p0[1], p1[1]), max(p0[2], p1[2])), m, grp, r)
    nm = "右" if side > 0 else "左"
    pcb = lbox(f"{nm}键 PCB", -SW_U, BP[0] - SW_U, -BP[1]/2, BP[1]/2, 0, BP[2], PCBM, r=1.5)
    boolean(pcb, [cutter(cyl, "孔", *L(HOLE_U, s * HOLE_V, 0)[:2], HOLE_D/2, PCB_FACE - 3, PCB_FACE + 1, PCBM) for s in (-1, 1)])
    lbox(f"{nm}键 开关座", -6, 6, -6, 6, BP[2], BP[2] + 3.5, BLACKP, r=0.4)
    lbox(f"{nm}键 开关铁片", -5.6, 5.6, -5.6, 5.6, BP[2] + 3.5, BP[2] + 3.8, METAL, r=0.3)
    for su in (-1, 1):
        for sv in (-1, 1): lbox(f"{nm}键 焊盘", su * 6.3 - 1, su * 6.3 + 1, sv * 4.6 - 1.2, sv * 4.6 + 1.2, BP[2], BP[2] + 0.4, METAL)
    lbox(f"{nm}键 轴", -1.8, 1.8, -1.8, 1.8, BP[2] + 3.8, T - 1.5, BLACKP)
    sk = cyl(f"{nm}键 帽裙", cx, YC, SKIRT_D/2, PCB_FACE - T, PCB_FACE - T + 1.5, RED, "btn", 64)
    cp = cyl(f"{nm}键 帽", cx, YC, CAP_D/2, PCB_FACE - T - CAP_H, PCB_FACE - T, RED, "btn", 64); bevel(cp, 0.6, 3, 50)
    lbox(f"{nm}键 插座", 17.1, 25.0, -5.6, 5.4, BP[2], BP[2] + 6.0, NYLON, r=0.3)
    lbox(f"{nm}键 插头", 21.0, 29.5, -4.8, 4.6, BP[2] + 0.6, BP[2] + 5.4, NYLON, r=0.4)
    lbox(f"{nm}键 电源灯", 18.0, 19.6, 7.6, 9.6, BP[2], BP[2] + 0.6, LED)
    lbox(f"{nm}键 电阻", 23.0, 25.0, 7.8, 9.4, BP[2], BP[2] + 0.5, SMD)
    lbox(f"{nm}键 电阻2", 1.0, 3.0, 9.0, 10.6, BP[2], BP[2] + 0.5, SMD)
    return L
LB = {s: btn_module(s) for s in (-1, 1)}

# ================= 整球参数（StopWatch v2 Ø78 → 这里 Ø160）=================
RB = 80.0; WB = 3.2                         # 球半径、壁厚（12-04 质量优先：1.6 → 2.4，内外各 3 圈墙刚好填满；旧版 superbot_ball_1.6壁厚首版.py）
WK = 1.6                                    # 按键板那块内壁局部挖浅凹位、保持 1.6（不然按键模块要多往里退 0.8，帽子只露 0.65）
STEP = 0.0; CH_F = 0.0; CH_O = 0.0; CH_B = 0.8   # 12-05 定前框外沿不倒角（原 0.8）；12-04：前框外沿倒角、球底倒角（STEP = 前框凹进的台阶，12-04 改阴影线后不用，旧版 superbot_ball_台阶接缝版.py）；
SEAM_W, SEAM_D = 0.8, 1.2                   # 12-04 定接缝改**阴影线**（同 StopWatch v2 SEAM_SHADOW：0.5 / 0.8，这里球大一倍稍放大）：
                                            # 前框边缘往前退 SEAM_W（直壁，前框正面朝下打时在顶上、不悬空）、槽深 SEAM_D，后半是 45° 斜面（开口朝下打时贴热床、不悬空）
# 开孔外口 CH_O = 0：**孔口不倒角**（StopWatch v2 定，强度优先：槽口倒角会让槽间的筋变细）
ZF = 0.4                                    # 正面切平面 z（唇边前面）
ZC = ZF - 43.7                              # 球心 z：切面圆半径 = 67（比屏 Ø126 大一圈）
C0 = Vector((0, 0, ZC))
TILT = 20.0                                 # 放在底座上屏幕往上仰（同 StopWatch）
def rs(z, r=RB): return math.sqrt(max(r * r - (z - ZC) ** 2, 0.0))
BTN_EL = 40.0                               # 按键在背面往上的仰角（从球心看，0 = 正后方）
EXIT_EL = -25.0                             # 出线孔：背面往下 25°
BTN_YAW = float(os.environ.get("BTN_YAW", 6))   # 按键板外端往里偏的角度：板子是平的、球是弯的，偏一点插头那头才不顶球壁，按钮不用缩太深

# ================= 按键模块搬到球背面 =================
# 每个模块切在自己按钮那一点的球面上（法向 = 球心指向那点），再整体往里退 INSET，让两头的插头不碰球内壁
def rot_to(el, az):     # 把 (0,0,-1) 转到 球心→背面 (el 仰角, az 方位) 的方向
    return Matrix.Rotation(math.radians(el), 4, "X") @ Matrix.Rotation(math.radians(-az), 4, "Y")
def dir_of(el, az): return (rot_to(el, az) @ Vector((0, 0, -1, 0))).to_3d()
BM = {}
for s in (-1, 1):
    az = math.degrees(DX / RB) * s
    BM[s] = Matrix.Translation(C0 + dir_of(BTN_EL, az) * RB) @ rot_to(BTN_EL, az) @ Matrix.Rotation(math.radians(-s * BTN_YAW), 4, "Y") @ Matrix.Translation((-s * DX, -YC, -BACK_Z))
def mods(s): return [o for o in GROUPS["btn"] if o.name.startswith("右键" if s > 0 else "左键")]
INSET = 0.0
for s in (-1, 1):
    for o in mods(s): xform(o, BM[s])
    for o in mods(s):       # 帽子本来就要穿出去不算；帽裙离内壁留 0.2，其他件留 0.8
        if o.name.endswith("帽"): continue
        INSET = max(INSET, max((o.matrix_world @ v.co - C0).length for v in o.data.vertices) - (RB - WK - (0.2 if o.name.endswith("帽裙") else 0.8)))
    if os.environ.get("DBG"):
        for o in mods(s): print("  ", o.name, round(max((o.matrix_world @ v.co - C0).length for v in o.data.vertices) - (RB - WK), 2))
INSET = max(INSET, 0.0)
for s in (-1, 1):
    BM[s] = Matrix.Translation(-dir_of(BTN_EL, math.degrees(DX / RB) * s) * INSET) @ BM[s]
    for o in mods(s): xform(o, Matrix.Translation(-dir_of(BTN_EL, math.degrees(DX / RB) * s) * INSET))
print(f"按键模块整体往里退 INSET = {INSET:.2f}（帽子原来伸出球面 1.82）")
def LBW(s, u, v, w): return tuple(BM[s] @ Vector(LB[s](u, v, w)))

# ================= 杜邦线 + 按键线 =================
DUP = {-1: [(7, ROW_IN, W_Y), (9, ROW_IN, W_R), (5, ROW_IN, W_K)],
        1: [(6, ROW_IN, W_Y), (1, ROW_IN, W_R), (7, ROW_OUT, W_K)]}
for s, lst in DUP.items():
    for j, (k, row, m) in enumerate(lst):
        x = hcol(k)
        box(f"杜邦头 {k}{'里' if row == ROW_IN else '外'}", (x - 1.27, row - 1.27, COVER_Z - 14.0), (x + 1.27, row + 1.27, COVER_Z), BLACKP, "front", 0.2)
        cyl(f"杜邦针 {k}", x, row, 0.32, COVER_Z - 0.01, COVER_Z + 3.0, GOLD, "front", 12)
        dv = (j - 1) * 1.6
        p = [(x, row, COVER_Z - 14.0), (x, row, COVER_Z - 19.0), (s * (14 + j * 2), -16.0 + dv, -48.0), (s * (40 + j * 1.5), 10.0 + dv, -66.0), (s * (30 + j * 1.5), 33.0 + dv, -70.0),   # 喇叭挪到后面了 → 从喇叭上面绕过去
             
             LBW(s, 40.0, dv * 1.5, BP[2] + 3.0), LBW(s, 33.5, dv, BP[2] + 3.0), LBW(s, 29.7, (j - 1) * 2.5, BP[2] + 3.0)]
        wire(f"按键线 {k}", p, 0.65, m)
# 喇叭线（到底边右边那个小座，示意）
for j, m in enumerate((W_R, W_K)):
    wire(f"喇叭线{j}", [(SPK[0]/2 - 3, SPK_Y0 + 3, SPK_Z1 + 1.5 + j), (44, -10 - j, -62), (40, -28 - j, -34), (22, -36.5 - j * 0.8, -16), (16.4 + j - 0.5, -34.6, PCB_Z[1] - 3.0)], 0.5, m)

# ================= USB-C 弯头线 =================
ux = sum(USBC[0]) / 2
box("弯头 插头", (ux - 4.15, 22.6, USB_Z - 1.25), (ux + 4.15, 29.6, USB_Z + 1.25), METAL, "usb", 1.2)
om = box("弯头 外壳", (ux - 5.8, 29.4, USB_Z - 3.2), (ux + 5.8, 39.6, USB_Z + 3.2), CABLE, "usb", 2.5); bevel(om, 1.0, 3)
# ================= 整球外壳 =================
# 分模面 = 屏背面 + 1mm 泡棉（同 StopWatch：屏背后垫泡棉，后壳法兰压住）。前壳 = 正面压边 + 屏槽 + 止口环；后壳 = 法兰 + 球
OPEN_R = 62.0; LIP_Z = -0.6                 # 正面开口压在屏金属边上（同圆饼）
POCK_R = SR + 0.2                           # 屏槽
ZS = -SCREEN_T - 1.0                        # 分模面 z = -7
FL_IN = 59.0; FL_T = 7.0                    # 后壳法兰内半径（压屏背面外圈；主板角在 57.4）、厚
# 旋转卡口（StopWatch v2 放大）：前壳分模面立一圈止口环 + 3 个卡耳；后壳法兰里环形槽 + 竖槽 + 斜坡槽
COL_RI, COL_RO, COL_H = 64.2, 66.2, 5.5     # 止口环内外半径（壁 2.0）、高
COL_G, COL_GI = 0.15, 0.3                   # 槽外圈 / 内圈间隙
LUG_ANG = [0, 115, 245]                     # 卡耳钟点角（不对称，只有一个方向插得进）
LUG_W = 12.0; LUG_RO = 67.4; LUG_Y0 = 3.0; LUG_T = 2.0; LUG_G = 0.3
TWIST = 20.0; RAMP = 0.5; END_G = 1.0; ROOF = COL_H + 0.2
def clock(a): return 90.0 - a               # 钟点角 → 数学角（度）
def sweep(name, r0, r1, angs, zb, zt, mat_, grp):
    """沿角度扫一个矩形截面（r0..r1 × zb..zt(角)），angs 度"""
    bm = bmesh.new(); rings = []
    for a in angs:
        t = math.radians(a); c, s_ = math.cos(t), math.sin(t); z1 = zt(a) if callable(zt) else zt
        rings.append([bm.verts.new((r * c, r * s_, z)) for r, z in ((r0, zb), (r1, zb), (r1, z1), (r0, z1))])
    for a_, b_ in zip(rings, rings[1:]):
        for i in range(4): bm.faces.new((a_[i], a_[(i + 1) % 4], b_[(i + 1) % 4], b_[i]))
    bm.faces.new(rings[0][::-1]); bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); return mesh_from_bm(name, bm, mat_, grp)
def lin(a0, a1, n): return [a0 + (a1 - a0) * i / n for i in range(n + 1)]
def tube(name, p0, p1, r, mat_, grp, n=32):    # p0 → p1 的圆柱
    p0, p1 = Vector(p0), Vector(p1); d = p1 - p0
    o = prism(name, circ(0, 0, r, n), 0, d.length, mat_, grp)
    xform(o, Matrix.Translation(p0) @ Vector((0, 0, 1)).rotation_difference(d.normalized()).to_matrix().to_4x4()); return o

def ball(name, r, grp="tmp"):
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=96, v_segments=48, radius=r); bmesh.ops.translate(bm, vec=C0, verts=bm.verts)
    return mesh_from_bm(name, bm, PLA, grp)

def subdiv(loops, step=1.0):
    """几圈点数相同的闭合环：按第一圈每条边的长度统一加密（贴着球面才不会弦切进壁里）"""
    base = loops[0]; n = len(base); ks = [max(1, math.ceil(math.dist(base[i], base[(i + 1) % n]) / step)) for i in range(n)]
    out = []
    for lp in loops:
        q = []
        for i in range(n):
            a0, a1 = lp[i], lp[(i + 1) % n]
            for j in range(ks[i]): t = j / ks[i]; q.append((a0[0] + (a1[0] - a0[0]) * t, a0[1] + (a1[1] - a0[1]) * t))
        out.append(q)
    return out
def open_cut(name, outline, proj, stations=None):
    """开孔刀具（12-04）：outline(d) = 外扩 d 的 2D 轮廓；proj(x, y, R) = 轮廓点落到半径 R 球面上的 3D 点。
    stations [(d, R)] 从球里往外；默认 = 沿法向穿透 + 外口 CH_O×45° 倒角，最外一圈抬高 12 免得封口的弦切进壁里"""
    st = stations or ([(0.0, RB - WB - 1.5), (0.0, RB - CH_O), (CH_O + 1.0, RB + 1.0), (CH_O + 1.0, RB + 12.0)] if CH_O > 0 else [(0.0, RB - WB - 1.5), (0.0, RB + 12.0)])
    loops2 = subdiv([outline(d) for d, _ in st])
    bm = bmesh.new(); L = [[bm.verts.new(proj(x, y, R)) for x, y in lp] for lp, (_, R) in zip(loops2, st)]; n = len(L[0])
    for a_, b_ in zip(L, L[1:]):
        for i in range(n): bm.faces.new((a_[i], a_[(i + 1) % n], b_[(i + 1) % n], b_[i]))
    bm.faces.new(L[0]); bm.faces.new(L[-1][::-1])
    bmesh.ops.triangulate(bm, faces=[f for f in bm.faces if len(f.verts) > 4])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); return mesh_from_bm(name, bm, PLA, "tmp")

# ---- 前壳（正面压边 + 屏槽 + 止口环带凸筋）----
RF = RB - STEP; rf = rs(ZF, RF); zs_ = [ZF - 0.6 - (ZF - 0.6 - ZS) * i / 16 for i in range(17)]
# 开口内沿保持 0.4（唇边只有 1 厚，0.6 会削到 0.8 以下）
# 12-04 定 A：前框正面外沿 0.8 倒角 → R1.5 圆角（正面朝下打，圆角最底下约 0.4 悬空，先打试打件）；R_F = 0 退回倒角
R_F = float(os.environ.get("R_F", 0))                                     # 12-05 定：不要圆角，退回 0.8 斜角（圆角版存 superbot_ball_圆角版.py）
R_SF, R_SB, R_BOT = 0.0, 0.0, 0.0           # 接缝前框边 / 接缝后壳边 / 球底边 圆角（12-05 定：全部去掉，回到利落的棱 / 斜角）
RS_ = rs(ZS)
if R_F > 0:
    _fc = Vector((math.sqrt((RF - R_F) ** 2 - (ZF - R_F - ZC) ** 2), ZF - R_F))          # 圆角圆心（剖面 r, z）：贴正面、内切球面
    _fn = (_fc - Vector((0, ZC))).normalized(); _a0, _a1 = math.pi / 2, math.atan2(_fn.y, _fn.x)
    fil = [(_fc.x + R_F * math.cos(_a0 + (_a1 - _a0) * i / 12), _fc.y + R_F * math.sin(_a0 + (_a1 - _a0) * i / 12)) for i in range(13)]
    _zt = fil[-1][1]
else:
    fil = [(rf - CH_F, ZF)] if CH_F > 0 else []; _zt = ZF - 0.6 if CH_F > 0 else ZF + 0.3   # CH_F = 0：正面直接接球面，一条利落的棱（12-05 定）
_zp = ZS + SEAM_W
if R_SF > 0:
    _c2 = Vector((math.sqrt((RF - R_SF) ** 2 - (_zp + R_SF - ZC) ** 2), _zp + R_SF)); _n2 = (_c2 - Vector((0, ZC))).normalized()
    _b0, _b1 = math.atan2(_n2.y, _n2.x), -math.pi / 2
    fil2 = [(_c2.x + R_SF * math.cos(_b0 + (_b1 - _b0) * i / 10), _c2.y + R_SF * math.sin(_b0 + (_b1 - _b0) * i / 10)) for i in range(11)]
    _zb = fil2[0][1]
else:
    fil2 = [(rs(_zp, RF), _zp)]; _zb = _zp
zs_ = [_zt - 0.3 - (_zt - 0.3 - (_zb + 0.15)) * i / 16 for i in range(17)]
# 屏开口内沿（12-05 用户看试打件：这边能不能也圆）：0.4×45° 斜角 → R_LIP_IN 圆角（唇边只有 1.0 厚，R0.5 = 一半，圆角最深处仍留 0.5 直壁）
R_LIP_IN = 0.0                              # 12-05 定：回到 0.4×45° 斜角
CH_LIP_IN = float(os.environ.get("CH_LIP_IN", 0))   # 12-06 定（前框摔坏重打）：开口内沿也不倒角，直切；CH_LIP_IN=0.4 回到 12-05 版
_li = ([(OPEN_R, ZF - CH_LIP_IN), (OPEN_R + CH_LIP_IN, ZF)] if CH_LIP_IN > 0 else [(OPEN_R, ZF)]) if R_LIP_IN <= 0 else [(OPEN_R + R_LIP_IN + R_LIP_IN * math.cos(math.pi - (math.pi / 2) * i / 10), ZF - R_LIP_IN + R_LIP_IN * math.sin(math.pi - (math.pi / 2) * i / 10)) for i in range(11)]
prof = [(OPEN_R, LIP_Z)] + _li + fil + [(rs(z, RF), z) for z in zs_] + fil2 + [(RS_ - SEAM_D, ZS + SEAM_W), (RS_ - SEAM_D, ZS), (POCK_R, ZS), (POCK_R, LIP_Z)]
ring = lathe("前框", prof, PLA, "ring", 256)
col = lathe("止口环", [(COL_RI, ZS + 0.5), (COL_RO, ZS + 0.5), (COL_RO, ZS - COL_H + 0.4), (COL_RO - 0.4, ZS - COL_H), (COL_RI, ZS - COL_H)], PLA, "ring", 256)
lugs = [sweep("卡耳", COL_RO - 0.5, LUG_RO, lin(clock(a) - LUG_W / 2, clock(a) + LUG_W / 2, 8), ZS - LUG_Y0 - LUG_T, ZS - LUG_Y0, PLA, "ring") for a in LUG_ANG]
boolean(ring, [col] + lugs, "UNION")

# ---- 后壳（法兰 + 球）----
a_s = math.asin((ZS - ZC) / RB); a_i = math.asin((ZS - FL_T - ZC) / (RB - WB))
outer = [(RB * math.cos(a), ZC + RB * math.sin(a)) for a in lin(a_s, -math.pi / 2, 160)]
inner = [((RB - WB) * math.cos(a), ZC + (RB - WB) * math.sin(a)) for a in lin(-math.pi / 2, a_i, 48)]
outer[-1] = (0.01, ZC - RB); inner[0] = (0.01, ZC - RB + WB)
SEAMLESS = os.environ.get("SEAMLESS") == "1"   # 12-03 产品图用：后壳外沿不倒 0.4 角，前后壳接缝处是一整条顺滑圆弧（打印件不变）
# 阴影线后半：从 (RS - SEAM_D, ZS) 起 45° 往外往后，交到球面（二分）
_lo, _hi = 0.0, 10.0
for _ in range(50):
    _t = (_lo + _hi) / 2
    if math.hypot(rs(ZS) - SEAM_D + _t, ZS - _t - ZC) < RB: _lo = _t
    else: _hi = _t
SH_P = (rs(ZS) - SEAM_D + _lo, ZS - _lo)
# 后壳接缝边圆角（12-04）：45° 斜面和球面的交线（夹角只有约 18°，很钝）；圆心离斜面 R、离球心 RB - R，沿斜面二分
SH_FIL = [SH_P]; SH_IN = [(rs(ZS) - SEAM_D, ZS)]
if R_SB > 0:
    _P0 = Vector((rs(ZS) - SEAM_D, ZS)); _d = Vector((1, -1)).normalized(); _m = Vector((-1, -1)).normalized(); _S = Vector((0, ZC))
    _lo2, _hi2 = 0.0, 2 * _lo + 5
    for _ in range(60):
        _t2 = (_lo2 + _hi2) / 2
        if ((_P0 + _d * _t2 + _m * R_SB) - _S).length < RB - R_SB: _lo2 = _t2
        else: _hi2 = _t2
    _c3 = _P0 + _d * _lo2 + _m * R_SB; _n3 = (_c3 - _S).normalized()
    _e0, _e1 = math.atan2(-_m.y, -_m.x), math.atan2(_n3.y, _n3.x)
    SH_FIL = [(_c3.x + R_SB * math.cos(_e0 + (_e1 - _e0) * i / 8), _c3.y + R_SB * math.sin(_e0 + (_e1 - _e0) * i / 8)) for i in range(9)]
    # 斜面下沿（后壳贴合面 z = ZS 接 45° 斜面的那条棱，侧面看接缝最下面的尖角；12-04 用户指出）也倒 R_SB：转角 45°，切线长 R·tan22.5°
    _tl = R_SB * math.tan(math.radians(22.5)); _T1 = _P0 - Vector((_tl, 0)); _c4 = _T1 + Vector((0, -R_SB))
    _k0, _k1 = math.pi / 2, math.pi / 4
    SH_IN = [(_c4.x + R_SB * math.cos(_k0 + (_k1 - _k0) * i / 6), _c4.y + R_SB * math.sin(_k0 + (_k1 - _k0) * i / 6)) for i in range(7)]
    print(f"后壳接缝边圆角 R{R_SB}：两面夹角 {math.degrees(_e0 - _e1):.1f}°，斜面上让出 {_lo - _lo2:.2f}")
# 12-04 第三次（用户：接缝最下面那个尖还不是圆角）：后壳唇边整段改成一段圆弧（贴合面 → 球面，相切），缝深仍 SEAM_D；
# 半径按「圆弧在贴合面上的切点 = rs(ZS) - SEAM_D」二分（约 R2）；SHELL_LIP=bevel 退回 45° 斜面 + R0.4
if os.environ.get("SHELL_LIP", "bevel") == "arc":     # 12-05 定：默认回 45° 斜面（不倒圆）
    def _lip(R):
        c = Vector((math.sqrt((RB - R) ** 2 - (ZS - R - ZC) ** 2), ZS - R)); return c
    _r0, _r1 = 0.2, 6.0
    for _ in range(60):
        _rm = (_r0 + _r1) / 2
        if _lip(_rm).x > rs(ZS) - SEAM_D: _r0 = _rm
        else: _r1 = _rm
    R_LIP = _r0; _cl = _lip(R_LIP); _nl = (_cl - Vector((0, ZC))).normalized()
    _h0, _h1 = math.pi / 2, math.atan2(_nl.y, _nl.x)
    SH_IN = []; SH_FIL = [(_cl.x + R_LIP * math.cos(_h0 + (_h1 - _h0) * i / 20), _cl.y + R_LIP * math.sin(_h0 + (_h1 - _h0) * i / 20)) for i in range(21)]
    print(f"后壳唇边圆弧 R{R_LIP:.2f}（转角 {math.degrees(_h0 - _h1):.0f}°，贴热床那段悬空高 {R_LIP * (1 - math.cos(math.pi / 4)):.2f}）")
prof = ([(FL_IN + 0.6, ZS), (rs(ZS), ZS)] if SEAMLESS else [(FL_IN + 0.6, ZS)] + SH_IN + SH_FIL) + [q for q in outer[1:] if q[1] < (ZS if SEAMLESS else SH_FIL[-1][1]) - 0.2] + inner + [(FL_IN, ZS - FL_T), (FL_IN, ZS - 0.6)]
shell = lathe("后壳", prof, PLA, "shell", 256)
# 球底切平（不要底座直接立桌上）：先把底板并进刚转出来的球壳再切，后面再加夹爪、销、开孔（放最后并会把别处弄破面）
FLAT = float(os.environ.get("FLAT", 15))     # 12-03 定：切 15mm（FLAT=0 回到带底座，旧版 superbot_ball_带底座版.py）
TILT_M = Matrix.Translation(C0) @ Matrix.Rotation(math.radians(-TILT), 4, "X") @ Matrix.Translation(-C0)   # 球坐标 → 摆正（屏仰 TILT）
if FLAT > 0:
    UP_M = TILT_M.inverted() @ Matrix.Translation((0, -(RB - FLAT), ZC)) @ Matrix.Rotation(math.radians(-90), 4, "X")   # 局部 z → 摆正后的 +y，原点在桌面
    bm_ = bmesh.new(); bmesh.ops.create_uvsphere(bm_, u_segments=256, v_segments=128, radius=RB - WB / 2); bmesh.ops.translate(bm_, vec=C0, verts=bm_.verts)
    plate = cyl("底板", 0, 0, 70, -2.0, WB, PLA, "tmp", 128); xform(plate, UP_M)
    boolean(plate, [mesh_from_bm("裁", bm_, PLA, "tmp")], "INTERSECT")   # 底板边埋在球壁中间
    cutb = cutter(cyl, "切底", 0, 0, 200, -100, 0, PLA, n=64); xform(cutb, UP_M)
    CEN_ = RB - FLAT; R0 = math.sqrt(RB * RB - CEN_ * CEN_); f0 = math.acos(CEN_ / RB) + CH_B / RB
    P1 = Vector((R0 - CH_B, 0)); P2 = Vector((RB * math.sin(f0), CEN_ - RB * math.cos(f0))); u_ = (P2 - P1).normalized()
    A_, B_ = P1 - u_ * 1.5, P2 + u_ * 1.5
    if R_BOT > 0:     # 12-04：圆角 R_BOT（圆心离底面 R、离球心 RB - R）；刀具 = 圆弧外面那块
        _cb = Vector((math.sqrt((RB - R_BOT) ** 2 - (CEN_ - R_BOT) ** 2), R_BOT)); _nb = (_cb - Vector((0, CEN_))).normalized()
        _g0, _g1 = -math.pi / 2, math.atan2(_nb.y, _nb.x)
        arc = [(_cb.x + R_BOT * math.cos(_g0 + (_g1 - _g0) * i / 16), _cb.y + R_BOT * math.sin(_g0 + (_g1 - _g0) * i / 16)) for i in range(17)]
        chb = lathe("底边圆角", [(arc[0][0], -1.5)] + arc + [(RB + 5, arc[-1][1]), (RB + 5, -1.5)], PLA, "tmp", 256); xform(chb, UP_M)
    else:
        chb = lathe("底边倒角", [(A_.x, A_.y), (B_.x, B_.y), (RB + 5, B_.y), (RB + 5, A_.y)], PLA, "tmp", 256); xform(chb, UP_M)
    boolean(shell, [plate], "UNION"); boolean(shell, [cutb]); BOT_CUT = chb   # 底边圆角放到所有开孔之后再切（先切的话后面开孔的布尔会在卡口槽那里出非流形边）
    GROUPS.pop("tmp", None)
cuts = [lathe("环形槽", [(COL_RI - COL_GI, ZS + 1), (COL_RO + COL_G + 0.5, ZS + 1), (COL_RO + COL_G, ZS - 0.5), (COL_RO + COL_G, ZS - ROOF), (COL_RI - COL_GI, ZS - ROOF)], PLA, "tmp", 256)]
gw = math.degrees(LUG_G / LUG_RO)
for a in LUG_ANG:
    t0 = clock(a); k = RAMP / TWIST
    # 斜坡槽：锁住时卡耳在 t0；插进去时在 t0+TWIST（分模面还差 RAMP）；拧回 t0 顶面压下来、分模面贴紧
    cuts.append(sweep("斜坡槽", COL_RO - 0.2, LUG_RO + LUG_G, lin(t0 - LUG_W / 2 - END_G - gw, t0 + TWIST + LUG_W / 2 + gw, 24), ZS - ROOF,
                      lambda x, t0=t0, k=k: ZS - LUG_Y0 + k * max(0.0, x - t0 + LUG_W / 2), PLA, "tmp"))
    cuts.append(sweep("竖槽", COL_RO - 0.2, LUG_RO + LUG_G, lin(t0 + TWIST - LUG_W / 2 - gw, t0 + TWIST + LUG_W / 2 + gw, 6), ZS - ROOF, ZS + 1, PLA, "tmp"))
# 防转夹爪：屏背面 4 个 M4 凸台（Ø7、伸出 4），每个凸台两边各一块，从法兰伸进去夹住 → 屏不会跟着转
# 正方形排布 4 个方向都插得进，后壳方向靠 USB 线和按键自己对（装的时候看着摆）
CLAW_R = (50.0, FL_IN + 0.5); CLAW_Z = (-10.6, ZS); CLAW_A = (math.degrees(3.8 / 53.0), math.degrees(7.3 / 53.0))
claws = []
for bx, by in BOSS:
    a0 = math.degrees(math.atan2(by, bx))
    for sd in (-1, 1):
        if bx < 0 < by and sd < 0: continue     # 左上凸台靠 USB 弯头那边让开，只留一块
        claws.append(sweep("防转夹爪", CLAW_R[0], CLAW_R[1], lin(a0 + sd * CLAW_A[0], a0 + sd * CLAW_A[1], 4), CLAW_Z[0], CLAW_Z[1], PLA2, "shell"))
boolean(shell, claws, "UNION")
# 麦克风进声槽 ×2（12-03 定方案 A：不要导音管 —— 管子细、对不准就堵，还要支撑；旧版 superbot_ball_导音管版.py）
# 麦克风在主板背面底边（官方板图，正面看约 (±25, -35.4)，孔朝后）。没有管子，声音先进球腔再到麦克风，槽开在哪都行 →
# 开在后半两侧偏前、偏下（球心看：往前 0.2、往下 0.35），摆上底座后朝侧前方、略往下，正对坐在前面的人（12-03 从正后方挪过来）
MIC = [(25.0, -35.4), (-25.0, -35.4)]
# 12-04 第二版：槽平行前框（用平行于屏幕的平面切球面 → 每条槽是和前框同心的一段圆弧），侧面看和接缝、前框平行；
# 后半开口朝下打，这个方向正好平行打印层，槽顶是水平搭桥、长边在同一层里（原来对桌面水平，和层斜交 20°，槽顶是很平的悬垂）
# 位置：槽组中心摆正后从正前方往侧面转 72°、往下 30°（同上一版）；10 条 × 长 14（搭桥短一点）× 宽 1.6，行距 3.2，面积和 8×18 差不多
MIC_N, MIC_L, MIC_W, MIC_P = 10, 14.0, 1.6, 3.2
# 12-04 第三版（点阵）：全机基准 0.8 —— 孔 Ø2.4（3×）、孔距 4.0（5×）；进声改成 3 条和前框同心的弧 × 8 个圆孔，和背面点阵同一种孔（旧槽版 superbot_ball_横槽版.py）
HOLE_D, HOLE_P = 3.2, 4.8; MIC_ROWS, MIC_COLS = 2, 6      # 第二次：孔 Ø3.2（4×0.8）、孔距 4.8（6×），孔间筋 1.6；孔数砍半、面积不减
MIC_TH, MIC_EL = 72.0, -30.0
TILT_R = Matrix.Rotation(math.radians(TILT), 3, "X")     # 摆正 → 球坐标
_e, _t = math.radians(MIC_EL), math.radians(MIC_TH)
_dc = TILT_R @ Vector((math.cos(_e) * math.sin(_t), math.sin(_e), math.cos(_e) * math.cos(_t)))
MIC_H0 = RB * _dc.z; MIC_PHI = math.atan2(_dc.y, _dc.x)          # 槽组中心：离球心的 z、绕屏幕轴的角
def proj_mic(sx):
    def f(sv, t, R):           # sv 沿圆弧（弧长），t 沿屏幕轴
        zr = MIC_H0 + t; rxy = math.sqrt(max(RB * RB - zr * zr, 1.0)); ph = MIC_PHI + sv / rxy
        return C0 + Vector((sx * math.cos(ph) * rxy, math.sin(ph) * rxy, zr)).normalized() * R
    return f
MIC_OUT = [proj_mic(sx)(0.0, 0.0, RB) for sx in (1, -1)]
for sx in (1, -1):
    for k in range(MIC_ROWS):
        tk = (k - (MIC_ROWS - 1) / 2) * HOLE_P
        for j in range(MIC_COLS):
            sj = (j - (MIC_COLS - 1) / 2) * HOLE_P
            cuts.append(open_cut("进声孔", lambda d, tk=tk, sj=sj: circ(sj, tk, HOLE_D / 2 + d, 32), proj_mic(sx)))
for t_ in (-(MIC_ROWS - 1) / 2 * HOLE_P, (MIC_ROWS - 1) / 2 * HOLE_P):
    q = TILT_M @ proj_mic(1)(0.0, t_, RB); print(f"进声槽 端行：球坐标 z {C0.z + MIC_H0 + t_:.1f}（法兰底 {ZS - FL_T:.1f}），摆正后离桌 {q.y + (RB - FLAT) - C0.y if FLAT > 0 else 0:.1f}")
# 定位销 ×4（12-03 改：原来劈缝 + 倒刺卡扣，斜着打一掰就断、卡不住 → 旧版 superbot_ball_卡扣销版.py）
# 实心销只管对位（板孔 4.7、销 4.3，缝给胶），垫柱 Ø9 + 根部 45° 斜角加强，板子用胶固定
PEG_R = 4.5; PEG_FIL = 2.0; PIN_R = 2.15; PIN_OUT = 1.5
pegs = []
for s in (-1, 1):
    for sv in (-1, 1):
        hx, hy, _ = LB[s](HOLE_U, sv * HOLE_V, 0)
        z_out, z_top = BACK_Z - 12, PCB_FACE - BP[2]
        lo, hi = z_out, z_top                       # 沿销轴找球壳内表面（局部 z）
        for _ in range(40):
            m = (lo + hi) / 2
            if ((BM[s] @ Vector((hx, hy, m))) - C0).length > RB - WK: lo = m
            else: hi = m
        zin = lo
        rb = PEG_R + PEG_FIL + 0.6
        pc = lathe("卡扣销", [(0, z_out), (rb, z_out), (rb, zin - 0.6), (PEG_R, zin + PEG_FIL), (PEG_R, z_top), (PIN_R, z_top), (PIN_R, PCB_FACE + PIN_OUT), (0, PCB_FACE + PIN_OUT)], PLA2, "shell", 64)
        xform(pc, Matrix.Translation((hx, hy, 0)))
        xform(pc, BM[s]); boolean(pc, [ball("裁", RB - 0.4)], "INTERSECT"); pegs.append(pc)
# 按键板凹位（12-04）：板子投影范围 + 1.5 内，内壁挖到半径 RB - WK（壁 1.6），先挖再并定位销
pockets = []
for s in (-1, 1):
    u0, u1, v0, v1 = -SW_U - 1.5, 42.0, -13.0, 13.0       # u 到 42：插头外面出线那一段也让开（按键线在那里弯回来）
    xa, xb = sorted((s * DX + s * u0, s * DX + s * u1))
    pk = box("按键凹位", (xa, YC + v0, PCB_FACE - 30), (xb, YC + v1, PCB_FACE + 10), PLA, "tmp", 3.0); xform(pk, BM[s])
    boolean(pk, [ball("裁", RB - WK)], "INTERSECT"); pockets.append(pk)
boolean(shell, pockets)
boolean(shell, pegs, "UNION")
# 开孔：按键（跟模块走，孔做成管子一直通到帽子）、出声横槽、出线长孔
for s in (-1, 1):
    h = cutter(cyl, "键孔", s * DX, YC, 11.9 / 2, BACK_Z - 6, BACK_IN + 1.5, PLA, n=64); xform(h, BM[s]); cuts.append(h)
    def proj_key(x, y, R, s=s):      # 沿按键轴找到半径 R 的球面
        lo, hi = BACK_Z - 20, BACK_Z + 15
        for _ in range(40):
            m = (lo + hi) / 2
            if ((BM[s] @ Vector((s * DX + x, YC + y, m))) - C0).length > R: lo = m
            else: hi = m
        return BM[s] @ Vector((s * DX + x, YC + y, lo))
    if CH_O > 0: cuts.append(open_cut("键孔倒角", lambda d: circ(0, 0, 11.9 / 2 + d, 64), proj_key, [(-0.4, RB - CH_O - 0.4), (CH_O + 1.0, RB + 1.0), (CH_O + 1.0, RB + 4.0)]))
# 背面出声（12-04 第三版）：方格圆孔点阵（博朗 T3 / LE），孔 Ø2.4、孔距 4.0，收在弧长半径 32 的圆里（Ø64 = 屏开口 Ø124 的一半）；
# 中心对喇叭中心高度（y 2.05），孔在球面上按弧长排（等距方位投影），边上孔距也是 4.0；旧横槽版 superbot_ball_横槽版.py
GRILLE_R, GRILLE_Y = 32.0, 2.05; GRILLE_NX, GRILLE_NY = 15, 6   # 第二次：只对着喇叭那块，矩形 15 × 6 = 90 孔（约 70 × 27，喇叭 99 × 44、两个圆心 x -18.5 / 20.5）
_gp = Vector((0, GRILLE_Y, -math.sqrt(RB * RB - GRILLE_Y ** 2))).normalized(); _gx = Vector((1, 0, 0)); _gy = _gx.cross(_gp)
def proj_back(x, y, R):
    r = math.hypot(x, y); th = r / RB
    d = _gp * math.cos(th) + ((_gx * x + _gy * y) / r * math.sin(th) if r > 1e-9 else Vector())
    return C0 + d.normalized() * R
_nh = 0
for i in range(GRILLE_NX):
    for j in range(GRILLE_NY):
        cx, cy = (i - (GRILLE_NX - 1) / 2) * HOLE_P, (j - (GRILLE_NY - 1) / 2) * HOLE_P
        cuts.append(open_cut("出声孔", lambda d, cx=cx, cy=cy: circ(cx, cy, HOLE_D / 2 + d, 32), proj_back)); _nh += 1
print(f"背面出声孔 {_nh} 个，开孔面积 {_nh * math.pi * (HOLE_D / 2) ** 2:.0f} mm²")
EXIT_HOLE = (13.0, 7.5); EXIT_F = Matrix.Translation(C0 + dir_of(EXIT_EL, 0) * RB) @ rot_to(EXIT_EL, 0)
def proj_exit(x, y, R): return C0 + ((EXIT_F @ Vector((x, y, 0))) - C0).normalized() * R
cuts.append(open_cut("出线孔", lambda d: rrect(0, 0, EXIT_HOLE[0] + 2 * d, EXIT_HOLE[1] + 2 * d, EXIT_HOLE[1] / 2 + d - 0.01), proj_exit))
GROUPS.pop("tmp", None)
boolean(shell, cuts)
if FLAT > 0:       # 底边圆角用 MANIFOLD 切（EXACT 会把卡口槽那里重新三角化出非流形边）
    _m = shell.modifiers.new("底边圆角", "BOOLEAN"); _m.operation = "DIFFERENCE"; _m.solver = "MANIFOLD"; _m.object = BOT_CUT
    apply_mods(shell); bpy.data.objects.remove(BOT_CUT)

# ---- 喇叭托槽（单独打一件，开口朝下平放打，不用支撑；胶水粘在后半里面，窗口对准出声横槽）----
# 方框套住喇叭（单边留 0.3）；底下一圈 45° 斜坡（宽 3）托住喇叭后沿、自己对中（斜坡上点几滴热熔胶固定）；
# 外面一圈 45° 斜脚（宽 4）贴合球内壁，胶水涂在脚底。斜坡、斜脚开口朝下打时都是 45°，不用支撑（12-03 从平台阶 + 平脚改，旧版 superbot_ball_托槽平台阶版.py）
TR_G, TR_W, TR_LIP, TR_H, TR_FOOT, TR_R = 0.3, 1.6, 3.0, 12.0, 4.0, 4.0
tcy = SPK_Y0 + SPK[1] / 2; iw, ih = SPK[0] + 2 * TR_G, SPK[1] + 2 * TR_G; ow, oh = iw + 2 * TR_W, ih + 2 * TR_W
ztop = SPK_Z0 + TR_H; zsl = SPK_Z0 + 1.3                       # 斜坡上沿 z：喇叭后沿 1mm 倒角正好贴在斜坡上
def fine_ball(name, r):
    bm = bmesh.new(); bmesh.ops.create_uvsphere(bm, u_segments=256, v_segments=128, radius=r); bmesh.ops.translate(bm, vec=C0, verts=bm.verts)
    return mesh_from_bm(name, bm, PLA, "tmp")
def zsph(x, y): return ZC - math.sqrt((RB - WB) ** 2 - x * x - y * y)          # 球内壁 z
def dens(A, B, step=1.5):     # 两圈点数相同的环一起加密：直边上也要有点，脚才跟得上球面
    n = len(A); A2, B2 = [], []
    for i in range(n):
        a0, a1, b0, b1 = A[i], A[(i + 1) % n], B[i], B[(i + 1) % n]
        k = max(1, math.ceil(max(math.dist(a0, a1), math.dist(b0, b1)) / step))
        for j in range(k):
            t = j / k; A2.append((a0[0] + (a1[0] - a0[0]) * t, a0[1] + (a1[1] - a0[1]) * t)); B2.append((b0[0] + (b1[0] - b0[0]) * t, b0[1] + (b1[1] - b0[1]) * t))
    return A2, B2
def loft_ring(name, loops, grp):          # 几圈点数相同的闭合环，依次连成一个截面是多边形的环
    bm = bmesh.new(); L = [[bm.verts.new(p) for p in lp] for lp in loops]; n = len(L[0])
    for a_, b_ in zip(L, L[1:] + L[:1]):
        for i in range(n): bm.faces.new((a_[i], a_[(i + 1) % n], b_[(i + 1) % n], b_[i]))
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces); return mesh_from_bm(name, bm, PLA2, grp)
tray = prism("喇叭托槽", rrect(0, tcy, ow, oh, TR_R + TR_W), ZC - RB, ztop, PLA2, "tray")
boolean(tray, [cutter(prism, "槽", rrect(0, tcy, iw, ih, TR_R), ZC - RB - 5, ztop + 1, PLA2)])
# 斜坡：截面三角形（墙里 0.5 → 往里 TR_LIP、往下 TR_LIP）
o_ = rrect(0, tcy, iw + 1, ih + 1, TR_R + 0.5, 12); i_ = rrect(0, tcy, iw - 2 * TR_LIP, ih - 2 * TR_LIP, TR_R - TR_LIP, 12)
lip = loft_ring("斜坡", [[(x, y, zsl + 0.5) for x, y in o_], [(x, y, zsl - TR_LIP) for x, y in i_], [(x, y, zsl - TR_LIP - 0.01) for x, y in o_]], "tmp")
# 斜脚：墙外每一点，脚尖在球面上、脚根比脚尖高 TR_FOOT（45°），先伸到球外 1mm 再用球裁
wi = rrect(0, tcy, ow - 1, oh - 1, TR_R + TR_W - 0.5, 12); wo = rrect(0, tcy, ow + 2 * TR_FOOT, oh + 2 * TR_FOOT, TR_R + TR_W + TR_FOOT, 12); wi, wo = dens(wi, wo)
foot = loft_ring("斜脚", [[(x, y, zsph(*q) + TR_FOOT) for (x, y), q in zip(wi, wo)], [(x, y, zsph(x, y) - 1.0) for x, y in wo], [(x, y, zsph(x, y) - 1.0) for x, y in wi]], "tmp")
boolean(tray, [lip, foot], "UNION")
boolean(tray, [fine_ball("裁", RB - WB)], "INTERSECT")
GROUPS.pop("tmp", None)

# ---- 屏背面泡棉圈（1mm，后壳法兰压它）----
lathe("泡棉圈", [(FL_IN, -SCREEN_T - 0.01), (POCK_R - 0.3, -SCREEN_T - 0.01), (POCK_R - 0.3, ZS + 0.01), (FL_IN, ZS + 0.01)], FOAMM, "tape", 128)

# ---- 底座（StopWatch 矮圆台 ×2.05）：在「摆正后」的坐标里建，再转回球的坐标 ----
TILT_M = Matrix.Translation(C0) @ Matrix.Rotation(math.radians(-TILT), 4, "X") @ Matrix.Translation(-C0)   # 球坐标 → 摆正（屏仰 TILT）
if FLAT > 0:
    CENTER = RB - FLAT                                               # 球心离桌面
    print(f"底面直径 {2 * math.sqrt(RB * RB - CENTER * CENTER):.1f}")
else:
    BASE_D1, BASE_D2, BASE_H = 123.0, 103.0, 24.6; SEAT_R = RB + 0.4; SEAT_RIM = 41.0
    CENTER = BASE_H + math.sqrt(SEAT_R ** 2 - SEAT_RIM ** 2)           # 球心离桌面
    bp = [(0.01, 0), (BASE_D1 / 2 - 1.5, 0), (BASE_D1 / 2, 1.5), (BASE_D2 / 2, BASE_H - 3.0), (BASE_D2 / 2 - 3.0, BASE_H), (0.01, BASE_H)]
    base = lathe("底座", bp, PLA, "base", 192)
    xform(base, Matrix.Translation((0, -CENTER, ZC)) @ Matrix.Rotation(math.radians(-90), 4, "X"))     # 轴沿 +y（世界竖直）
    boolean(base, [ball("球窝", SEAT_R)])
    xform(base, TILT_M.inverted())
print(f"球心离桌 {CENTER:.1f}，整机高 {CENTER + RB:.1f}")
# ---- USB 线：弯头往左出来，在球里绕到背面下方的出线孔，出来后贴着底座后面落到桌上 ----
e_in = C0 + dir_of(EXIT_EL, 0) * (RB - WB - 4); e_out = C0 + dir_of(EXIT_EL, 0) * (RB + 5)
eo = TILT_M @ e_out; back = [TILT_M.inverted() @ Vector(p) for p in (((0, max(eo.y - 6, -CENTER + CABLE_D / 2 + 3), eo.z - 7), (0, -CENTER + CABLE_D / 2 + 0.5, eo.z - 22), (0, -CENTER + CABLE_D / 2, eo.z - 45), (0, -CENTER + CABLE_D / 2, eo.z - 130)) if FLAT > 0 else ((0, eo.y - 14, eo.z - 6), (0, -CENTER + 6, eo.z - 16), (0, -CENTER + CABLE_D / 2, eo.z - 40), (0, -CENTER + CABLE_D / 2, eo.z - 130)))]
wire("USB 线", [(ux - 5.5, USB_Y, USB_Z), (ux - 8.0, USB_Y, USB_Z), (-45, 31, -22), (-55, 8, -50), (-46, -30, -78), tuple(e_in - Vector((0, 4, -6))), tuple(e_in), tuple(e_out)] + [tuple(p) for p in back], CABLE_D / 2, CABLE, "usb")
for grp in GROUPS.values():
    for o in grp:
        if o.type == "MESH": smooth(o)

# ================= 转到 Blender 世界 + 视图 =================
root = bpy.data.objects.new("superbot", None); sc.collection.objects.link(root)
for grp in GROUPS.values():
    for o in grp: o.parent = root
root.matrix_world = Matrix.Rotation(math.radians(90), 4, "X") @ Matrix.Scale(0.001, 4) @ TILT_M
bpy.context.view_layer.update()
if VIEW == "compare":   # 现在的圆饼（v2 方案）摆在右边，坐桌上
    src = os.path.join(HERE, "../v2-圆饼/blender/superbot_c.blend")
    with bpy.data.libraries.load(src) as (fr, to): to.meshes = [n for n in fr.meshes if n in ("前框", "后壳", "玻璃", "屏框", "眼睛-1", "眼睛1")]
    for me in to.meshes:
        o = bpy.data.objects.new("圆饼 " + me.name, me); sc.collection.objects.link(o); o.parent = root
        o.matrix_parent_inverse = Matrix.Identity(4)
        o.matrix_basis = TILT_M.inverted() @ Matrix.Translation((175, -CENTER + 65.6, ZC))
        nm0 = me.name.split(".")[0]; me.materials.clear(); me.materials.append(EYE if nm0.startswith("眼睛") else {"玻璃": GLASS, "屏框": FRAME}.get(nm0, PLA))
        GROUPS.setdefault("puck", []).append(o)
bpy.ops.wm.save_as_mainfile(filepath=os.environ.get("SB_OUT") or os.path.join(HERE, "superbot_ball.blend"))   # SB_OUT：另存（产品图用，别覆盖定稿 blend）
if VIEW == "build": sys.exit(0)

def hide(grps):
    for g in grps:
        for o in GROUPS.get(g, []): o.hide_render = True
def shift(grps, dz):
    for g in grps:
        for o in GROUPS.get(g, []): o.location.z += dz
FOCUS = None
if VIEW == "explode":
    hide(["wires", "tape", "base"]); shift(["front", "eyes", "usb"], 70); shift(["spk"], 35); shift(["ring"], 140)
    CAM = Vector((-1.0, 0.55, 0.45))
elif VIEW == "hero_front": CAM = Vector((-0.62, -1.0, 0.22))
elif VIEW == "hero_back":  CAM = Vector((0.75, 1.0, 0.28))
elif VIEW == "mic":        # 左前方、平视：看左边进声槽（ZOOM=1 放大）
    CAM = Vector((-1.0, -0.75, 0.02))
    if os.environ.get("ZOOM"): FOCUS = (tuple(MIC_OUT[1]), 45); CAM = Vector((-1.0, -0.35, -0.1))
elif VIEW == "hero_side":  CAM = Vector((-1.0, -0.06, 0.06))
elif VIEW == "compare":    CAM = Vector((0.0, -1.0, 0.12))
elif VIEW == "noshell":    hide(["shell", "ring", "tape", "base"]); CAM = Vector((-0.55, 1.0, 0.45))
elif VIEW == "tray":         # 后壳里面只看托槽（喇叭拿掉）
    hide(["front", "eyes", "usb", "wires", "ring", "tape", "base", "spk"]); CAM = Vector((-0.25, -1.0, 0.35))
elif VIEW == "inner_back":   # 后壳从正面看进去：法兰、卡扣槽、防转夹爪、按键
    hide(["front", "eyes", "usb", "wires", "ring", "tape", "base"]); CAM = Vector((-0.25, -1.0, 0.35))
elif VIEW == "pegs":         # 从球里面看按键定位销（NOBTN=1 拿掉按键板只看柱子）
    hide(["front", "eyes", "usb", "wires", "ring", "tape", "base", "spk", "tray"] + (["btn"] if os.environ.get("NOBTN") else []))
    pm = (Vector(LBW(-1, HOLE_U, 0, 0)) + Vector(LBW(1, HOLE_U, 0, 0))) / 2
    FOCUS = (tuple(pm), 75); CAM = -(root.matrix_world.to_3x3() @ dir_of(BTN_EL, 0)).normalized() + Vector((-0.25, -0.15, 0))
elif VIEW == "mic_old":      # （旧）过右边麦克风竖着剖开
    mx, my = MIC[0]
    cut = cutter(box, "切", (mx, -200, -200), (200, 200, 50), PLA)
    mid = (Vector((mx, my, COVER_Z)) + MIC_OUT[0]) / 2
    hide(["wires", "base"]); CAM = Vector((1.0, -0.15, 0.05)); FOCUS = (tuple(mid), 115)
    cut.parent = root
    for g in GROUPS.values():
        for o in g:
            if o.type == "MESH" and not o.hide_render:
                m = o.modifiers.new("切", "BOOLEAN"); m.operation = "DIFFERENCE"; m.solver = "EXACT"; m.object = cut
    cut.hide_render = True
elif VIEW == "ring":       hide(["front", "usb", "wires", "btn", "tape", "shell", "base", "eyes", "tray", "spk"]); CAM = Vector((0.45, 1.0, -0.55))
elif VIEW == "section":
    cut = cutter(box, "切", (float(os.environ.get("CUTX", 0.05)), -200, -200), (200, 200, 50), PLA); CAM = Vector((1.0, -0.12, 0.10))
    if os.environ.get("ZOOM"): FOCUS = ((0, float(os.environ.get("ZY", 64)), float(os.environ.get("FZ", -11))), float(os.environ.get("FS", 20))); CAM = Vector((1.0, 0.0, 0.0))
    cut.parent = root
    for g in GROUPS.values():
        for o in g:
            if o.type == "CURVE" and not o.hide_render:
                dg = bpy.context.evaluated_depsgraph_get(); me = bpy.data.meshes.new_from_object(o.evaluated_get(dg))
                n = bpy.data.objects.new(o.name, me); n.parent = root; sc.collection.objects.link(n); g[g.index(o)] = n; bpy.data.objects.remove(o)
    for g in GROUPS.values():
        for o in g:
            if o.type == "MESH" and not o.hide_render:
                m = o.modifiers.new("切", "BOOLEAN"); m.operation = "DIFFERENCE"; m.solver = "EXACT"; m.object = cut
    cut.hide_render = True
else: CAM = Vector((-0.55, 1.0, 0.35))

# ---- 灯、相机（better-blender：哑光白件，物体 ~13cm，K=1.4）----
world = bpy.data.worlds.new("影棚"); sc.world = world; world.use_nodes = True; wn = world.node_tree; bg = wn.nodes["Background"]
env = wn.nodes.new("ShaderNodeTexEnvironment"); env.image = bpy.data.images.load(glob.glob("/Applications/Blender.app/Contents/Resources/*/datafiles/studiolights/world/studio.exr")[0])
mp = wn.nodes.new("ShaderNodeMapping"); mp.inputs["Rotation"].default_value = (0, 0, math.radians(120))
wn.links.new(wn.nodes.new("ShaderNodeTexCoord").outputs["Generated"], mp.inputs["Vector"]); wn.links.new(mp.outputs["Vector"], env.inputs["Vector"])
wn.links.new(env.outputs["Color"], bg.inputs["Color"]); bg.inputs["Strength"].default_value = 0.10
K = 1.4
bpy.context.view_layer.update()
vis = [o for o in sc.objects if o.type in ("MESH", "CURVE") and not o.hide_render]
pts = [o.matrix_world @ Vector(c) for o in vis for c in o.bound_box]
lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts))); hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
aim = (lo + hi) / 2; size = (hi - lo).length * 0.82
if FOCUS: aim = root.matrix_world @ Vector(FOCUS[0]); size = FOCUS[1] * 0.001
# 近看任意处（12-04）：FOC="x,y,z,大小"（模型坐标 mm；FOCUP=1 时 x,y,z 是桌面坐标：x 右、y 往后、z 离桌高）、CAMV="x,y,z" 相机方向（世界）
if os.environ.get("FOC"):
    _f = [float(v) for v in os.environ["FOC"].split(",")]; _p = Vector(_f[:3])
    if os.environ.get("FOCUP"): _p = UP_M @ Vector((_p.x, _p.y, _p.z))
    aim = root.matrix_world @ _p; size = _f[3] * 0.001
    if os.environ.get("CAMV"): CAM = Vector([float(v) for v in os.environ["CAMV"].split(",")])
cd = bpy.data.cameras.new("相机"); cd.lens = 85; cd.clip_start = 0.002; cam = bpy.data.objects.new("相机", cd); sc.collection.objects.link(cam); sc.camera = cam
d = CAM.normalized(); cam.location = aim + d * size * 2.9
cam.rotation_euler = (aim - cam.location).to_track_quat("-Z", "Y").to_euler()
def area(name, rel, sz, power, color=(1, 1, 1), sy=None):
    Ld = bpy.data.lights.new(name, "AREA"); Ld.shape = "RECTANGLE"; Ld.size = sz * K; Ld.size_y = (sy or sz) * K
    Ld.energy = power * K * K; Ld.color = color; o = bpy.data.objects.new(name, Ld); sc.collection.objects.link(o)
    # 灯跟着相机方向摆：rel = (右, 上, 前) 相对相机
    right = d.cross(Vector((0, 0, 1))).normalized() * -1; up = right.cross(d).normalized() * -1
    o.location = aim + (right * rel[0] + up * rel[1] + d * rel[2]) * K
    o.rotation_euler = (aim - o.location).to_track_quat("-Z", "Y").to_euler(); return o
_kb = float(os.environ.get("SB_KEY", 1.3)) if BLACK else 1.0; _rb = float(os.environ.get("SB_RIM", 4.0)) if BLACK else 1.0
area("主光", (-0.30, 0.30, 0.35), 0.45 * (1.4 if BLACK else 1), 5.0 * _kb, (1.0, 0.97, 0.93), 0.30 * (1.4 if BLACK else 1))   # 黑件：主光更大、轮廓光加强（better-blender）
area("轮廓光", (0.35, 0.25, -0.30), 0.12, 4.0 * _rb, (0.85, 0.92, 1.0), 0.40)
if BLACK: area("左轮廓光", (-0.40, 0.15, -0.30), 0.12, 4.0 * _rb * 0.6, (0.85, 0.92, 1.0), 0.40)
area("补光", (0.40, -0.10, 0.30), 0.35, 1.0)
area("顶光", (0.0, 0.55, 0.05), 0.30, 1.2)
recv = bpy.data.collections.new("灯照的物体")
for o in sc.objects:
    if o.type in ("MESH", "CURVE") and not o.name.startswith("玻璃"): recv.objects.link(o)
for o in sc.objects:
    if o.type == "LIGHT": o.light_linking.receiver_collection = recv

sc.render.engine = "CYCLES"
try:
    pr = bpy.context.preferences.addons["cycles"].preferences; pr.compute_device_type = "METAL"; pr.get_devices()
    for dv in pr.devices: dv.use = True
    sc.cycles.device = "GPU"
except Exception as e: print("CPU：", e)
sc.cycles.samples = SAMPLES; sc.cycles.use_denoising = True; sc.cycles.use_adaptive_sampling = True; sc.cycles.max_bounces = 10
sc.render.film_transparent = True
sc.render.resolution_x = RES; sc.render.resolution_y = int(RES * 0.8)
sc.view_settings.view_transform = "AgX"; sc.view_settings.look = "AgX - Medium High Contrast"; sc.view_settings.exposure = float(os.environ.get("SB_EXPO", 0.0 if BLACK else -0.2))
sc.render.filepath = OUT; bpy.ops.render.render(write_still=True)
