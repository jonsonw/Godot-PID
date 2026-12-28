#!/usr/bin/env python3
# tools/dxf2svg.py
# Split a symbol-library DXF into one standalone SVG per block, plus a metadata
# JSON carrying connection points and attribute definitions.
# 把一个「图元库型」DXF 按块拆成一个个独立 SVG，并输出含连接点与属性定义的元数据 JSON。
#
# Why blocks matter / 为什么按块拆:
#   A P&ID symbol library DXF stores each symbol as a named BLOCK (VALVE_BALL,
#   VALVE_GATE ...) referenced by INSERTs in modelspace. One block == one symbol,
#   so blocks -- not modelspace geometry -- are the correct split unit.
#   P&ID 图元库 DXF 把每个符号存为命名块，模型空间只放 INSERT 引用。
#   一个块 = 一个图元，所以拆分单位是块而不是模型空间几何。
#
# Usage / 用法:
#   python3 tools/dxf2svg.py <input.dxf> [--out DIR] [--size 100] [--pad 0.06]
#
# Output / 输出:
#   <out>/<BLOCKNAME>.svg        standalone vector SVG (geometry only, no text)
#   <out>/<BLOCKNAME>.json       ports + attributes + bbox metadata
#   <out>/_index.json            merged index of every emitted symbol
#   <out>/_preview.html          contact sheet for eyeballing every symbol

import argparse
import json
import math
import os
import sys

try:
    import ezdxf
    from ezdxf import disassemble, path as ezpath
except ImportError:
    sys.exit("ezdxf not installed: pip install ezdxf")

# Entity types that carry visible geometry.
# 承载可见几何的实体类型。
GEOM = {"LINE", "CIRCLE", "ARC", "LWPOLYLINE", "POLYLINE", "ELLIPSE", "SPLINE",
        "SOLID", "3DFACE", "TRACE", "HATCH", "MPOLYGON"}
# Entity types that carry semantics rather than drawing.
# 承载语义而非图形的实体类型。
META = {"POINT", "ATTDEF", "ATTRIB", "TEXT", "MTEXT"}

# Blocks whose geometry is empty or degenerate are skipped.
# 几何为空或退化的块会被跳过。
SKIP_PREFIXES = ("__", "A$")


class Ctx:
    """Holds the Y-flip transform and accumulates SVG fragments.
    承载 Y 翻转变换并累积 SVG 片段。"""

    def __init__(self) -> None:
        self.parts = []
        self.pts = []        # geometry sample points, raw DXF coords
        self.ports = []      # POINT entities
        self.attrs = []      # ATTDEF entities
        self.texts = []      # plain TEXT/MTEXT

    # DXF is Y-up, SVG is Y-down; flip on the way out.
    # DXF 的 Y 轴朝上，SVG 朝下；输出时翻转。
    @staticmethod
    def fx(x: float) -> float:
        return x

    @staticmethod
    def fy(y: float) -> float:
        return -y

    def n(self, v: float) -> str:
        return f"{v:.3f}".rstrip("0").rstrip(".")

    def sample(self, x: float, y: float) -> None:
        self.pts.append((x, y))


def _arc_to_path(c, cx, cy, r, a0, a1):
    """Emit an ARC as an SVG path segment.
    把 ARC 输出为 SVG 路径段。

    Sweep flag / 扫描旗标 —— 2026-12-16 修正（W18 parity 钉抓出）：
    A DXF ARC is CCW (a0 -> a1, Y-up). After the y-flip the RENDERED image is unchanged
    (flip + y-down display cancel out), so it still sweeps counterclockwise on screen --
    SVG sweep=0. The old hardcoded sweep=1 made svg_to_gpsym's endpoint-parameterization
    recover the MIRRORED arc (verified against ezdxf path.flattening ground truth:
    recovered mid (28.93, -77.41) vs true mid (34.59, -91.09) in flipped space). Zero
    shipped impact: the DEXPI pack's source blocks contain no ARC entities.
    DXF 的 ARC 逆时针（a0 -> a1，Y 轴向上）。Y 翻转后**渲染图像不变**（翻转与 y-down
    显示相消），屏幕上仍为逆时针 —— SVG sweep=0。旧代码硬编码 sweep=1，使 svg_to_gpsym
    的端点参数化恢复出**镜像弧**（经 ezdxf path.flattening 地面真值验证：恢复弧中点
    (28.93, -77.41) vs 真弧 (34.59, -91.09)，翻转空间）。零发布影响：DEXPI 包源块不含
    ARC 实体。
    """
    p0 = (c.fx(cx + r * math.cos(math.radians(a0))), c.fy(cy + r * math.sin(math.radians(a0))))
    p1 = (c.fx(cx + r * math.cos(math.radians(a1))), c.fy(cy + r * math.sin(math.radians(a1))))
    delta = (a1 - a0) % 360.0
    large = 1 if delta > 180.0 else 0
    c.sample(cx + r * math.cos(math.radians(a0)), cy + r * math.sin(math.radians(a0)))
    c.sample(cx + r * math.cos(math.radians(a1)), cy + r * math.sin(math.radians(a1)))
    # Also sample the midpoint so the bbox counts the arc bulge.
    # 同时采样中点，使包围盒包含弧的鼓出部分。
    am = math.radians(a0 + delta / 2.0)
    c.sample(cx + r * math.cos(am), cy + r * math.sin(am))
    return (f'<path d="M {c.n(p0[0])} {c.n(p0[1])} '
            f'A {c.n(r)} {c.n(r)} 0 {large} 0 {c.n(p1[0])} {c.n(p1[1])}"/>')


def _ellipse_to_path(c, e, n: int = 20):
    """ELLIPSE as a polyline path: uniform parameter sampling, CCW in DXF y-up.

    center (10/20), major-axis ENDPOINT relative to center (11/21), ratio (40), start/end
    param (41/42, radians). End param below start wraps +2π; a full ellipse (span == 2π)
    closes with Z (first sample == last by construction). Mirrored in GD at
    GPDxfSymbolParser._gpEllipse — keep the formula and n in sync.
    ELLIPSE 折线路径：均匀参数采样，DXF y-up 逆时针。中心（10/20）、长轴**端点**（相对
    中心，11/21）、比率（40）、起止参数（41/42，弧度）。终参低于起参 +2π 续圈；整椭圆
    （跨 == 2π）以 Z 闭合（构造上末样本 == 首样本）。GD 侧镜像见
    GPDxfSymbolParser._gpEllipse —— 公式与 n 必须同步。
    """
    cx, cy = e.dxf.center.x, e.dxf.center.y
    ax, ay = e.dxf.major_axis.x, e.dxf.major_axis.y
    a = math.hypot(ax, ay)
    if a <= 1e-9:
        return None
    b = a * max(1e-9, min(1.0, e.dxf.ratio))
    th = math.atan2(ay, ax)
    t0 = e.dxf.start_param
    t1 = e.dxf.end_param
    while t1 < t0:
        t1 += 2.0 * math.pi
    span = t1 - t0
    if span <= 1e-9:
        return None
    verts = []
    for i in range(n):
        tt = t0 + span * i / (n - 1)
        x = cx + a * math.cos(tt) * math.cos(th) - b * math.sin(tt) * math.sin(th)
        y = cy + a * math.cos(tt) * math.sin(th) + b * math.sin(tt) * math.cos(th)
        c.sample(x, y)
        verts.append((c.n(c.fx(x)), c.n(c.fy(y))))
    d = "M " + verts[0][0] + " " + verts[0][1] + " " + " ".join(
        f"L {x} {y}" for x, y in verts[1:])
    if abs(span - 2.0 * math.pi) < 1e-6:
        d += " Z"
    return f'<path d="{d}"/>'


def _clamped_knots(n_ctrl: int, deg: int):
    """Uniform clamped knot vector for n_ctrl control points of degree deg: 0 at the ends
    (multiplicity deg+1), uniform integers inside. Mirrored in GD at GPDxfEntities.
    n_ctrl 个控制点 deg 次的均匀钳位节点向量：端点 0（重复度 deg+1），内部均匀整数。
    GD 侧镜像见 GPDxfEntities。"""
    return [0.0 if i <= deg else (float(i - deg) if i < n_ctrl else float(n_ctrl - deg))
            for i in range(n_ctrl + deg + 1)]


def _de_boor(deg: int, pts, weights, knots, t: float):
    """Weighted de Boor evaluation at parameter t (knot domain [knots[deg], knots[n_ctrl]]).
    Rational splines divide by the interpolated weight; a degenerate weight honestly
    collapses to the origin (both sides mirror the same guard).
    参数 t 处的加权 de Boor 求值（节点域 [knots[deg], knots[n_ctrl]]）。有理样条除以插值
    权重；退化权重诚实塌缩到原点（双侧镜像同一护栏）。"""
    n = len(pts)
    k = deg
    while k < n - 1 and t >= knots[k + 1]:
        k += 1
    d = [(pts[k - deg + j][0] * weights[j], pts[k - deg + j][1] * weights[j], weights[j])
         for j in range(deg + 1)]
    for r in range(1, deg + 1):
        for j in range(deg, r - 1, -1):
            i = k - deg + j
            den = knots[i + deg + 1 - r] - knots[i]
            alpha = 0.0 if abs(den) < 1e-12 else (t - knots[i]) / den
            a0, a1, aw = d[j - 1]
            b0, b1, bw = d[j]
            d[j] = ((1.0 - alpha) * a0 + alpha * b0,
                    (1.0 - alpha) * a1 + alpha * b1,
                    (1.0 - alpha) * aw + alpha * bw)
    x, y, w = d[deg]
    if w <= 1e-12:
        return (0.0, 0.0)
    return (x / w, y / w)


def _spline_to_path(c, e, n: int = 24):
    """SPLINE as a polyline path: weighted de Boor evaluation on a uniform parameter grid
    over the knot domain. 2026-12-28 (W20 0A): explicit branch (was the ezdxf flatten
    fallback, whose distance-based sampling the GD parser cannot reproduce — the ELLIPSE
    precedent). Mirrored 1:1 in GPDxfEntities.gpSplinePath — formula, n=24, knot derivation
    and the de Boor guard must stay in sync. Missing/malformed knots fall back to a uniform
    clamped vector; missing weights default to 1.0; degree < 1 or too few control points is
    an honest skip. Closed/periodic splines evaluate the same arrays (wrap lives in the
    knot/control data the file carries).
    SPLINE 折线路径：节点域上均匀参数网格的加权 de Boor 求值。2026-12-28（W20 0A）：显式
    分支（原走 ezdxf flatten 兜底，其按距离采样 GD 侧无法复现 —— ELLIPSE 先例）。在
    GPDxfEntities.gpSplinePath 中 1:1 镜像 —— 公式、n=24、节点推导与 de Boor 护栏必须同步。
    节点缺失/畸形回退均匀钳位向量；权重缺失缺省 1.0；次数 < 1 或控制点不足为诚实跳过。
    闭式/周期样条按文件携带的同一组数组求值（环绕已含在节点/控制点数据里）。"""
    pts = [(float(p[0]), float(p[1])) for p in e.control_points]
    deg = int(e.dxf.degree)
    if deg < 1 or len(pts) <= deg:
        return None
    knots = ([float(k) for k in e.knots]
             if len(e.knots) == len(pts) + deg + 1 else _clamped_knots(len(pts), deg))
    weights = ([float(w) for w in e.weights] if len(e.weights) == len(pts)
               else [1.0] * len(pts))
    t0 = knots[deg]
    t1 = knots[len(pts)]
    if t1 <= t0:
        return None
    verts = []
    for i in range(n):
        tt = t0 + (t1 - t0) * i / (n - 1)
        x, y = _de_boor(deg, pts, weights, knots, tt)
        c.sample(x, y)
        verts.append((c.n(c.fx(x)), c.n(c.fy(y))))
    d = "M " + verts[0][0] + " " + verts[0][1] + " " + " ".join(
        f"L {x} {y}" for x, y in verts[1:])
    return f'<path d="{d}"/>'


def _flatten_to_path(c, e, seg: int = 24):
    """Fallback: approximate any entity via ezdxf Path, then flatten to a polyline.
    兜底：用 ezdxf Path 近似任意实体，再展平为折线。"""
    try:
        p = ezpath.make_path(e)
    except Exception:
        return None
    verts = []
    for v in p.flattening(distance=0.02):
        verts.append((c.n(c.fx(v[0])), c.n(c.fy(v[1]))))
        c.sample(v[0], v[1])
    if len(verts) < 2:
        return None
    d = "M " + verts[0][0] + " " + verts[0][1] + " " + " ".join(f"L {x} {y}" for x, y in verts[1:])
    return f'<path d="{d}"/>'


def _polyline_points(e):
    """Return [(x, y, bulge), ...] for LWPOLYLINE or legacy POLYLINE.
    返回多段线的 [(x, y, bulge), ...]。"""
    out = []
    try:
        if e.dxftype() == "LWPOLYLINE":
            pts = list(e.get_points("xyb"))
            out = [(p[0], p[1], (p[2] if len(p) > 2 else 0.0)) for p in pts]
        else:
            # Legacy R12 POLYLINE: ezdxf exposes .points with (x, y[, bulge]).
            # 旧式 R12 POLYLINE：ezdxf 用 .points 暴露 (x, y[, bulge])。
            raw = list(e.points)
            for p in raw:
                x, y = float(p[0]), float(p[1])
                b = float(p[4]) if len(p) > 4 else 0.0
                out.append((x, y, b))
    except Exception:
        out = []
    return out


def _add_entity(c, e):
    """Convert one DXF entity into an SVG fragment. 把一个 DXF 实体转为 SVG 片段。"""
    t = e.dxftype()
    if t == "LINE":
        c.sample(e.dxf.start.x, e.dxf.start.y)
        c.sample(e.dxf.end.x, e.dxf.end.y)
        c.parts.append(f'<line x1="{c.n(c.fx(e.dxf.start.x))}" y1="{c.n(c.fy(e.dxf.start.y))}" '
                       f'x2="{c.n(c.fx(e.dxf.end.x))}" y2="{c.n(c.fy(e.dxf.end.y))}"/>')
    elif t == "CIRCLE":
        r = e.dxf.radius
        c.sample(e.dxf.center.x - r, e.dxf.center.y - r)
        c.sample(e.dxf.center.x + r, e.dxf.center.y + r)
        c.parts.append(f'<circle cx="{c.n(c.fx(e.dxf.center.x))}" cy="{c.n(c.fy(e.dxf.center.y))}" '
                       f'r="{c.n(r)}"/>')
    elif t == "ARC":
        c.parts.append(_arc_to_path(c, e.dxf.center.x, e.dxf.center.y, e.dxf.radius,
                                    e.dxf.start_angle, e.dxf.end_angle))
    elif t in ("LWPOLYLINE", "POLYLINE"):
        pts = _polyline_points(e)
        if not pts:
            f = _flatten_to_path(c, e)
            if f:
                c.parts.append(f)
            return
        closed = bool(e.dxf.get("flags", 0) & 1)
        # Walk the vertex list, turning bulge arcs into A segments.
        # 遍历顶点表，把 bulge 弧转成 A 段。
        d = []
        for i in range(len(pts) - (0 if closed else 1)):
            x0, y0, b = pts[i]
            x1, y1, _ = pts[(i + 1) % len(pts)]
            sx, sy = c.fx(x0), c.fy(y0)
            ex, ey = c.fx(x1), c.fy(y1)
            if i == 0:
                d.append(f"M {c.n(sx)} {c.n(sy)}")
            if abs(b) < 1e-9:
                d.append(f"L {c.n(ex)} {c.n(ey)}")
                c.sample(x1, y1)
            else:
                # Bulge -> arc. Y-flip negates the bulge sign.
                # bulge 转弧；Y 翻转使 bulge 符号取反。
                ang = 4.0 * math.atan(b)
                chord = math.hypot(x1 - x0, y1 - y0)
                r = chord / (2.0 * math.sin(abs(ang) / 2.0)) if abs(ang) > 1e-9 else 0.0
                large = 1 if abs(ang) > math.pi else 0
                sweep = 1 if (-b) > 0 else 0
                d.append(f"A {c.n(r)} {c.n(r)} 0 {large} {sweep} {c.n(ex)} {c.n(ey)}")
                c.sample(x1, y1)
                # 2026-12-16 fix (was: y-axis-only offset — correct only for x-aligned chords,
                # and with the SIGN inverted): arc apex = chord midpoint + chord-normal *
                # sagitta. DXF b>0 (CCW) bulges to the RIGHT of travel direction (center on
                # the left); b<0 (CW) bulges left.
                # 修正（原为仅沿 y 轴偏移，仅对水平弦正确且**符号相反**）：弧顶 = 弦中点 +
                # 弦法向 × 矢高。DXF b>0（逆时针）向行进方向**右侧**鼓出（圆心在左）；
                # b<0（顺时针）向左。
                nx, ny = (y1 - y0) / chord, -(x1 - x0) / chord
                sag = r * (1.0 - math.cos(abs(ang) / 2.0))
                sgn = 1.0 if b > 0 else -1.0
                c.sample((x0 + x1) / 2.0 + sgn * sag * nx,
                         (y0 + y1) / 2.0 + sgn * sag * ny)
        if closed:
            d.append("Z")
        if d:
            c.parts.append(f'<path d="{" ".join(d)}"/>')
    elif t in ("SOLID", "3DFACE", "TRACE"):
        vs = []
        for i in range(3, 11):
            if e.dxf.hasattr(f"vtx{i}"):
                v = getattr(e.dxf, f"vtx{i}")
                vs.append((c.n(c.fx(v.x)), c.n(c.fy(v.y))))
                c.sample(v.x, v.y)
        if len(vs) >= 3:
            c.parts.append('<polygon points="' + " ".join(f"{x},{y}" for x, y in vs) + '"/>')
    elif t == "ELLIPSE":
        # 2026-12-18: explicit branch (was the ezdxf flatten fallback). The fallback samples
        # by absolute distance (0.02), which the GD-side parser cannot reproduce; uniform
        # parameter sampling (n=20) is deterministic and mirrored 1:1 in
        # GPDxfSymbolParser._gpEllipse (const GP_ELLIPSE_SAMPLES).
        # 2026-12-18：显式分支（原走 ezdxf flatten 兜底）。兜底按绝对距离（0.02）采样，GD 侧
        # 解析器无法复现；均匀参数采样（n=20）确定性强，并在 GPDxfSymbolParser._gpEllipse
        #（常量 GP_ELLIPSE_SAMPLES）中 1:1 镜像。
        c.parts.append(_ellipse_to_path(c, e))
    elif t == "SPLINE":
        # 2026-12-28 (W20 0A): explicit branch (was the ezdxf flatten fallback) — weighted
        # de Boor on a uniform parameter grid (n=24), mirrored 1:1 in
        # GPDxfEntities.gpSplinePath (const GP_SPLINE_SAMPLES).
        # 2026-12-28（W20 0A）：显式分支（原走 ezdxf flatten 兜底）—— 均匀参数网格上的加权
        # de Boor（n=24），在 GPDxfEntities.gpSplinePath（常量 GP_SPLINE_SAMPLES）中 1:1 镜像。
        p = _spline_to_path(c, e)
        if p:
            c.parts.append(p)
    else:
        f = _flatten_to_path(c, e)
        if f:
            c.parts.append(f)


def _xml_escape(text: str) -> str:
    """Minimal XML content escape (the only special characters a raw text can carry).
    最小 XML 内容转义（原始文本可能携带的仅有特殊字符）。"""
    return (text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))


def _text_element(c, e, is_mtext: bool):
    """TEXT/MTEXT as an SVG <text> element: flipped insert point, DXF height as font-size,
    rotation negated by the y-flip (angle a in DXF y-up CCW renders identically on the
    y-down screen with SVG rotate(-a) — same flip-cancellation rule as the ARC sweep).
    Mirrored in GD at GPDxfEntities.gpTextInfo (rot = -DXF degrees).
    TEXT/MTEXT 输出为 SVG <text> 元素：翻转后的插入点、DXF 高度作字号、旋转角被 y 翻转
    取反（DXF y-up 逆时针角 a 在 y-down 屏幕上以 SVG rotate(-a) 渲染出相同视觉 —— 与 ARC
    sweep 同一翻转相消规则）。GD 侧镜像见 GPDxfEntities.gpTextInfo（rot = -DXF 度数）。"""
    if is_mtext:
        text = e.text
        pos = e.dxf.insert
        height = float(e.dxf.char_height)
        rot = 0.0
        if e.dxf.hasattr("rot"):
            rot = float(e.dxf.rot)
        elif e.dxf.hasattr("rotation"):
            rot = float(e.dxf.rotation)
    else:
        text = e.dxf.text
        pos = e.dxf.insert
        height = float(e.dxf.height)
        rot = float(e.dxf.rotation) if e.dxf.hasattr("rotation") else 0.0
    if not text.strip() or height <= 1e-9:
        return None
    x, y = c.fx(pos.x), c.fy(pos.y)
    rot_svg = -rot
    a = f'<text x="{c.n(x)}" y="{c.n(y)}" font-size="{c.n(height)}" fill="#000" stroke="none"'
    if abs(rot_svg) > 1e-9:
        a += f' transform="rotate({c.n(rot_svg)} {c.n(x)} {c.n(y)})"'
    return a + f">{_xml_escape(text)}</text>"


def _unit_map(minx, maxx, miny, maxy, size):
    """Mirror svg_to_gpsym._collect: uniform scale by max side, centred in the box.
    与 svg_to_gpsym._collect 一致：按最长边等比缩放，并在框内居中。"""
    bw, bh = maxx - minx, maxy - miny
    s = size / max(bw, bh) if max(bw, bh) > 0 else 1.0
    offx = (size - bw * s) / 2.0 - minx * s
    offy = (size - bh * s) / 2.0 - miny * s
    return s, offx, offy


def convert(dxf_path, out_dir, size=100.0, pad=0.06, modelspace=False):
    doc = ezdxf.readfile(dxf_path)
    os.makedirs(out_dir, exist_ok=True)
    index = []
    # Two split modes / 两种拆分模式:
    # - default: one symbol per named BLOCK (library DXFs) / 缺省：按命名块拆（图元库 DXF）。
    # - --modelspace: the whole modelspace ENTITIES section as ONE pseudo-block named after
    #   the file stem. Added for W18 py/GD parity: GPDxfSymbolParser's skeleton scope is the
    #   modelspace ENTITIES section (ADR-53-era plan task 4), so the py-side authority must be
    #   able to consume the same section of the same fixture.
    #   --modelspace：整个模型空间 ENTITIES 段作为**一个**以文件名主干命名的伪块。为 W18
    #   py/GD parity 而加：GPDxfSymbolParser 骨架范围即模型空间 ENTITIES 段（W18 方案任务 4），
    #   py 侧权威因此须能消费同一夹具的同一段。
    if modelspace:
        targets = [(os.path.splitext(os.path.basename(dxf_path))[0], list(doc.modelspace()))]
    else:
        targets = []
        for blk in doc.blocks:
            name = blk.name
            if name.startswith("*"):
                continue
            if any(name.startswith(p) for p in SKIP_PREFIXES):
                continue
            # Flatten nested INSERTs (e.g. VALVE_GATE references the empty PROTO_2016).
            # 展平嵌套 INSERT（如 VALVE_GATE 引用空的 PROTO_2016）。
            targets.append((name, list(disassemble.recursive_decompose(blk))))
    for name, ents in targets:
        c = Ctx()
        for e in ents:
            t = e.dxftype()
            if t in GEOM:
                _add_entity(c, e)
            elif t == "POINT":
                c.ports.append([round(e.dxf.location.x, 4), round(e.dxf.location.y, 4)])
            elif t == "ATTDEF":
                c.attrs.append({"tag": e.dxf.tag, "prompt": e.dxf.prompt,
                                "default": e.dxf.text,
                                "pos": [round(e.dxf.insert.x, 3), round(e.dxf.insert.y, 3)],
                                "height": round(e.dxf.height, 3)})
            elif t in ("TEXT", "MTEXT"):
                c.texts.append({"text": e.dxf.text if t == "TEXT" else e.text,
                                "pos": [round(e.dxf.insert.x, 3), round(e.dxf.insert.y, 3)]})
                # W20 0A: texts also join the SVG so the in-app chain (svg_to_gpsym) can
                # carry them into the shape spec "texts" form (no bbox contribution — same
                # as the meta arrays).
                # W20 0A：文字同时进 SVG，使应用内管道（svg_to_gpsym）能把它们带入形状规格
                # 的 texts 形态（不进包围盒 —— 与元数据数组同规则）。
                el = _text_element(c, e, t == "MTEXT")
                if el:
                    c.parts.append(el)
        if not c.pts:
            continue  # empty / metadata-only block

        xs = [p[0] for p in c.pts]
        ys = [p[1] for p in c.pts]
        minx, maxx, miny, maxy = min(xs), max(xs), min(ys), max(ys)
        bw, bh = maxx - minx, maxy - miny
        padv = max(bw, bh) * pad
        # viewBox in flipped space: y' = -y, so vertical extent is (-maxy, -miny).
        # 翻转空间的 viewBox：y' = -y，故纵向范围为 (-maxy, -miny)。
        vx, vy = minx - padv, -(maxy + padv)
        vw, vh = bw + 2 * padv, bh + 2 * padv

        svg = ['<?xml version="1.0" encoding="UTF-8"?>',
               # viewBox only -- no fixed width/height, so viewers scale to fit.
               # 仅保留 viewBox，不写死宽高，查看器可自适应缩放。
               f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{c.n(vx)} {c.n(vy)} '
               f'{c.n(vw)} {c.n(vh)}">',
               f'<!-- {name} : generated from {os.path.basename(dxf_path)} -->',
               '<g fill="none" stroke="#000" stroke-width="0.35" '
               'stroke-linecap="round" stroke-linejoin="round">']
        svg += ["  " + p for p in c.parts]
        svg.append("</g>")
        svg.append("</svg>")

        s, offx, offy = _unit_map(minx, maxx, miny, maxy, size)
        ports_unit = [[round(px * s + offx, 3), round((-py) * s + offy, 3)] for px, py in c.ports]

        meta = {"name": name, "source": os.path.basename(dxf_path),
                "bbox_dxf": [round(v, 4) for v in (minx, miny, maxx, maxy)],
                "size_dxf": [round(bw, 4), round(bh, 4)],
                "viewBox": [c.n(vx), c.n(vy), c.n(vw), c.n(vh)],
                "entity_count": len(c.parts),
                "ports_dxf": c.ports,
                "ports_unit": ports_unit,
                "attributes": c.attrs,
                "texts": c.texts}

        with open(os.path.join(out_dir, f"{name}.svg"), "w", encoding="utf-8") as f:
            f.write("\n".join(svg) + "\n")
        with open(os.path.join(out_dir, f"{name}.json"), "w", encoding="utf-8") as f:
            json.dump(meta, f, ensure_ascii=False, indent=2)
        index.append(meta)

    with open(os.path.join(out_dir, "_index.json"), "w", encoding="utf-8") as f:
        json.dump(index, f, ensure_ascii=False, indent=2)
    _preview(out_dir, index)
    return index


def _preview(out_dir, index):
    """Write a contact sheet so every symbol can be eyeballed at once.
    写一张联系表，便于一次性目视全部符号。"""
    cards = []
    for m in index:
        svg = os.path.basename(out_dir)  # unused, keeps linter quiet
        fn = m["name"] + ".svg"
        p = os.path.join(out_dir, fn)
        with open(p, "r", encoding="utf-8") as f:
            body = f.read().split("?>", 1)[-1]
        ports = m["ports_dxf"]
        cards.append(
            f'<div class="card"><div class="art">{body}</div>'
            f'<div class="nm">{m["name"]}</div>'
            f'<div class="mt">{m["size_dxf"][0]:.1f}x{m["size_dxf"][1]:.1f} · '
            f'{m["entity_count"]} prim · {len(ports)} pt</div></div>')
    html = ("<!doctype html><meta charset='utf-8'><title>symbol contact sheet</title>"
            "<style>body{font:13px/1.4 -apple-system,system-ui;margin:24px;background:#fff;color:#111}"
            ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(160px,1fr));gap:14px}"
            ".card{border:1px solid #e3e3e3;border-radius:8px;padding:10px;background:#fafafa}"
            ".art{height:110px;display:flex;align-items:center;justify-content:center;background:#fff;"
            "border:1px solid #eee;border-radius:4px}.art svg{max-width:100%;max-height:100%}"
            ".nm{font-weight:600;margin-top:8px;font-size:12px;word-break:break-all}"
            ".mt{color:#777;font-size:11px;margin-top:2px}</style>"
            f"<h2>{len(index)} symbols</h2><div class='grid'>" + "".join(cards) + "</div>")
    with open(os.path.join(out_dir, "_preview.html"), "w", encoding="utf-8") as f:
        f.write(html)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("dxf", help="input DXF (symbol library) / 输入 DXF（图元库）")
    ap.add_argument("--out", default=None, help="output directory / 输出目录")
    ap.add_argument("--size", type=float, default=100.0)
    ap.add_argument("--pad", type=float, default=0.06)
    ap.add_argument("--modelspace", action="store_true",
                    help="treat the whole modelspace as one symbol / 把整个模型空间作为一个图元")
    a = ap.parse_args()
    out = a.out or (os.path.splitext(a.dxf)[0] + "_svg")
    idx = convert(a.dxf, out, a.size, a.pad, a.modelspace)
    print(f"{len(idx)} symbols -> {out}")
    for m in idx:
        print(f"  {m['name']:28s} {m['entity_count']:3d} prim  "
              f"{len(m['ports_dxf'])} pt  {m['size_dxf']}")


if __name__ == "__main__":
    main()
