#!/usr/bin/env python3
# tools/make_dxf_blocks_fixture.py
# Generate the block-splitting parity fixture (tests/fixtures/dxf_parity_blocks.dxf).
# Programmatic (ezdxf) because a hand-written R2000 DXF lacks the subclass markers ezdxf
# requires. Coverage: non-zero block base point, LINE/CIRCLE/ARC/bulged LWPOLYLINE, a nested
# INSERT (rotate), an anonymous "*" junk block (must be skipped by both sides), and modelspace
# INSERTs with rotation + uniform scale.
# 生成块拆分 parity 夹具。程序化生成（ezdxf），因手写 R2000 DXF 缺 ezdxf 必需的子类标记。
# 覆盖：非零块基点、LINE/CIRCLE/ARC/带 bulge 的 LWPOLYLINE、嵌套 INSERT（旋转）、匿名 "*"
# 垃圾块（双侧均须跳过）、模型空间 INSERT 含旋转 + 等比缩放。
import sys

import ezdxf

OUT = sys.argv[1] if len(sys.argv) > 1 else "tests/fixtures/dxf_parity_blocks.dxf"

doc = ezdxf.new("R2000")

blk_a = doc.blocks.new(name="VALVE_A", base_point=(20.0, 20.0, 0.0))
blk_a.add_line((0.0, 20.0), (40.0, 20.0))
blk_a.add_circle((20.0, 20.0), radius=10.0)

blk_b = doc.blocks.new(name="VALVE_B", base_point=(0.0, 0.0, 0.0))
blk_b.add_arc((10.0, 10.0), radius=8.0, start_angle=0.0, end_angle=90.0)
blk_b.add_lwpolyline([(0.0, 0.0, 0.5), (20.0, 0.0), (20.0, 20.0)], format="xyb")

blk_n = doc.blocks.new(name="NESTED", base_point=(0.0, 0.0, 0.0))
blk_n.add_blockref("VALVE_A", insert=(0.0, 10.0),
                   dxfattribs={"rotation": 90.0, "xscale": 1.0, "yscale": 1.0})
blk_n.add_line((0.0, 0.0), (0.0, 10.0))

doc.blocks.new(name="*ANON_JUNK", base_point=(0.0, 0.0, 0.0)).add_line((0.0, 0.0), (1.0, 1.0))

msp = doc.modelspace()
msp.add_blockref("VALVE_A", (0.0, 0.0))
msp.add_blockref("VALVE_B", (100.0, 0.0),
                 dxfattribs={"rotation": 90.0, "xscale": 2.0, "yscale": 2.0})
msp.add_blockref("NESTED", (0.0, 100.0),
                 dxfattribs={"xscale": 1.5, "yscale": 1.5})

doc.saveas(OUT)
print("wrote", OUT)
