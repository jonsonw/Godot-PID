#!/usr/bin/env python3
"""G-PID 启动画面/图标栅格化（本地零依赖：PIL 直绘，替代被沙箱拦截的 qlmanage）。"""
from PIL import Image, ImageDraw, ImageFont

ASSETS = "/Users/macbook/WorkBuddy/Godot-PID/Godot-PID-Core/assets/logo"
TEAL = (56, 178, 163, 255)
INK = (232, 238, 244, 255)
MUTED = (159, 179, 200, 255)
FAINT = (95, 115, 134, 255)
BG = (11, 18, 24, 255)


def load_font(names, size):
    """按候选顺序加载系统字体，返回第一个可用的。"""
    for path, idx in names:
        try:
            return ImageFont.truetype(path, size, index=idx)
        except Exception:
            continue
    return ImageFont.load_default()


LATIN_BOLD = [("/System/Library/Fonts/Helvetica.ttc", 1),
              ("/System/Library/Fonts/Helvetica.ttc", 0),
              ("/System/Library/Fonts/PingFang.ttc", 1)]
CJK = [("/System/Library/Fonts/PingFang.ttc", 0),
       ("/System/Library/Fonts/STHeiti Medium.ttc", 0)]


def draw_gauge(d, cx, cy, r, stroke):
    """仪表圆环 + 指针刻度（品牌图形）。"""
    d.ellipse([cx - r, cy - r, cx + r, cy + r], outline=INK, width=stroke)
    d.line([cx, cy - r, cx, cy - r + int(r * 0.45)], fill=INK, width=stroke)
    d.line([cx - r, cy, cx - r + int(r * 0.45), cy], fill=INK, width=stroke)


def draw_frame(d, x, y, w, h, radius, stroke):
    d.rounded_rectangle([x, y, x + w, y + h], radius=radius, outline=TEAL, width=stroke)


# ---------- 启动画面 1600x900（透明底，背景色由引擎 boot_splash/bg_color 提供） ----------
img = Image.new("RGBA", (1600, 900), (0, 0, 0, 0))
d = ImageDraw.Draw(img)
draw_frame(d, 700, 240, 200, 200, 28, 14)
draw_gauge(d, 800, 340, 52, 12)
f_title = load_font(LATIN_BOLD, 150)
f_sub = load_font(CJK, 44)
f_url = load_font(LATIN_BOLD, 30)
d.text((800, 555), "G-PID", font=f_title, fill=INK, anchor="mm")
d.text((800, 650), "安全可信 AI · P&ID 数据中枢", font=f_sub, fill=MUTED, anchor="mm")
d.text((800, 720), "g-pid.com", font=f_url, fill=FAINT, anchor="mm")
img.save(f"{ASSETS}/gpid_splash.png")
print("splash 1600x900 OK")

# ---------- 应用图标 512x512（深色圆角底） ----------
ico = Image.new("RGBA", (512, 512), (0, 0, 0, 0))
d2 = ImageDraw.Draw(ico)
d2.rounded_rectangle([0, 0, 511, 511], radius=96, fill=BG)
draw_frame(d2, 156, 60, 200, 200, 28, 14)
draw_gauge(d2, 256, 160, 52, 12)
f_ico = load_font(LATIN_BOLD, 92)
d2.text((256, 400), "G-PID", font=f_ico, fill=INK, anchor="mm")
ico.save(f"{ASSETS}/gpid_icon.png")
print("icon 512x512 OK")
