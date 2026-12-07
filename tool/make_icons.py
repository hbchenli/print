#!/usr/bin/env python3
"""生成「随身打印」的 Android 启动图标。

- 传统图标 mipmap-*/ic_launcher.png：渐变圆角底 + 白色打印机
- 自适应图标 mipmap-*/ic_launcher_foreground.png：透明底打印机（留安全区）

运行：python3 tool/make_icons.py
"""

from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
RES = ROOT / "android" / "app" / "src" / "main" / "res"

TOP = (92, 107, 192)      # indigo 400
BOTTOM = (40, 53, 147)    # indigo 900
ACCENT = (57, 73, 171)
PAPER = (255, 255, 255)
LINE = (176, 190, 197)

LEGACY_SIZES = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
FOREGROUND_SIZES = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}

S = 4096  # 统一在 4096 画布上绘制后缩放，保证边缘平滑


def rounded_gradient(size: int) -> Image.Image:
    """竖直渐变 + 圆角遮罩。"""
    gradient = Image.new("RGB", (1, size))
    for y in range(size):
        t = y / max(size - 1, 1)
        gradient.putpixel(
            (0, y),
            tuple(round(TOP[i] + (BOTTOM[i] - TOP[i]) * t) for i in range(3)),
        )
    gradient = gradient.resize((size, size), Image.BILINEAR)

    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, size - 1, size - 1), radius=int(size * 0.22), fill=255
    )
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    out.paste(gradient, (0, 0), mask)
    return out


def draw_printer(canvas: Image.Image, scale: float = 1.0) -> None:
    """在给定画布中心画一台打印机，scale 控制占画布比例。"""
    draw = ImageDraw.Draw(canvas)
    size = canvas.width
    cx = size / 2
    cy = size / 2
    u = size * scale / 1024.0  # 以 1024 设计稿为单位

    def box(x0, y0, x1, y1):
        return (
            cx + (x0 - 512) * u,
            cy + (y0 - 512) * u,
            cx + (x1 - 512) * u,
            cy + (y1 - 512) * u,
        )

    def r(px):
        return int(px * u)

    # 进纸：从机身上方露出的纸张
    draw.rounded_rectangle(box(330, 190, 694, 470), radius=r(26), fill=PAPER)
    for i, y in enumerate((250, 310, 370)):
        draw.rounded_rectangle(
            box(380, y, 644 if i < 2 else 560, y + 22),
            radius=r(11),
            fill=LINE,
        )

    # 机身
    draw.rounded_rectangle(box(212, 402, 812, 748), radius=r(70), fill=PAPER)

    # 出纸口（深色细条）
    draw.rounded_rectangle(box(272, 540, 752, 578), radius=r(19), fill=ACCENT)

    # 出纸：压在机身下沿
    draw.rounded_rectangle(box(346, 690, 678, 838), radius=r(20), fill=PAPER)
    for y in (726, 774):
        draw.rounded_rectangle(box(392, y, 632, y + 20), radius=r(10), fill=LINE)


def build_legacy(size: int) -> Image.Image:
    base = rounded_gradient(S)
    draw_printer(base, scale=0.92)
    return base.resize((size, size), Image.LANCZOS)


def build_foreground(size: int) -> Image.Image:
    """自适应图标前景：内容限制在中间 66% 安全区内。"""
    base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw_printer(base, scale=0.62)
    return base.resize((size, size), Image.LANCZOS)


def main() -> None:
    for density, size in LEGACY_SIZES.items():
        folder = RES / f"mipmap-{density}"
        folder.mkdir(parents=True, exist_ok=True)
        build_legacy(size).save(folder / "ic_launcher.png", optimize=True)
        print(f"mipmap-{density}/ic_launcher.png  {size}x{size}")

    for density, size in FOREGROUND_SIZES.items():
        folder = RES / f"mipmap-{density}"
        build_foreground(size).save(folder / "ic_launcher_foreground.png", optimize=True)
        print(f"mipmap-{density}/ic_launcher_foreground.png  {size}x{size}")

    # 预览图，方便人工检查
    preview = ROOT / "build" / "icons"
    preview.mkdir(parents=True, exist_ok=True)
    build_legacy(512).save(preview / "ic_launcher_preview.png")
    print(f"preview -> {preview / 'ic_launcher_preview.png'}")


if __name__ == "__main__":
    main()
