#!/usr/bin/env python3
# Copyright © 2026 Jonson Wang
# Encode a PNG frame sequence into a looping GIF (ADR-55 batch 4B, spec §6B.1-③).
# Invoked ONLY by GPAnimExportIO (io layer) — the sole process-execution boundary.
# stdlib+Pillow only, fully local, zero network.
# 将 PNG 帧序列编码为循环 GIF（ADR-55 批次 4B，规格 §6B.1-③）。仅由 GPAnimExportIO
#（io 层）调用 —— 唯一的进程执行边界。仅用标准库 + Pillow，全本地、零网络。
import os
import sys

from PIL import Image


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: make_anim_gif.py <frames_dir> <out_gif>", file=sys.stderr)
        return 2
    gp_dir: str = sys.argv[1]
    gp_out: str = sys.argv[2]
    gp_names: list[str] = sorted(
        n for n in os.listdir(gp_dir)
        if n.startswith("frame_") and n.endswith(".png"))
    if not gp_names:
        print("no frames found", file=sys.stderr)
        return 3
    gp_imgs: list[Image.Image] = [
        Image.open(os.path.join(gp_dir, n)).convert("RGB") for n in gp_names]
    # 33 ms ≈ 30 fps; loop=0 = forever — the social-feed norm.
    # 33ms ≈ 30fps；loop=0 = 永久循环 —— 社交平台常态。
    gp_imgs[0].save(gp_out, save_all=True, append_images=gp_imgs[1:],
                    duration=33, loop=0)
    return 0


if __name__ == "__main__":
    sys.exit(main())
