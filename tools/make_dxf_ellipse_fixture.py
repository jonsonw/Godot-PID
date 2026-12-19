#!/usr/bin/env python3
# Copyright © 2026 Jonson Wang
# Generate the ELLIPSE parity fixture (modelspace LINE + partial ELLIPSE, ezdxf-written so
# the py authority can read it; the GD parser reads raw group codes and ignores the extra
# R2000 markers). Re-run: python3 tools/make_dxf_ellipse_fixture.py <out.dxf>
# 生成 ELLIPSE parity 夹具（模型空间 LINE + 部分 ELLIPSE，ezdxf 写出使 py 权威可读；GD 解析器
# 读原始组码、忽略多余 R2000 标记）。重跑：python3 tools/make_dxf_ellipse_fixture.py <out.dxf>
import sys

import ezdxf


def main() -> None:
    if len(sys.argv) != 2:
        sys.exit("usage: make_dxf_ellipse_fixture.py <out.dxf>")
    doc = ezdxf.new("R2000")
    msp = doc.modelspace()
    # One vertical straight edge (like the user's bowtie left side).
    # 一条竖直直边（对应用户弓形的左侧竖边）。
    msp.add_line((0.0, 0.0), (0.0, 200.0))
    # One partial ELLIPSE: rotated major axis, ratio 0.35, params 0 -> 2.4 rad — exercises
    # rotation, ratio and the partial-arc (open) path all at once.
    # 一段部分 ELLIPSE：长轴带旋转、比率 0.35、参数 0 -> 2.4 rad —— 同时覆盖旋转、比率与
    # 开放弧路径。
    msp.add_ellipse(
        (200.0, 100.0),
        major_axis=(220.0, 40.0),
        ratio=0.35,
        start_param=0.0,
        end_param=2.4,
    )
    doc.saveas(sys.argv[1])
    print("written:", sys.argv[1])


if __name__ == "__main__":
    main()
