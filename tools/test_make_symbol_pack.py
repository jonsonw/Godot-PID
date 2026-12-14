#!/usr/bin/env python3
# tools/test_make_symbol_pack.py
# Self-contained tests for make_symbol_pack.py (DXF/SVG pipeline + DWG guidance).
# make_symbol_pack.py 的自包含测试（DXF/SVG 管道 + DWG 指引）。
#
# SCOPE NOTE / 范围说明 (2026-12-11, ADR-52 修订):
#   The PDF front-end (external pdftocairo/mutool stub harness, T1-T9) was REMOVED per the
#   ADR-52 revision: Core edition converts DXF only. The stub harness died with it. What
#   remains pins the pipeline-level invariants found by the real-DXF probe (ADR-51 D5):
#   category clamping, schema dedupe, port renumbering, box clamping, plus DWG guidance.
#   PDF 前端（外部 pdftocairo/mutool 桩架，原 T1-T9）已按 ADR-52 修订移除：Core 版只转 DXF。
#   桩架随之退役。保留的是真实 DXF 探针发现的管线级不变量钉（ADR-51 D5）：类别钳制、
#   schema 去重、端口重编号、越框钳制，外加 DWG 指引。
#
# Usage / 用法:  python3 tools/test_make_symbol_pack.py   (exit 0 = all pass / 全过)
# No pytest dependency: plain asserts + a pass/fail tally, mirroring the repo's other
# standalone Python tools. / 无 pytest 依赖：朴素断言 + 通过计数，与其余独立 Python 工具同款。

import os
import sys
import tempfile

TOOLS_DIR = os.path.dirname(os.path.abspath(__file__))
if TOOLS_DIR not in sys.path:
    sys.path.insert(0, TOOLS_DIR)

import make_symbol_pack  # noqa: E402


class _Sandbox:
    """One test sandbox: just a temp dir for SVG fixtures. 单个测试沙箱：临时目录放 SVG 夹具。"""

    def __init__(self) -> None:
        self.root = tempfile.mkdtemp(prefix="gp_d5_")

    def svg(self, name: str, body: str) -> str:
        path = os.path.join(self.root, name)
        with open(path, "w", encoding="utf-8") as f:
            f.write(body)
        return path


_PASS = 0
_FAIL = 0


def _check(name: str, cond: bool, detail: str = "") -> None:
    global _PASS, _FAIL
    if cond:
        _PASS += 1
        print("  PASS %s" % name)
    else:
        _FAIL += 1
        print("  FAIL %s%s" % (name, (" — " + detail) if detail else ""))


def _expect_exit(fn, *args):
    """Call fn expecting sys.exit; return the exception (message in str(e)). 调 fn 期待退出。"""
    try:
        fn(*args)
    except SystemExit as e:
        return e
    return None


def _msg(e) -> str:
    return "" if e is None else (e.code if isinstance(e.code, str) else str(e.code))


# ---------------------------------------------------------------------------
# Tests / 测试
# ---------------------------------------------------------------------------
def t01_dwg_guidance() -> None:
    """DWG input -> exit pointing at the free ODA File Converter. DWG → 指引 ODA 转换器。"""
    e = _expect_exit(make_symbol_pack._dwg_guidance, "x.dwg")
    m = _msg(e)
    _check("T1 exits", e is not None)
    _check("T1 ODA link", "opendesign.com" in m, m[:160])
    _check("T1 bilingual", "ODA File Converter" in m, m[:160])


def t02_unsupported_input_rejected() -> None:
    """Unknown suffix (incl. the removed .pdf) -> honest exit, no crash. 未知后缀 → 如实退出。"""
    e = _expect_exit(make_symbol_pack.build, "nosuch.pdf", tempfile.mkdtemp(), 100.0, 0.05)
    m = _msg(e)
    _check("T2 exits", e is not None)
    _check("T2 names dxf", ".dxf" in m, m[:160])
    _check("T2 cites ADR-52", "ADR-52" in m, m[:160])


def t03_category_clamped_to_table() -> None:
    """CAT_RULES suggestions outside the authoritative table degrade to general
    (D5 probe: fitting/pipe/electrical packs were unimportable). 表外建议类别降级 general。
    """
    c = _Sandbox()
    svg = c.svg("flange_blind.svg",
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
                '<rect x="10" y="10" width="80" height="80" fill="none"/></svg>')
    raw = make_symbol_pack.infer_category("flange_blind", "general")
    _check("T3 raw suggests fitting", raw == "fitting", raw)
    sym = make_symbol_pack._symbol_from_svg(svg, 100.0, "general", None, "x.dxf")
    _check("T3 clamped", sym is not None and sym["category"] == "general",
           sym["category"] if sym else "none")
    _check("T3 all mirror keys valid",
           all(k in make_symbol_pack.GP_CATEGORY_MIRROR
               for k in make_symbol_pack.GP_CATEGORY_MIRROR))


def t04_schema_attr_dedupe() -> None:
    """Two ATTDEFs normalizing to the same key -> one field (real DXF: vendor x2).
    两个归一后同键的 ATTDEF -> 一个字段（真实 DXF：vendor ×2）。"""
    schema = make_symbol_pack._schema_from_attrs([
        {"tag": "VENDOR", "prompt": "Vendor", "default": "A"},
        {"tag": "vendor", "prompt": "Vendor2", "default": "B"},
        {"tag": "SIZE", "prompt": "Size", "default": ""},
    ])
    _check("T4 schema built", schema is not None)
    keys = [f["key"] for f in schema["fields"]]
    _check("T4 deduped", keys == ["vendor", "size"], str(keys))


def t05_merged_ports_renumbered() -> None:
    """Exact + inferred merge renumbers P1..Pn with no duplicates (real DXF: FLANGE P1 dup).
    精确+推断合并后统一编号无重复（真实 DXF：FLANGE 的 P1 重复）。"""
    c = _Sandbox()
    svg = c.svg("stub.svg",
                '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">'
                '<path d="M0 50 L30 50" fill="none" stroke="black"/></svg>')
    meta = {"ports_unit": [[10.0, 10.0]]}  # one exact port / 一个精确端口
    sym = make_symbol_pack._symbol_from_svg(svg, 100.0, "general", meta, "x.dxf")
    _check("T5 sym built", sym is not None)
    names = [p["name"] for p in sym["ports"]]
    _check("T5 no dup names", len(names) == len(set(names)), str(names))
    _check("T5 sequential", names == ["P%d" % (i + 1) for i in range(len(names))],
           str(names))


def t06_port_pos_clamped() -> None:
    """Out-of-box port positions clamp into 0..1 (draft validation refuses otherwise).
    框外端口位置钳制到 0..1（否则草稿校验拒绝）。"""
    out = make_symbol_pack._norm_ports([[-5.0, 150.0]], 100.0)
    _check("T6 norm clamps", out[0]["pos"] == [0.0, 1.0], str(out[0]["pos"]))
    shape = {"paths": [{"pts": [[-3.0, 40.0], [30.0, 40.0]], "closed": False}],
             "circles": [], "rects": []}
    inferred = make_symbol_pack._infer_ports(shape, 100.0)
    ok = all(0.0 <= q["pos"][0] <= 1.0 and 0.0 <= q["pos"][1] <= 1.0 for q in inferred)
    _check("T6 infer clamps", inferred != [] and ok,
           str([q["pos"] for q in inferred]))


def main() -> None:
    tests = [t01_dwg_guidance, t02_unsupported_input_rejected,
             t03_category_clamped_to_table, t04_schema_attr_dedupe,
             t05_merged_ports_renumbered, t06_port_pos_clamped]
    for t in tests:
        print(t.__name__)
        t()
    print("\n%d passed, %d failed" % (_PASS, _FAIL))
    sys.exit(1 if _FAIL else 0)


if __name__ == "__main__":
    main()
