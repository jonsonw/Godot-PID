#!/usr/bin/env python3
# tools/make_symbol_pack.py
# Unified conversion pipeline: CAD/PDF graphics -> G-PID custom symbol pack JSONs.
# 统一转化管道：CAD/PDF 图形 -> G-PID 自定义图元包 JSON。
#
# WHY / 为什么:
#   The repo already had two half-pipeline tools: dxf2svg.py (DXF blocks -> per-symbol SVG +
#   metadata JSON with POINT ports / ATTDEF attributes) and svg_to_gpsym.py (SVG folder ->
#   normalized shape specs). But the second stage DROPPED the first stage's metadata (ports=[]
#   always) and used the filename as the symbol id (violating the naming law). This tool is the
#   orchestrator that reuses both and MERGES the metadata back in. See ADR-51.
#   仓库已有两段式雏形：dxf2svg.py（DXF 块 -> 单图元 SVG + 含 POINT 端口 / ATTDEF 属性的元数据）
#   与 svg_to_gpsym.py（SVG 目录 -> 归一化形状规格）。但第二段把第一段的元数据丢了（恒 ports=[]），
#   且拿文件名当 id（违反命名铁律）。本工具是编排器：复用两者并把元数据合流回来。见 ADR-51。
#
# ID LAW / id 铁律 (ADR-51 D2):
#   Emitted pack files carry id: "" — the FINAL id is allocated ONLY by the in-app
#   GPSymbolNaming.gpAllocate when the user confirms the import dialog. This tool never
#   allocates ids (sequence = category max+1, never reused, single authority).
#   产物 id 恒为空串——最终 id 只由应用内 GPSymbolNaming.gpAllocate 在导入确认时分配。
#   本工具绝不分配 id（序号=类别内 max+1 永不复用，权威唯一）。
#
# OUTPUT CONTRACT / 输出契约 (matches GPSymbolPack.gpFromDict / GPSymbolDef.gpFromDict):
#   <out>/<source_key>.pack.json   one pack per symbol, directly consumable by the app
#                                  每图元一个包 JSON，应用可直接消费
#   <out>/_pack_summary.json       machine-readable summary for the import dialog
#                                  供导入对话框消费的机读摘要
#   <out>/_preview.html            contact sheet (shapes + port dots) for eyeballing
#                                  联系表（形状 + 端口点），人工目检
#   <out>/dxf_split/               dxf2svg raw split output (kept for reference)
#                                  dxf2svg 原始拆分产物（留作对照）
#
# INPUT / 输入 (ADR-51 D4；2026-12-11 Core 版裁剪：只做 DXF，见 ADR-52):
#   .dxf   parsed here via ezdxf (nested INSERT flattening, bulge arcs, SPLINE) / 经 ezdxf 解析
#   .dwg   NOT parsed: use the free ODA File Converter to produce DXF first / 不解析：先用免费
#          的 ODA File Converter 转 DXF（DWG→DXF 成本极低，Core 版以此为准入路径）
#   dir    a folder of standalone SVGs / 一个独立 SVG 文件夹
#   PDF 与图片（位图）输入已按 ADR-52 修订裁剪——Core 版零外部工具依赖。
#
# PORTS / 端口 (ADR-51 D3):
#   DXF POINT entities -> ports (pos normalized to 0..1 of the shape box). POINT cannot express
#   direction, so v1 uses a nearest-edge heuristic with horizontal preference, marked
#   "direction pending confirmation" for the in-app dialog.
#   DXF POINT 实体 -> 端口（pos 对形状框归一化到 0..1）。POINT 表达不了方向，v1 用「最近边朝外、
#   平局优先水平」启发式，对话框中标「方向待确认」。
#
#   Blocks WITHOUT POINTs get GEOMETRIC INFERENCE: an open-path endpoint lying on the drawn
#   bbox edge is a pipe interface (P&ID pipes always reach the symbol frame). Inferred ports
#   are flagged ports_inferred=true and drawn ORANGE in the preview (blue = POINT-exact).
#   无 POINT 的块做几何推断：开放路径端点落在包围盒边缘即管道接口（P&ID 管线必达图元边框）。
#   推断端口标记 ports_inferred=true，预览中以橙色点区分（蓝点 = POINT 精确端口）。
#
# JUNK BLOCKS / 垃圾块过滤 (ADR-51 D5 附录):
#   DXF block libraries carry junk: whole-sheet title blocks ("111"), anonymous handle blocks
#   ("_56FF00000001 15C7040000"), scratch blocks ("新块", "热式"). They are skipped and listed
#   in _pack_summary.json -> skipped_junk. Rename a real symbol in CAD and re-run to keep it.
#   块库自带垃圾：整图标题栏（"111"）、匿名句柄块（"_56FF…"）、草稿块（"新块/热式"）一律跳过
#   并登记进摘要。确属真图元的请在 CAD 里重命名块后重跑。
#
# CAVEAT / 已知近似: port positions are normalized against the DXF-side sampled bbox while the
#   shape is normalized against the SVG-side re-sampled bbox; both derive from the same
#   geometry, so drift is sub-percent of the box. The import preview is the arbiter.
#   端口按 DXF 侧采样包围盒归一化，形状按 SVG 侧重采样包围盒归一化——两者同源，漂移小于框的
#   百分之一。以导入预览为准。
#
# Usage / 用法:
#   python3 tools/make_symbol_pack.py <input.dxf | svg_dir> [--out DIR] [--size 100]

import argparse
import glob
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

from svg_to_gpsym import _collect, infer_category  # noqa: E402  (reuse, do not modify)

# ---------------------------------------------------------------------------
# Nominal size mirror / 类别标称尺寸镜像（ADR-51 D6）
# ---------------------------------------------------------------------------
# ⚠ GPSymbolCategories (src/core/symbol/symbol_categories.gd) is the AUTHORITATIVE table;
#   the in-app import dialog re-derives size via gpSizeFor(category). This mirror exists only
#   so the CLI preview shows a sensible default. Same mirror discipline as PORT_OVERRIDES:
#   two copies, kept in sync, tests pin the GDScript side.
#   ⚠ GPSymbolCategories 是权威表；应用内导入对话框经 gpSizeFor(类别) 重新推导。此镜像只为让
#   CLI 预览给出合理缺省。与 PORT_OVERRIDES 同款镜像纪律：两份并存、测试钉住 GDScript 侧。
GP_NOMINAL_MIRROR = {
    "valve": [12.0, 9.0],
    "pump": [15.0, 11.0],
    "tank": [14.0, 20.0],
    "instrument": [11.0, 11.0],
    "heat": [16.0, 12.0],
}
GP_NOMINAL_FALLBACK = [12.0, 12.0]  # general & unmapped categories / general 及未映射类别

# Category-key mirror / 类别键镜像（D5 验收补，2026-12-10）
# ⚠ GPSymbolCategories.GP_NOMINAL (src/core/symbol/symbol_categories.gd) is the AUTHORITATIVE
#   category table — the in-app draft validation REJECTS any category key outside it
#   (lowercase-key + membership double enforcement, ADR-51 D2/D6). The CLI's CAT_RULES can
#   suggest fitting/pipe/electrical which are NOT in the table: those packs were silently
#   unimportable (32/185 on the real DXF). Clamp every suggestion to the mirror; unknown
#   categories degrade to "general" instead of producing a dead pack. Same mirror discipline
#   as GP_NOMINAL_MIRROR: two copies, kept in sync, probes pin the GDScript side.
#   ⚠ GPSymbolCategories.GP_NOMINAL 是权威类别表——应用内草稿校验拒绝表外键（小写键+成员
#   资格双重执法，ADR-51 D2/D6）。CLI 的 CAT_RULES 会建议 fitting/pipe/electrical 等
#   表外类别：这些包此前根本无法导入（真实 DXF 上 32/185）。所有建议类别一律钳制到
#   本镜像，未知类别降级为 "general"，绝不产出死包。与 GP_NOMINAL_MIRROR 同款镜像纪律。
GP_CATEGORY_MIRROR = ("valve", "pump", "tank", "instrument", "heat", "general", "offpage")


# ---------------------------------------------------------------------------
# Ports / 端口
# ---------------------------------------------------------------------------
def _edge_dir(nx: float, ny: float) -> list:
    """Nearest-edge outward direction, horizontal preference on ties (ADR-51 D3).
    最近边朝外方向，平局优先水平（ADR-51 D3）。"""
    best_name = "left"
    best_d = nx  # candidate order encodes the horizontal preference / 候选顺序即水平优先
    for name, d in (("right", 1.0 - nx), ("top", ny), ("bottom", 1.0 - ny)):
        if d < best_d - 1e-9:  # strict: ties keep the earlier (horizontal) candidate
            best_d = d
            best_name = name
    return {"left": [-1.0, 0.0], "right": [1.0, 0.0],
            "top": [0.0, -1.0], "bottom": [0.0, 1.0]}[best_name]


def _norm_ports(ports_unit, size: float) -> list:
    """DXF-side unit-box ports -> GPPort dicts (pos normalized 0..1).
    DXF 侧单位框端口 -> GPPort 字典（pos 归一化 0..1）。"""
    out = []
    for i, p in enumerate(ports_unit, 1):
        # Clamp to the unit box: the draft validation refuses out-of-box positions, and a
        # POINT slightly outside the sampled bbox must not kill the whole pack.
        # 钳制到单位框：草稿校验拒绝框外位置，略微出框的 POINT 不能毁掉整包。
        nx = min(max(float(p[0]) / size, 0.0), 1.0)
        ny = min(max(float(p[1]) / size, 0.0), 1.0)
        out.append({
            "name": "P%d" % i,
            "pos": [round(nx, 4), round(ny, 4)],
            "dir": _edge_dir(nx, ny),
            # "type" omitted on purpose: GPPort.gpFromDict defaults to GP_NOZZLE.
            # 刻意省略 "type"：GPPort.gpFromDict 缺省即 GP_NOZZLE。
        })
    return out


# ---------------------------------------------------------------------------
# Geometric port inference / 几何端口推断
# ---------------------------------------------------------------------------
_GP_EDGE_TOL = 0.02    # endpoint->bbox-edge tolerance (rel. max side) / 端点贴边容差
_GP_CURVED_PTS = 4     # open paths longer than this are outline arcs / 超过此点数视为轮廓弧线
_GP_CLOSED_MAX = 0.15  # closed-stub segment cap (rel. max side) / 闭合短管段长度上限
_GP_MERGE_DIST = 0.06  # exact-vs-inferred dedupe distance (rel. size) / 精确与推断去重距离


def _rect_tuple(r) -> tuple:
    """Rect form adapter: svg_to_gpsym emits {"pos": [x,y], "size": [w,h]}; legacy
    [x, y, w, h] lists are accepted too. (D5 probe: the list-indexing branch crashed on
    any SVG carrying <rect> — latent because real DXF blocks had none.)
    矩形形态适配：svg_to_gpsym 产 {"pos","size"}；兼容历史 [x,y,w,h] 列表。
    （D5 探针：含 <rect> 的 SVG 会让按列表索引的分支崩溃——真实 DXF 块恰好无 rect
    而成为潜伏缺陷。）"""
    if isinstance(r, dict):
        return (float(r["pos"][0]), float(r["pos"][1]),
                float(r["size"][0]), float(r["size"][1]))
    return (float(r[0]), float(r[1]), float(r[2]), float(r[3]))


def _infer_ports(shape: dict, size: float) -> list:
    """Infer ports for blocks whose DXF source has no (or incomplete) POINT entities.
    Unified rule set, rev.3 (ADR-51 D3 附录; driven by two user eyeball rounds):
      C1 perpendicular/T-stubs — a straight segment with one endpoint ON a bbox edge and the
         other end interior OR T-joined onto another segment (a stem butting into a dome
         chord is a connection; a free-standing crossbar is not);
      C2 spanning pairs — a segment joining OPPOSITE edges only counts when >=2 PARALLEL
         spanning segments exist (double-line pipe walls); a single spanning line emits a
         port only at the end NOT T-joined (actuator stem) and is dropped otherwise;
      C2b edge-lying pairs — segments lying ALONG an edge (flange faces) count when their
         parallels exist on the OPPOSITE edge too; a lone face line is dropped;
      C3 closed nozzle rects — a CLOSED path with a SHORT thin segment on an edge (nozzle
         drawn as a small rect): segment <=0.35x max side AND rect depth <=0.5x segment;
      C3b shell boxes — a CLOSED path whose side spans >=90% of a bbox edge (the symbol IS
         the box) -> left+right ports at the side midpoints (inline convention);
      C5 tangent circles — a circle tangent to exactly ONE vertical edge -> port at the
         tangent point (flowmeter float chambers); tangent to both -> outline, skipped;
      C4 axis suppression — once left+right ports exist with consistent orientation, same-
         oriented candidates on top/bottom are dropped (orifice plate tick); progressive.
      Curved open paths (>8 pts) and duplicated geometry (fuzzy-deduped) never contribute.
    Deliberately conservative; residual noise stays flagged for in-app confirmation.
    为源 DXF 无（或不完整）POINT 的块推断端口。统一规则集 rev.3（经两轮用户目检驱动）：
      C1 垂直短管/T 型短管——直段一端贴边、另一端在内部或 T 型搭接在其他线段上（顶到穹顶
         弦线的口柱是接口，孤立横杆不是）；
      C2 跨框线对——连接对边的直段仅在 ≥2 条平行跨框线时计数（双线管壁）；单条跨框线只在
         未被 T 型搭接的一端出端口（口柱），否则丢弃；
      C2b 贴边线对——沿边铺设的线段（法兰面）在对边也存在平行线时才计数，孤立面线丢弃；
      C3 闭合短管矩形——闭合路径贴边的短扁段（管口画成小矩形）：段长 ≤0.35×长边且矩形
         进深 ≤0.5×段长；
      C3b 壳体箱——闭合路径的边铺满 ≥90% 框边（符号本身就是箱体）→ 左右中点各一端口；
      C5 切边圆——圆只切一条竖边框时在切点出端口（浮子流量计室）；切两条则为轮廓跳过；
      C4 轴向抑制——左右端口确立后丢弃上下边的同向候选（孔板中线），渐进式过滤。
      弧线（>8 点）与重复几何（模糊去重）永不参与。残余噪声仍标记待应用内确认。"""
    paths = shape.get("paths", [])
    circles = shape.get("circles", [])
    rects = shape.get("rects", [])
    if not (paths or circles or rects):
        return []

    # Drawn bbox from all primitive geometry / 从全部基元几何求实际包围盒
    xs, ys = [], []
    for p in paths:
        for pt in p.get("pts", []):
            xs.append(pt[0]); ys.append(pt[1])
    for c in circles:
        cx, cy, r = c["c"][0], c["c"][1], c["r"]
        xs += [cx - r, cx + r]; ys += [cy - r, cy + r]
    for r4 in rects:
        rx, ry, rw, rh = _rect_tuple(r4)
        xs += [rx, rx + rw]; ys += [ry, ry + rh]
    if not xs:
        return []
    x0, x1, y0, y1 = min(xs), max(xs), min(ys), max(ys)
    max_side = max(x1 - x0, y1 - y0, size)
    tol = _GP_EDGE_TOL * max_side
    opposite = {"left": "right", "right": "left", "top": "bottom", "bottom": "top"}
    outward = {"left": [-1.0, 0.0], "right": [1.0, 0.0],
               "top": [0.0, -1.0], "bottom": [0.0, 1.0]}
    edge_len = {"left": y1 - y0, "right": y1 - y0, "top": x1 - x0, "bottom": x1 - x0}

    def hit_edge(px: float, py: float) -> str | None:
        """Nearest bbox edge within tol; corner ties prefer horizontal (inline convention).
        最近贴边；角点平局优先水平边（左/右优先，符合横管惯例）。"""
        d = {"left": px - x0, "right": x1 - px, "top": py - y0, "bottom": y1 - py}
        best = min(d, key=lambda k: d[k])
        return best if d[best] <= tol else None

    def orient(a, b) -> str:
        return "v" if abs(b[1] - a[1]) >= abs(b[0] - a[0]) else "h"

    # Fuzzy path dedupe (CAD blocks often draw lines twice, at 49.99 vs 50.0) — duplicates
    # would defeat the >=2 parallel counting rules. / 模糊去重（块常把线画两遍），否则破坏
    # 「≥2 平行」计数规则。
    seen: set = set()
    uniq = []
    for p in paths:
        key = (bool(p.get("closed")),
               tuple((round(q[0], 1), round(q[1], 1)) for q in p.get("pts", [])))
        if key not in seen:
            seen.add(key)
            uniq.append(p)
    paths = uniq

    # Straight segments usable for candidacy and T-join tests / 可用直段（候选与 T 型搭接检测）
    segs = []
    for p in paths:
        pts = p.get("pts", [])
        if p.get("closed"):
            for i in range(len(pts) - 1):
                if (pts[i][0] - pts[i + 1][0]) ** 2 + (pts[i][1] - pts[i + 1][1]) ** 2 > 1e-12:
                    segs.append((pts[i], pts[i + 1]))
        elif 2 <= len(pts) <= _GP_CURVED_PTS * 2:
            for i in range(len(pts) - 1):
                if (pts[i][0] - pts[i + 1][0]) ** 2 + (pts[i][1] - pts[i + 1][1]) ** 2 > 1e-12:
                    segs.append((pts[i], pts[i + 1]))

    def t_joined(pt) -> bool:
        """True if pt lies in the INTERIOR of some other segment (structural junction).
        pt 落在其他线段的内部（结构搭接点）时为真。"""
        for c, d in segs:
            vx, vy = d[0] - c[0], d[1] - c[1]
            den = vx * vx + vy * vy
            if den < 1e-12:
                continue
            tparam = ((pt[0] - c[0]) * vx + (pt[1] - c[1]) * vy) / den
            if not 0.02 < tparam < 0.98:
                continue  # endpoints of the other segment don't count / 端点不算搭接
            px_, py_ = c[0] + tparam * vx, c[1] + tparam * vy
            if (px_ - pt[0]) ** 2 + (py_ - pt[1]) ** 2 <= tol * tol:
                return True
        return False

    cands = []        # (edge, x, y, orient) / 端口候选
    edge_lying = []   # (edge, orient, a, b) / 贴边线段（两端同边）
    spanning = []     # (orient, ea, a, eb, b) / 跨框线段（两端对边）
    shell_edges = set()

    for p in paths:
        pts = p.get("pts", [])
        if p.get("closed"):
            # C3 / C3b: closed-path segments on edges / 闭合路径贴边段
            for i in range(len(pts) - 1):
                a, b = pts[i], pts[i + 1]
                if (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 < 1e-12:
                    continue
                ea = hit_edge(a[0], a[1])
                if ea is None or ea != hit_edge(b[0], b[1]):
                    continue
                seg_len = ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5
                if seg_len < 0.02 * max_side:
                    continue  # degenerate blob / 退化碎段
                # C3 nozzle = a SMALL closed rect attached to an edge (whole-path bbox
                # <= 0.35x max side); body shell sides of big rects never qualify.
                # C3 短管 = 贴边的小闭合矩形（整路径包围盒 ≤ 0.35×长边）；大矩形的壳体侧边不算。
                pw = max(q[0] for q in pts) - min(q[0] for q in pts)
                ph = max(q[1] for q in pts) - min(q[1] for q in pts)
                if max(pw, ph) <= 0.35 * max_side:
                    cands.append((ea, (a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0,
                                  orient(a, b)))  # C3 nozzle stub rect / 闭合短管矩形
                else:
                    depth = max(abs(q[0] - x0) for q in pts) if ea == "left" else \
                            max(abs(q[0] - x1) for q in pts) if ea == "right" else \
                            max(abs(q[1] - y0) for q in pts) if ea == "top" else \
                            max(abs(q[1] - y1) for q in pts)
                    if depth >= 0.9 * edge_len[ea]:
                        shell_edges.add(ea)  # C3b shell box side / 壳体箱侧边
            continue
        if not 2 <= len(pts) <= _GP_CURVED_PTS * 2:
            continue  # outline arc / 轮廓弧线跳过
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            if (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 < 1e-12:
                continue
            ea, eb = hit_edge(a[0], a[1]), hit_edge(b[0], b[1])
            if ea is not None and ea == eb:
                edge_lying.append((ea, orient(a, b), a, b))  # C2b candidate / 贴边线段
            elif (ea is not None and eb is not None and opposite[ea] == eb):
                spanning.append((orient(a, b), ea, a, eb, b))  # C2 candidate / 跨框线段
            else:
                # C1: stub / T-stub / C1 短管与 T 型短管
                for end, e_edge, far in ((a, ea, b), (b, eb, a)):
                    if e_edge is None:
                        continue
                    far_inside = (x0 + tol <= far[0] <= x1 - tol
                                  and y0 + tol <= far[1] <= y1 - tol)
                    if far_inside or t_joined(far):
                        cands.append((e_edge, end[0], end[1], orient(a, b)))

    # C2b: edge-lying lines need their parallel on the OPPOSITE edge (flange pair).
    # 贴边线需要对边存在平行线（法兰对）才计数，孤立面线丢弃。
    el_keys = {(e, o) for e, o, _a, _b in edge_lying}
    for e, o, a, b in edge_lying:
        if (opposite[e], o) in el_keys:
            cands.append((e, a[0], a[1], o))
            cands.append((e, b[0], b[1], o))

    # C6: a straight segment lying ALONG a bbox edge (midpoint on the edge) — pipe run
    # drawn along the frame (hose reel, flange faces) — emits ONE candidate at its midpoint.
    # Open straight segments only; closed rects are handled by C3/C3b.
    # C6: 沿框边铺设的直段（中点贴边，如软管卷盘沿边走管、法兰面）在中点出一个候选。
    # 仅开放直段；闭合矩形归 C3/C3b。
    for p in paths:
        if p.get("closed"):
            continue
        pts = p.get("pts", [])
        if not 2 <= len(pts) <= _GP_CURVED_PTS * 2:
            continue
        for i in range(len(pts) - 1):
            a, b = pts[i], pts[i + 1]
            if (a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2 < 1e-12:
                continue
            mx, my = (a[0] + b[0]) / 2.0, (a[1] + b[1]) / 2.0
            e_m = hit_edge(mx, my)
            if e_m is None:
                continue
            o = orient(a, b)
            parallel = (e_m in ("top", "bottom")) if o == "h" else (e_m in ("left", "right"))
            if parallel:
                cands.append((e_m, mx, my, o))

    # C2: spanning pairs always count; a single spanning line emits a port only at the end
    # NOT T-joined (actuator stem butting into a chord); both-free or both-joined -> drop.
    # 跨框线对总计数；单条跨框线只在未搭接的一端出端口（顶到弦线的口柱），两端同态则丢弃。
    sp_counts: dict[str, int] = {}
    for s in spanning:
        sp_counts[s[0]] = sp_counts.get(s[0], 0) + 1
    for o, ea, a, eb, b in spanning:
        if sp_counts[o] >= 2:
            cands.append((ea, a[0], a[1], o))
            cands.append((eb, b[0], b[1], o))
        else:
            ja, jb = t_joined(a), t_joined(b)
            if ja and not jb:
                cands.append((eb, b[0], b[1], o))
            elif jb and not ja:
                cands.append((ea, a[0], a[1], o))

    # C3b shell boxes: left+right ports at the side midpoints (inline convention).
    # 壳体箱：左右侧边中点各出一端口（横管惯例）。
    if "left" in shell_edges and "right" in shell_edges:
        cands.append(("left", x0, (y0 + y1) / 2.0, "v"))
        cands.append(("right", x1, (y0 + y1) / 2.0, "v"))

    # C5 tangent circles: exactly one vertical / horizontal edge -> port at tangent point.
    # 切边圆：只切一条竖边（或横边）框时在切点出端口，切两条为轮廓跳过。
    for c in circles:
        cx, cy, r = c["c"][0], c["c"][1], c["r"]
        if abs(cx - r - x0) <= tol and abs(x1 - (cx + r)) > tol:
            cands.append(("left", x0, cy, "v"))
        elif abs(x1 - (cx + r)) <= tol and abs(cx - r - x0) > tol:
            cands.append(("right", x1, cy, "v"))
        if abs(cy - r - y0) <= tol and abs(y1 - (cy + r)) > tol:
            cands.append(("top", cx, y0, "h"))
        elif abs(y1 - (cy + r)) <= tol and abs(cy - r - y0) > tol:
            cands.append(("bottom", cx, y1, "h"))

    # Cluster per edge; ONE port per edge at the mean / 每边聚类取均值 = 一个端口
    by_edge: dict[str, list] = {}
    for edge_, px, py, orient_ in cands:
        by_edge.setdefault(edge_, []).append((px, py, orient_))

    ports = []
    for edge_ in ("left", "right", "top", "bottom"):
        plist = by_edge.get(edge_)
        if not plist:
            continue
        ports.append({
            "name": "P%d",  # renamed below / 统一命名见下
            "edge": edge_,
            # Clamp: inferred candidates sit on the DRAWN bbox which may not fill the
            # 0..size box exactly — an edge slightly outside must not fail validation.
            # 钳制：推断候选落在「画出的包围盒」上，未必正好铺满 0..size 框——
            # 略微出框的边缘不能让校验失败。
            "pos": [round(min(max(sum(q[0] for q in plist) / len(plist) / size, 0.0), 1.0), 4),
                    round(min(max(sum(q[1] for q in plist) / len(plist) / size, 0.0), 1.0), 4)],
            "orient": "v" if sum(1 for q in plist if q[2] == "v") * 2 >= len(plist) else "h",
            "dir": outward[edge_],
        })

    # C4 axis suppression — orientation derived from each pair's own establishing segments,
    # evaluated progressively from the current port list (a stale precomputed edge set once
    # wiped BOTH pairs when both were populated). / C4 轴向抑制——轴向由各对边自己的候选段
    # 方向推导，基于当前端口列表渐进过滤（旧实现用陈旧集合会把两对边互相删空）。
    for pair in (("left", "right"), ("top", "bottom")):
        pair_ports = [p for p in ports if p["edge"] in pair]
        if (len(pair_ports) == 2
                and pair_ports[0]["orient"] == pair_ports[1]["orient"]):
            est = pair_ports[0]["orient"]
            perp = ("top", "bottom") if pair == ("left", "right") else ("left", "right")
            ports = [p for p in ports
                     if p["edge"] not in perp or p["orient"] != est]

    for i, p in enumerate(ports, 1):
        p["name"] = "P%d" % i
        del p["edge"], p["orient"]
    return ports

# ---------------------------------------------------------------------------
# Junk block filter / 垃圾块过滤
# ---------------------------------------------------------------------------
def _junk_reason(name: str) -> str | None:
    """Classify a DXF block name as junk (skipped) or None (kept). See ADR-51 D5 附录.
    判定 DXF 块名是否垃圾（跳过）；None = 保留。见 ADR-51 D5 附录。"""
    n = name.strip()
    if not n or n.startswith("*"):
        return "anonymous/empty"                       # AutoCAD 匿名块 *U1 等
    if re.fullmatch(r"_[0-9A-Fa-f]{6,}(\s[0-9A-Fa-f]{6,})+", n):
        return "handle/anonymous block"                # _56FF00000001 15C7040000
    if re.fullmatch(r"[\d\s.\-]+", n):
        return "numeric-only name"                     # 111
    if not re.search(r"[A-Za-z0-9]", n):
        return "no-ASCII scratch name"                 # 新块 / 热式（本库规范块名均为 ASCII）
    return None


# ---------------------------------------------------------------------------
# Attributes -> typed schema / ATTDEF 属性 -> 类型化 schema
# ---------------------------------------------------------------------------
def _schema_from_attrs(attrs) -> dict | None:
    """ATTDEF list -> GPPropertySchema dict. Kind omitted -> GP_STRING default.
    ATTDEF 列表 -> GPPropertySchema 字典。kind 省略 -> 缺省 GP_STRING。"""
    fields = []
    seen: set = set()
    for a in attrs:
        tag = str(a.get("tag", "")).strip()
        if not tag:
            continue
        key = re.sub(r"[^a-z0-9]+", "_", tag.lower()).strip("_") or "attr"
        # Dedupe: blocks can carry two ATTDEFs normalizing to the same key (real DXF:
        # BATTERY_LIMIT had duplicate "vendor") — the draft schema refuses duplicates.
        # 去重：块可能带两个归一后同键的 ATTDEF（真实 DXF：BATTERY_LIMIT 的重复
        # "vendor"）——草稿 schema 拒绝重复键。
        if key in seen:
            continue
        seen.add(key)
        fields.append({
            "key": key,
            "label": str(a.get("prompt") or tag),
            "default": str(a.get("default", "")),
        })
    return {"version": 1, "fields": fields} if fields else None


# ---------------------------------------------------------------------------
# Input front-ends / 输入前端
# ---------------------------------------------------------------------------
def _dwg_guidance(dwg_path: str) -> None:
    """DWG is never parsed here; guide to the free ODA converter (ADR-51 不做清单).
    DWG 一律不解析；指引到免费的 ODA 转换器（ADR-51 不做清单）。"""
    sys.exit(
        "[error] DWG is not parsed by this tool / 本工具不解析 DWG。\n"
        "  Use the free ODA File Converter to produce a DXF first, then re-run:\n"
        "  请先用免费的 ODA File Converter 转出 DXF，再重新运行：\n"
        "    https://www.opendesign.com/guestfiles/oda_file_converter\n"
        "  input was / 输入是: %s" % dwg_path)


# ---------------------------------------------------------------------------
# Symbol assembly / 图元组装
# ---------------------------------------------------------------------------
def _symbol_from_svg(svg_path: str, size: float, default_cat: str,
                     meta: dict | None, source_file: str) -> dict | None:
    """One SVG (+ optional dxf2svg metadata) -> one G-PID symbol dict (id empty, ADR-51 D2).
    一个 SVG（+ 可选 dxf2svg 元数据）-> 一个 G-PID 图元字典（id 为空串，ADR-51 D2）。"""
    try:
        root = ET.parse(svg_path).getroot()
    except Exception as e:  # noqa: BLE001
        print("[skip] %s: parse error %s" % (os.path.basename(svg_path), e), file=sys.stderr)
        return None
    shape = _collect(root, size, default_cat)
    if shape is None:
        print("[skip] %s: no drawable primitives / 无可绘制基元" % os.path.basename(svg_path),
              file=sys.stderr)
        return None

    base = os.path.splitext(os.path.basename(svg_path))[0]
    cat = infer_category(base, default_cat)
    # Authoritative table wins: a suggestion outside GP_CATEGORY_MIRROR would be rejected
    # by the in-app draft validation, degrading honestly to "general".
    # 权威表优先：表外建议类别会被应用内草稿校验拒绝，如实降级为 "general"。
    if cat not in GP_CATEGORY_MIRROR:
        cat = "general"
    ports = []
    inferred = False
    schema = None
    attrs = []
    bbox_dxf = None
    if meta is not None:
        ports = _norm_ports(meta.get("ports_unit", []), size)
        attrs = meta.get("attributes", [])
        bbox_dxf = meta.get("bbox_dxf")
    # Exact + inferred merge (ADR-51 D3 附录 rev.3): source blocks often mark INCOMPLETE
    # POINTs (e.g. a flowmeter with a single POINT on one side only). When the source has
    # <=1 exact port, run geometric inference and ADD ports that do not coincide with an
    # exact one; each added port carries "inferred": true (orange in preview). Blocks with
    # >=2 exact ports trust the source untouched.
    # 源块常只标了不完整的 POINT（如流量计只在一侧标了 1 个）。源端口 ≤1 时运行几何推断，
    # 追加与精确端口不重合的推断端口（逐端口标 inferred=true，预览橙色）；源端口 ≥2 时
    # 完全信任源数据不推断。
    if len(ports) <= 1:
        for q in _infer_ports(shape, size):
            if all((q["pos"][0] - p["pos"][0]) ** 2 + (q["pos"][1] - p["pos"][1]) ** 2
                   > _GP_MERGE_DIST ** 2 for p in ports):
                q["inferred"] = True
                ports.append(q)
                inferred = True
    # Renumber AFTER the exact+inferred merge: inferred ports carry their own P1.. names
    # which collide with exact ones (real DXF: FLANGE pack emitted duplicate P1 and the
    # in-app draft validation refused the pack). / 合并后再统一编号：推断端口自带 P1.. 名，
    # 与精确端口相撞（真实 DXF：FLANGE 包产重复 P1，应用内校验拒绝整包）。
    for i, p in enumerate(ports, 1):
        p["name"] = "P%d" % i
    schema = _schema_from_attrs(attrs)

    sym = {
        "id": "",  # ⚠ ADR-51 D2: allocated ONLY by in-app gpAllocate / 只由应用内 gpAllocate 分配
        "display_name": base.replace("_", " ").replace("-", " ").strip(),
        "category": cat,
        "default_size": list(GP_NOMINAL_MIRROR.get(cat, GP_NOMINAL_FALLBACK)),
        "ports": ports,
        "shape": shape,
        # Import-time provenance for the in-app dialog; GPSymbolDef.gpFromDict ignores
        # unknown keys, so this survives the round trip into the app untouched.
        # 供应用内对话框使用的导入溯源信息；GPSymbolDef.gpFromDict 忽略未知键，
        # 因此这些键进入应用后不会造成污染。
        "gpid_import": {
            "source_key": base,
            "source_file": source_file,
            "port_dir_pending": bool(ports),
            "ports_inferred": inferred,  # orange dots in preview / 预览橙色点
            "bbox_dxf": bbox_dxf,
            "attributes_raw": attrs,
        },
    }
    if schema is not None:
        sym["schema"] = schema
    return sym


def _pack_dict(sym: dict, source_file: str) -> dict:
    """Wrap one symbol dict into the GPSymbolPack file contract (one pack per symbol).
    把一个图元字典包成 GPSymbolPack 文件契约（一图元一包）。"""
    return {
        "pack_id": "",   # allocated on in-app confirm / 应用内确认时分配
        "name": sym["display_name"],
        "standard_ref": "",
        "version": "1.0",
        "author": "tools/make_symbol_pack.py",
        "category_sizes": {},
        "symbols": [sym],
    }


# ---------------------------------------------------------------------------
# Preview / 联系表
# ---------------------------------------------------------------------------
def _thumb_svg(shape: dict, size: float, stroke_w: float) -> str:
    """Draw the thumbnail from the NORMALIZED shape spec itself (0..size) — the same
    primitives and coordinate space as the in-app renderer and the port dots. The old
    approach (embedding raw dxf_split SVG inner content into a 0..size viewBox) broke:
    dxf_split SVGs live in DXF coordinates (e.g. -4.48..4.48), so shapes rendered at a
    few percent of the box and got clipped — dots visible, shapes invisible.
    缩略图直接从归一化形状规格（0..size）绘制——与应用渲染器和端口点同一坐标系、同一基元。
    旧做法（嵌入 dxf_split SVG 内部内容到 0..size 视口）有缺陷：拆分 SVG 是 DXF 坐标系
    （如 -4.48..4.48），图形只占框的百分之几且被裁剪——点看得见、图形看不见。"""
    parts = []
    for p in shape.get("paths", []):
        pts = p.get("pts", [])
        if len(pts) < 2:
            continue
        pstr = " ".join("%.2f,%.2f" % (x, y) for x, y in pts)
        tag = "polygon" if p.get("closed") else "polyline"
        parts.append('<%s points="%s" fill="none" stroke="#374151" '
                     'stroke-width="%g" stroke-linecap="round" stroke-linejoin="round"/>'
                     % (tag, pstr, stroke_w))
    for c in shape.get("circles", []):
        parts.append('<circle cx="%.2f" cy="%.2f" r="%.2f" fill="none" stroke="#374151" '
                     'stroke-width="%g"/>' % (c["c"][0], c["c"][1], c["r"], stroke_w))
    for r in shape.get("rects", []):
        rx, ry, rw, rh = _rect_tuple(r)
        parts.append('<rect x="%.2f" y="%.2f" width="%.2f" height="%.2f" fill="none" '
                     'stroke="#374151" stroke-width="%g"/>' % (rx, ry, rw, rh, stroke_w))
    return "".join(parts)


def _write_preview(out_dir: str, entries: list, size: float) -> None:
    """Contact sheet: normalized-shape thumbnail + port dots (blue = POINT-exact, orange =
    inferred). Thumbnail and dots share the same 0..size coordinate space.
    联系表：归一化形状缩略图 + 端口点（蓝点 = POINT 精确端口，橙点 = 几何推断）。
    缩略图与端口点共用同一 0..size 坐标系。"""
    cards = []
    sw = max(size / 66.0, 0.5)  # stroke scales with the box / 线宽随框尺寸缩放
    for e in entries:
        dots = "".join(
            '<span class="dot%s" style="left:%.2f%%;top:%.2f%%"></span>'
            % ("-inf" if p.get("inferred") else "", p["pos"][0] * 100.0, p["pos"][1] * 100.0)
            for p in e["sym"]["ports"])
        n = len(e["sym"]["ports"])
        n_inf = sum(1 for p in e["sym"]["ports"] if p.get("inferred"))
        n_exact = n - n_inf
        if n == 0:
            port_note = "0 pt（无管线接口痕迹）"
        elif n_inf == 0:
            port_note = "%d pt ⚠dir待确认" % n
        elif n_exact == 0:
            port_note = "%d pt（几何推断⚠方向待确认）" % n
        else:
            port_note = "%d pt（%d 精确 + %d 推断⚠）" % (n, n_exact, n_inf)
        cards.append(
            '<div class="card"><div class="art">'
            '<svg viewBox="0 0 %g %g">%s</svg>%s</div>'
            '<div class="nm">%s</div>'
            '<div class="mt">%s · %d prim · %s</div></div>'
            % (size, size, _thumb_svg(e["sym"]["shape"], size, sw), dots,
               e["sym"]["gpid_import"]["source_key"],
               e["sym"]["category"], len(e["sym"]["shape"]["paths"])
               + len(e["sym"]["shape"]["circles"]) + len(e["sym"]["shape"]["rects"]),
               port_note))
    html = (
        "<!doctype html><meta charset='utf-8'><title>make_symbol_pack contact sheet</title>"
        "<style>body{font:13px/1.4 -apple-system,system-ui;margin:24px;background:#fff;color:#111}"
        ".grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(170px,1fr));gap:14px}"
        ".card{border:1px solid #e3e3e3;border-radius:8px;padding:10px;background:#fafafa}"
        ".art{position:relative;height:120px;display:flex;align-items:center;justify-content:center;"
        "background:#fff;border:1px solid #eee;border-radius:4px}"
        ".art svg{max-width:100%;max-height:100%}"
        ".dot{position:absolute;width:8px;height:8px;margin:-4px;border-radius:50%;"
        "background:#2563eb;border:1.5px solid #fff;box-sizing:border-box}"
        ".dot-inf{background:#f59e0b}"
        ".legend{margin:10px 0 0}"
        ".legend .dot,.legend .dot-inf{display:inline-block;position:static;margin:0 4px 0 12px}"
        ".nm{font-weight:600;margin-top:8px;font-size:12px;word-break:break-all}"
        ".mt{color:#777;font-size:11px;margin-top:2px}</style>"
        f"<h2>{len(entries)} symbols · 端口双色标注</h2>"
        "<div class='legend'>"
        "<span class='dot'></span>蓝点 = DXF POINT 精确端口"
        "<span class='dot dot-inf'></span>橙点 = 几何推断（方向待确认）"
        "</div>"
        f"<div class='grid'>{''.join(cards)}</div>")
    with open(os.path.join(out_dir, "_preview.html"), "w", encoding="utf-8") as f:
        f.write(html)


# ---------------------------------------------------------------------------
# Main / 主流程
# ---------------------------------------------------------------------------
def build(input_path: str, out_dir: str, size: float, pad: float) -> list:
    """Build the pack set into out_dir; returns the summary entries.
    把包集合构建到 out_dir；返回摘要条目。"""
    os.makedirs(out_dir, exist_ok=True)
    source_file = os.path.basename(input_path)
    metas = {}
    workdir = out_dir
    skipped_junk = []  # DXF-only: junk block registry / 仅 DXF 输入：垃圾块登记

    if os.path.isdir(input_path):
        svgs = sorted(f for f in glob.glob(os.path.join(input_path, "*.svg")))
        if not svgs:
            sys.exit("[error] no SVG files in / 目录内无 SVG: %s" % input_path)
    elif input_path.lower().endswith(".dwg"):
        _dwg_guidance(input_path)
    elif input_path.lower().endswith(".dxf"):
        import dxf2svg  # reuse as-is / 原样复用
        split_dir = os.path.join(workdir, "dxf_split")
        index = dxf2svg.convert(input_path, split_dir, size=size, pad=pad)
        metas = {m["name"]: m for m in index}
        svgs = sorted(glob.glob(os.path.join(split_dir, "*.svg")))
        if not svgs:
            sys.exit("[error] DXF has no drawable blocks / DXF 无可绘制块: %s" % input_path)
        # Junk-block filter (ADR-51 D5 附录): skip + record, never silently drop.
        # 垃圾块过滤：跳过并登记，绝不无声丢弃。
        junk = [(b, _junk_reason(b)) for b in metas if _junk_reason(b) is not None]
        if junk:
            svgs = [p for p in svgs
                    if _junk_reason(os.path.splitext(os.path.basename(p))[0]) is None]
        skipped_junk = [{"name": b, "reason": r} for b, r in junk]
        for b, r in junk:
            print("[skip-junk] %s: %s" % (b, r), file=sys.stderr)
    else:
        sys.exit("[error] unsupported input / 不支持的输入: %s（支持 .dxf/SVG目录；"
                 "DWG 请先经 ODA 转 DXF，PDF/图片输入已按 ADR-52 裁剪）" % input_path)

    entries = []
    total_ports = 0
    total_inferred = 0
    used_files = set()  # sanitized names can collide (e.g. two CJK-only block names)
                        # 清洗后的文件名可能碰撞（如两个纯中文块名都归成 "_"）
    for svg_path in svgs:
        base = os.path.splitext(os.path.basename(svg_path))[0]
        meta = metas.get(base)
        sym = _symbol_from_svg(svg_path, size, "general", meta, source_file)
        if sym is None:
            continue
        stem = re.sub(r"[^A-Za-z0-9_\-]", "_", base)
        fname = "%s.pack.json" % stem
        n = 2
        while fname in used_files:
            fname = "%s_%d.pack.json" % (stem, n)
            n += 1
        used_files.add(fname)
        with open(os.path.join(out_dir, fname), "w", encoding="utf-8") as f:
            json.dump(_pack_dict(sym, source_file), f, ensure_ascii=False, indent=2)
        total_ports += len(sym["ports"])
        if sym["gpid_import"]["ports_inferred"]:
            total_inferred += len(sym["ports"])
        entries.append({"file": fname, "sym": sym})

    summary = [{
        "file": e["file"],
        "source_key": e["sym"]["gpid_import"]["source_key"],
        "display_name": e["sym"]["display_name"],
        "suggested_category": e["sym"]["category"],
        "default_size": e["sym"]["default_size"],
        "ports": len(e["sym"]["ports"]),
        "ports_inferred": e["sym"]["gpid_import"]["ports_inferred"],
        "attrs": len(e["sym"]["gpid_import"]["attributes_raw"]),
        "prims": (len(e["sym"]["shape"]["paths"]) + len(e["sym"]["shape"]["circles"])
                  + len(e["sym"]["shape"]["rects"])),
    } for e in entries]
    with open(os.path.join(out_dir, "_pack_summary.json"), "w", encoding="utf-8") as f:
        json.dump({"source": source_file, "size_box": size, "symbols": summary,
                   "skipped_junk": skipped_junk},
                  f, ensure_ascii=False, indent=2)
    _write_preview(out_dir, entries, size)

    n_exact = total_ports - total_inferred
    print("\nWrote %d symbol packs to %s (ports: %d exact + %d inferred = %d)"
          % (len(entries), out_dir, n_exact, total_inferred, total_ports))
    if skipped_junk:
        print("Skipped junk blocks: %s" % ", ".join(j["name"] for j in skipped_junk))
    for s in summary:
        print("  %-30s cat=%-12s %3d prim  %d pt  %d attr"
              % (s["source_key"], s["suggested_category"], s["prims"], s["ports"], s["attrs"]))
    return summary


def main() -> None:
    ap = argparse.ArgumentParser(
        description="Unified CAD/PDF -> G-PID custom symbol pack converter (ADR-51). "
                    "统一 CAD/PDF -> G-PID 自定义图元包转换器。")
    ap.add_argument("input", help="input .dxf / .pdf / folder of .svg / 输入 .dxf/.pdf/SVG目录")
    ap.add_argument("--out", default=None, help="output directory / 输出目录")
    ap.add_argument("--size", type=float, default=100.0, help="normalized box size / 归一化框尺寸")
    ap.add_argument("--pad", type=float, default=0.06, help="DXF viewBox padding / DXF 视图留白比")
    a = ap.parse_args()
    out = a.out or os.path.splitext(os.path.basename(a.input))[0] + "_pack"
    build(a.input, out, a.size, a.pad)


if __name__ == "__main__":
    main()
