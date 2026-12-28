#!/usr/bin/env python3
# Copyright © 2026 Jonson Wang
# Generate the SPLINE/TEXT/MTEXT parity fixture (tests/fixtures/dxf_parity_spline.dxf).
# W20 0A batch: one LINE anchor + two modelspace SPLINEs (one uniform cubic, one RATIONAL
# with weights [1, 2, 1, 1]) + one rotated TEXT + one MTEXT. Programmatic (ezdxf) because a
# hand-written R2000 DXF lacks the subclass markers ezdxf requires.
# Rational weights: ezdxf 1.4.5 writes the group-41 WEIGHT codes ONLY when the rational flag (bit 4,
# kept with the planar bit 8 -> 70=12) is set in memory BEFORE saveas (verified 2026-12-28:
# without the flag the weights silently drop on save; with it the file carries 42 codes and
# ezdxf reads them back). The GD parser reads the same raw 42 codes with a 1.0 default.
# 生成 SPLINE/TEXT/MTEXT parity 夹具（tests/fixtures/dxf_parity_spline.dxf）。W20 0A 批次：
# 一条 LINE 锚边 + 两条模型空间 SPLINE（一条均匀三次、一条带权重 [1, 2, 1, 1] 的有理样条）
# + 一个带旋转的 TEXT + 一个 MTEXT。程序化生成（ezdxf），因手写 R2000 DXF 缺 ezdxf 必需的
# 子类标记。有理权重：ezdxf 1.4.5 **仅**当 saveas 前在内存中置 rational 旗标（位 4，保留
# 位 8 的 planar -> 70=12）才写组码 41 权重（2026-12-28 实测：无旗标时权重落盘静默丢弃；
# 有旗标时文件携带 41 码且 ezdxf 读回完好）。注意 DXF 权重码是 41 —— 42 是节点容差。GD 解析器读同一原始 41 码、缺省 1.0。
#
# Golden / 金参考（regenerate after any fixture or tool change / 夹具或工具链变更后重跑）：
#   python3 tools/make_dxf_spline_fixture.py tests/fixtures/dxf_parity_spline.dxf
#   python3 tools/dxf2svg.py tests/fixtures/dxf_parity_spline.dxf --modelspace --out /tmp/sp_svg
#   python3 tools/svg_to_gpsym.py /tmp/sp_svg --out /tmp/sp_symbols.json
#   -> symbols[0].shape -> tests/fixtures/dxf_parity_spline_golden.json
import json
import sys

import ezdxf

OUT = sys.argv[1] if len(sys.argv) > 1 else "tests/fixtures/dxf_parity_spline.dxf"
SYMBOLS_JSON = sys.argv[2] if len(sys.argv) > 2 else ""
GOLDEN = sys.argv[3] if len(sys.argv) > 3 else ""


def main() -> None:
    doc = ezdxf.new("R2000")
    msp = doc.modelspace()
    # One straight anchor edge (like the ellipse fixture's left side).
    # 一条竖直锚边（与椭圆夹具的左侧竖边同类）。
    msp.add_line((0.0, 0.0), (0.0, 200.0))
    # Uniform cubic SPLINE (clamped knots written explicitly by ezdxf).
    # 均匀三次 SPLINE（ezdxf 显式写出钳位节点）。
    msp.add_open_spline(
        control_points=[(40.0, 20.0), (90.0, 110.0), (160.0, 30.0), (200.0, 140.0)],
        degree=3,
    )
    # Rational cubic SPLINE — weights written natively thanks to the rational flag.
    # 有理三次 SPLINE —— 因 rational 旗标而原生落盘权重。
    sp = msp.add_open_spline(
        control_points=[(20.0, 160.0), (70.0, 90.0), (140.0, 190.0), (190.0, 110.0)],
        degree=3,
    )
    sp.weights = [1.0, 2.0, 1.0, 1.0]
    sp.dxf.flags = 4 | 8  # rational | planar / 有理 | 平面
    # Rotated TEXT (rotation 20 deg CCW in y-up; both sides emit rot = -20 flipped).
    # 带旋转的 TEXT（y-up 逆时针 20 度；双侧翻转后 rot = -20）。
    msp.add_text("G-PID", dxfattribs={"height": 10.0, "rotation": 20.0,
                                      "insert": (30.0, 170.0)})
    # MTEXT with rotation 45 (pins the MTEXT rotation path too).
    # 旋转 45 度的 MTEXT（同时钉住 MTEXT 旋转路径）。
    mt = msp.add_mtext("LABEL", dxfattribs={"char_height": 8.0, "attachment_point": 1})
    mt.set_location((60.0, 60.0), rotation=45.0)
    doc.saveas(OUT)
    print("written:", OUT)

    # Optional golden regeneration in one step (keeps fixture and golden in lockstep).
    # 可选的一步式 golden 重生成（夹具与金参考同步保持一致）。
    if SYMBOLS_JSON and GOLDEN:
        import os
        import subprocess
        import tempfile
        with tempfile.TemporaryDirectory() as td:
            svg_dir = os.path.join(td, "svg")
            subprocess.run([sys.executable, os.path.join(os.path.dirname(__file__),
                             "dxf2svg.py"), OUT, "--modelspace", "--out", svg_dir],
                           check=True)
            symbols_path = os.path.join(td, "symbols.json")
            subprocess.run([sys.executable, os.path.join(os.path.dirname(__file__),
                             "svg_to_gpsym.py"), svg_dir, "--out", symbols_path],
                           check=True)
            with open(symbols_path, "r", encoding="utf-8") as f:
                shape = json.load(f)["symbols"][0]["shape"]
            with open(GOLDEN, "w", encoding="utf-8") as f:
                json.dump(shape, f, ensure_ascii=False, indent=2)
            print("golden written:", GOLDEN)


if __name__ == "__main__":
    main()
