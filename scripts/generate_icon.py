#!/usr/bin/env python3
"""Jxx OTP 应用图标生成脚本（仅依赖 Pillow）。

运行：
    python scripts/generate_icon.py

产物：
    JxxOTP/Resources/Assets.xcassets/Contents.json
    JxxOTP/Resources/Assets.xcassets/AccentColor.colorset/Contents.json
    JxxOTP/Resources/Assets.xcassets/AppIcon.appiconset/Contents.json
    JxxOTP/Resources/Assets.xcassets/AppIcon.appiconset/*.png

设计说明：
    * 满幅 1024 方图，无圆角、无透明通道（RGB PNG），符合 App Store 图标规范。
    * 午夜靛蓝斜向渐变 + 克制的宝蓝 / 青色径向光晕 + 细颗粒，避免大面积渐变的色带。
    * 中心主体：TOTP 进度圆环（约 77% 弧长，白色向青色渐变，缺口位于左上方）+ 盾牌
      + 锁孔；锁孔为镂空并压深为午夜蓝、内缘带冷色反光，兼顾安全含义与极小尺寸的辨识度。
    * 以 3x 超采样绘制主图后 LANCZOS 下采样，生成 iPhone / iPad / App Store 全部尺寸。

脚本只写入 assets 目录，不修改项目其它任何文件；可重复运行且结果确定
（仅噪点图层使用固定随机种子）。
"""

from __future__ import annotations

import json
import math
import random
import sys
from functools import lru_cache
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

# ---------------------------------------------------------------------------
# 路径与基础参数
# ---------------------------------------------------------------------------

REPO_ROOT = Path(__file__).resolve().parent.parent
ASSETS_DIR = REPO_ROOT / "JxxOTP" / "Resources" / "Assets.xcassets"
APPICON_DIR = ASSETS_DIR / "AppIcon.appiconset"
ACCENT_DIR = ASSETS_DIR / "AccentColor.colorset"

CANVAS = 1024          # 设计坐标系（逻辑像素）
SS = 3                 # 超采样倍数
SIZE = CANVAS * SS     # 实际绘制画布 3072 x 3072

# 主色（与 AccentColor 一致）
ACCENT_LIGHT = (0x3F, 0x6B, 0xFF)   # #3F6BFF
ACCENT_DARK = (0x6E, 0x9B, 0xFF)    # #6E9BFF

# ---------------------------------------------------------------------------
# 图标设计常量（逻辑坐标，0...1024）
# ---------------------------------------------------------------------------

CENTER = (512.0, 502.0)
RING_RADIUS = 286.0
RING_TUBE = 42.0
ARC_START_DEG = -90.0      # 12 点钟方向
ARC_SWEEP_DEG = 276.0      # 顺时针约 76.7% 的圆环，缺口落在左上方（9 点~12 点之间）
ARC_STOPS = [
    (0.00, (255, 255, 255)),
    (0.22, (236, 250, 255)),
    (0.50, (166, 240, 255)),
    (0.78, (78, 221, 255)),
    (1.00, (40, 199, 255)),
]

# 盾牌几何：圆角顶边 + 直肩 + 贝塞尔收拢的圆润底部
SHIELD_CX = 512.0
SHIELD_TOP = 338.0
SHIELD_BOTTOM = 666.0
SHIELD_HALF_WIDTH = 130.0
SHIELD_CORNER = 46.0
SHIELD_SHOULDER_Y = 452.0

# 锁孔几何（镂空）
KEYHOLE_HEAD = (512.0, 458.0, 35.0)       # x, y, r
KEYHOLE_STEM_TOP_Y = 473.0
KEYHOLE_STEM_BOTTOM_Y = 572.0
KEYHOLE_STEM_TOP_HALF = 14.0
KEYHOLE_STEM_BOTTOM_HALF = 31.0
KEYHOLE_BOTTOM = (512.0, 574.0, 32.0)     # x, y, r

# 背景
BG_STOPS = [
    (0.00, (20, 34, 94)),    # 左上：深靛蓝 #14225E
    (0.40, (12, 21, 64)),   # #0C1540
    (0.72, (8, 13, 42)),    # #080D2A
    (1.00, (4, 7, 22)),     # 右下：午夜蓝 #040716
]

# 名称：AppIcon.appiconset 中每个槽位使用独立文件，保证 filename 与文件一一对应
# (idiom, size, scale, pixel_size)
ICON_ENTRIES = [
    ("iphone", "20x20", "2x", 40, "AppIcon-iPhone-20@2x.png"),
    ("iphone", "20x20", "3x", 60, "AppIcon-iPhone-20@3x.png"),
    ("iphone", "29x29", "2x", 58, "AppIcon-iPhone-29@2x.png"),
    ("iphone", "29x29", "3x", 87, "AppIcon-iPhone-29@3x.png"),
    ("iphone", "40x40", "2x", 80, "AppIcon-iPhone-40@2x.png"),
    ("iphone", "40x40", "3x", 120, "AppIcon-iPhone-40@3x.png"),
    ("iphone", "60x60", "2x", 120, "AppIcon-iPhone-60@2x.png"),
    ("iphone", "60x60", "3x", 180, "AppIcon-iPhone-60@3x.png"),
    ("ipad", "20x20", "1x", 20, "AppIcon-iPad-20@1x.png"),
    ("ipad", "20x20", "2x", 40, "AppIcon-iPad-20@2x.png"),
    ("ipad", "29x29", "1x", 29, "AppIcon-iPad-29@1x.png"),
    ("ipad", "29x29", "2x", 58, "AppIcon-iPad-29@2x.png"),
    ("ipad", "40x40", "1x", 40, "AppIcon-iPad-40@1x.png"),
    ("ipad", "40x40", "2x", 80, "AppIcon-iPad-40@2x.png"),
    ("ipad", "76x76", "1x", 76, "AppIcon-iPad-76@1x.png"),
    ("ipad", "76x76", "2x", 152, "AppIcon-iPad-76@2x.png"),
    ("ipad", "83.5x83.5", "2x", 167, "AppIcon-iPad-83.5@2x.png"),
    ("ios-marketing", "1024x1024", "1x", 1024, "AppIcon-1024.png"),
]


# ---------------------------------------------------------------------------
# 通用工具
# ---------------------------------------------------------------------------

def clamp(value: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return lo if value < lo else hi if value > hi else value


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


def color_ramp(stops, t: float):
    """在多段色标之间线性插值，返回 (r, g, b)。"""
    t = clamp(t)
    for i in range(len(stops) - 1):
        t0, c0 = stops[i]
        t1, c1 = stops[i + 1]
        if t <= t1:
            k = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
            return tuple(int(round(lerp(a, b, k))) for a, b in zip(c0, c1))
    return tuple(stops[-1][1])


def cubic_points(p0, p1, p2, p3, n=56):
    """三次贝塞尔采样（不含起点，含终点）。"""
    pts = []
    for i in range(1, n + 1):
        t = i / n
        mt = 1.0 - t
        x = (mt ** 3) * p0[0] + 3 * (mt ** 2) * t * p1[0] + 3 * mt * (t ** 2) * p2[0] + (t ** 3) * p3[0]
        y = (mt ** 3) * p0[1] + 3 * (mt ** 2) * t * p1[1] + 3 * mt * (t ** 2) * p2[1] + (t ** 3) * p3[1]
        pts.append((x, y))
    return pts


def arc_points(cx, cy, r, start_deg, end_deg, n=24):
    pts = []
    for i in range(n + 1):
        a = math.radians(start_deg + (end_deg - start_deg) * i / n)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def composite_tile(canvas: Image.Image, tile: Image.Image, left: int, top: int) -> None:
    """把 RGBA tile 合成到 RGBA canvas 的 (left, top)（允许越界裁剪）。"""
    layer = Image.new("RGBA", canvas.size, (0, 0, 0, 0))
    layer.paste(tile, (int(left), int(top)))
    canvas.alpha_composite(layer)


# ---------------------------------------------------------------------------
# 背景
# ---------------------------------------------------------------------------

@lru_cache(maxsize=None)
def _linear_field(stops, res: int = 192) -> Image.Image:
    """低分辨率二维渐变：左上亮、右下暗，再放大到画布。"""
    data = bytearray()
    for j in range(res):
        yn = j / (res - 1)
        for i in range(res):
            xn = i / (res - 1)
            t = 0.42 * xn + 0.58 * yn
            data.extend(color_ramp(stops, t))
    return Image.frombytes("RGB", (res, res), bytes(data))


def add_radial_glow(canvas: Image.Image, cx: float, cy: float, radius: float,
                    color, strength: float, power: float = 2.0, res: int = 384) -> None:
    """在逻辑坐标 (cx, cy) 叠加径向光晕；alpha 从中心 strength 平滑衰减到 0。"""
    data = bytearray(res * res)
    cxn, cyn = cx / CANVAS, cy / CANVAS
    rn = radius / CANVAS
    for j in range(res):
        yn = (j + 0.5) / res
        for i in range(res):
            xn = (i + 0.5) / res
            d = math.hypot(xn - cxn, yn - cyn) / rn
            if d < 1.0:
                a = ((1.0 - d) ** power) * strength
                data[j * res + i] = int(round(255 * a))
    mask = Image.frombytes("L", (res, res), bytes(data)).resize((SIZE, SIZE), Image.BICUBIC)
    layer = Image.new("RGBA", (SIZE, SIZE), tuple(color) + (0,))
    layer.putalpha(mask)
    canvas.alpha_composite(layer)


def add_vignette(canvas: Image.Image, strength: float = 0.44, start: float = 0.46,
                 power: float = 1.7, res: int = 384) -> None:
    """四角压暗，让中心主体更聚焦。"""
    data = bytearray(res * res)
    for j in range(res):
        yn = (j + 0.5) / res * 2.0 - 1.0
        for i in range(res):
            xn = (i + 0.5) / res * 2.0 - 1.0
            d = math.hypot(xn, yn) / math.sqrt(2.0)
            t = clamp((d - start) / (1.0 - start))
            data[j * res + i] = int(round(255 * strength * (t ** power)))
    mask = Image.frombytes("L", (res, res), bytes(data)).resize((SIZE, SIZE), Image.BICUBIC)
    layer = Image.new("RGBA", (SIZE, SIZE), (2, 4, 16, 0))
    layer.putalpha(mask)
    canvas.alpha_composite(layer)


def add_grain(image: Image.Image, seed: int = 20260517, sigma: float = 15.0,
              amount: float = 0.10) -> Image.Image:
    """细微颗粒，打散暗部渐变的色带；固定种子保证可复现。"""
    rng = random.Random(seed)
    w, h = image.size
    # 低分辨率噪点放大，避免逐像素拖慢；约 1.5 逻辑像素的柔和颗粒
    res = 640
    px = bytes(
        max(0, min(255, int(round(rng.gauss(128.0, sigma)))))
        for _ in range(res * res)
    )
    noise = Image.frombytes("L", (res, res), px).resize((w, h), Image.BILINEAR).convert("RGB")
    overlaid = ImageChops.overlay(image.convert("RGB"), noise)
    return Image.blend(image.convert("RGB"), overlaid, amount)


def build_background() -> Image.Image:
    canvas = _linear_field(tuple(BG_STOPS)).resize((SIZE, SIZE), Image.BICUBIC).convert("RGBA")

    # 克制的光晕：左上宝蓝、右上紫靛、中心偏青、右下冷蓝、左下深蓝
    add_radial_glow(canvas, 300, 222, 620, (58, 88, 255), 0.34, power=2.0)
    add_radial_glow(canvas, 790, 176, 430, (96, 62, 255), 0.18, power=2.2)
    add_radial_glow(canvas, 512, 502, 500, (30, 190, 255), 0.20, power=2.0)
    add_radial_glow(canvas, 700, 800, 390, (24, 150, 255), 0.20, power=2.2)
    add_radial_glow(canvas, 150, 790, 430, (30, 62, 220), 0.20, power=2.2)

    add_vignette(canvas)
    return canvas


# ---------------------------------------------------------------------------
# 圆环（TOTP 进度）
# ---------------------------------------------------------------------------

def annulus_layer(cx: float, cy: float, radius: float, width: float,
                  color, alpha: float) -> Image.Image:
    """纯色圆环（中心线半径 radius）。"""
    mask = Image.new("L", (SIZE, SIZE), 0)
    d = ImageDraw.Draw(mask)
    outer = radius + width / 2.0
    inner = radius - width / 2.0
    d.ellipse([(cx - outer) * SS, (cy - outer) * SS, (cx + outer) * SS, (cy + outer) * SS], fill=255)
    d.ellipse([(cx - inner) * SS, (cy - inner) * SS, (cx + inner) * SS, (cy + inner) * SS], fill=0)
    mask = mask.point(lambda v: int(round(v * alpha)))
    layer = Image.new("RGBA", (SIZE, SIZE), tuple(color) + (0,))
    layer.putalpha(mask)
    return layer


def progress_arc_layer(cx: float, cy: float, radius: float, tube: float,
                       start_deg: float, sweep_deg: float, stops, n: int = 900) -> Image.Image:
    """用圆形笔刷沿圆弧连续盖章：天然圆头端点 + 可做颜色渐变。"""
    layer = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    half = tube / 2.0 * SS
    for i in range(n + 1):
        f = i / n
        a = math.radians(start_deg + sweep_deg * f)
        x = (cx + radius * math.cos(a)) * SS
        y = (cy + radius * math.sin(a)) * SS
        col = color_ramp(stops, f) + (255,)
        d.ellipse([x - half, y - half, x + half, y + half], fill=col)
    return layer


def build_ring(canvas: Image.Image) -> None:
    cx, cy = CENTER

    # 极细的外围仪表刻度环，增加精密感（小尺寸自然不可见）
    canvas.alpha_composite(annulus_layer(cx, cy, 332, 2.2, (255, 255, 255), 0.14))
    canvas.alpha_composite(annulus_layer(cx, cy, 372, 2.0, (255, 255, 255), 0.06))

    # 轨道（低对比度整圆）
    canvas.alpha_composite(annulus_layer(cx, cy, RING_RADIUS, RING_TUBE, (255, 255, 255), 0.105))
    # 轨道内侧极细高光，让轨道略微“浮起”
    canvas.alpha_composite(annulus_layer(cx, cy, RING_RADIUS - RING_TUBE / 2.0 + 1.3, 1.4, (255, 255, 255), 0.10))

    arc = progress_arc_layer(cx, cy, RING_RADIUS, RING_TUBE, ARC_START_DEG, ARC_SWEEP_DEG, ARC_STOPS)

    # 光晕：宽而柔的青色外晕 + 较紧的亮晕
    wide = arc.filter(ImageFilter.GaussianBlur(radius=26 * SS))
    wide.putalpha(wide.getchannel("A").point(lambda v: int(v * 0.30)))
    canvas.alpha_composite(wide)

    tight = arc.filter(ImageFilter.GaussianBlur(radius=9 * SS))
    tight.putalpha(tight.getchannel("A").point(lambda v: int(v * 0.52)))
    canvas.alpha_composite(tight)

    # 清晰弧线
    canvas.alpha_composite(arc)

    # 起止端点的柔光珠
    start_angle = math.radians(ARC_START_DEG)
    end_angle = math.radians(ARC_START_DEG + ARC_SWEEP_DEG)
    start_pt = (cx + RING_RADIUS * math.cos(start_angle), cy + RING_RADIUS * math.sin(start_angle))
    end_pt = (cx + RING_RADIUS * math.cos(end_angle), cy + RING_RADIUS * math.sin(end_angle))
    add_radial_glow(canvas, start_pt[0], start_pt[1], 62, (235, 250, 255), 0.50, power=2.4)
    add_radial_glow(canvas, end_pt[0], end_pt[1], 58, (40, 199, 255), 0.48, power=2.4)


# ---------------------------------------------------------------------------
# 盾牌 + 锁孔
# ---------------------------------------------------------------------------

def shield_polygon():
    """盾牌轮廓（顺时针），逻辑坐标。"""
    cx = SHIELD_CX
    top, bottom = SHIELD_TOP, SHIELD_BOTTOM
    hw, cr = SHIELD_HALF_WIDTH, SHIELD_CORNER
    shoulder = SHIELD_SHOULDER_Y
    pts = []

    # 左上圆角（180° -> 270°）
    pts += arc_points(cx - hw + cr, top + cr, cr, 180, 270, n=18)
    # 顶边（直接到右上圆角起点）
    pts += arc_points(cx + hw - cr, top + cr, cr, 270, 360, n=18)

    # 右侧直肩 -> 贝塞尔底部
    pts.append((cx + hw, shoulder))
    pts += cubic_points(
        (cx + hw, shoulder),
        (cx + hw, shoulder + 84),
        (cx + hw * 0.46, bottom - 56),
        (cx, bottom),
        n=56,
    )
    # 左侧贝塞尔 -> 直肩
    pts += cubic_points(
        (cx, bottom),
        (cx - hw * 0.46, bottom - 56),
        (cx - hw, shoulder + 84),
        (cx - hw, shoulder),
        n=56,
    )
    pts.append((cx - hw, top + cr))
    return pts


def build_keyhole_mask() -> Image.Image:
    mask = Image.new("L", (SIZE, SIZE), 0)
    d = ImageDraw.Draw(mask)
    hx, hy, hr = KEYHOLE_HEAD
    d.ellipse([(hx - hr) * SS, (hy - hr) * SS, (hx + hr) * SS, (hy + hr) * SS], fill=255)
    d.polygon([
        ((KEYHOLE_HEAD[0] - KEYHOLE_STEM_TOP_HALF) * SS, KEYHOLE_STEM_TOP_Y * SS),
        ((KEYHOLE_HEAD[0] + KEYHOLE_STEM_TOP_HALF) * SS, KEYHOLE_STEM_TOP_Y * SS),
        ((KEYHOLE_HEAD[0] + KEYHOLE_STEM_BOTTOM_HALF) * SS, KEYHOLE_STEM_BOTTOM_Y * SS),
        ((KEYHOLE_HEAD[0] - KEYHOLE_STEM_BOTTOM_HALF) * SS, KEYHOLE_STEM_BOTTOM_Y * SS),
    ], fill=255)
    bx, by, br = KEYHOLE_BOTTOM
    d.ellipse([(bx - br) * SS, (by - br) * SS, (bx + br) * SS, (by + br) * SS], fill=255)
    return mask


def shield_gradient_tile(width: int, height: int) -> Image.Image:
    """盾牌填充：左上纯白 -> 右下冷蓝白；小图放大保持平滑。"""
    stops = [
        (0.00, (255, 255, 255)),
        (0.36, (250, 253, 255)),
        (0.68, (232, 243, 255)),
        (1.00, (201, 221, 255)),
    ]
    res = 160
    data = bytearray()
    for j in range(res):
        yn = j / (res - 1)
        for i in range(res):
            xn = i / (res - 1)
            t = 0.34 * xn + 0.66 * yn
            data.extend(color_ramp(stops, t))
    return Image.frombytes("RGB", (res, res), bytes(data)).resize((width, height), Image.BICUBIC)


def build_shield(canvas: Image.Image) -> None:
    cx = SHIELD_CX

    # 轮廓遮罩
    silhouette = Image.new("L", (SIZE, SIZE), 0)
    ImageDraw.Draw(silhouette).polygon(
        [(x * SS, y * SS) for x, y in shield_polygon()], fill=255
    )
    keyhole = build_keyhole_mask()
    cut = ImageChops.subtract(silhouette, keyhole)   # 镂空后的实际形状

    # 1) 投影：向下轻微偏移 + 大模糊，给盾牌厚度与悬浮感
    shadow = Image.new("RGBA", (SIZE, SIZE), (2, 4, 18, 0))
    shadow.putalpha(cut.point(lambda v: int(v * 0.62)))
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=30 * SS))
    composite_tile(canvas, shadow, 0, 22 * SS)

    # 2) 外发光：宽蓝晕 + 紧青晕（克制）
    glow_wide = Image.new("RGBA", (SIZE, SIZE), (46, 102, 255, 0))
    glow_wide.putalpha(cut.point(lambda v: int(v * 0.30)))
    glow_wide = glow_wide.filter(ImageFilter.GaussianBlur(radius=78 * SS))
    canvas.alpha_composite(glow_wide)

    glow_tight = Image.new("RGBA", (SIZE, SIZE), (64, 214, 255, 0))
    glow_tight.putalpha(cut.point(lambda v: int(v * 0.44)))
    glow_tight = glow_tight.filter(ImageFilter.GaussianBlur(radius=34 * SS))
    canvas.alpha_composite(glow_tight)

    # 3) 盾牌本体（渐变填充）
    left = int(round((cx - SHIELD_HALF_WIDTH) * SS))
    top = int(round(SHIELD_TOP * SS))
    w = int(round(SHIELD_HALF_WIDTH * 2 * SS))
    h = int(round((SHIELD_BOTTOM - SHIELD_TOP) * SS))
    tile = shield_gradient_tile(w, h).convert("RGBA")
    mask_crop = cut.crop((left, top, left + w, top + h))
    tile.putalpha(mask_crop)
    composite_tile(canvas, tile, left, top)

    # 4) 锁孔内部压深：让镂空呈午夜蓝而非透出背景光，增强与白色盾牌的对比
    hole_shade = Image.new("RGBA", (SIZE, SIZE), (5, 11, 32, 0))
    hole_shade.putalpha(keyhole.point(lambda v: int(v * 0.58)))
    canvas.alpha_composite(hole_shade)

    # 5) 锁孔内缘：在镂空周围加一点冷色反光，让孔洞更有深度
    key_glow = Image.new("RGBA", (SIZE, SIZE), (120, 225, 255, 0))
    key_glow.putalpha(keyhole.point(lambda v: int(v * 0.55)))
    key_glow = key_glow.filter(ImageFilter.GaussianBlur(radius=7 * SS))
    key_glow.putalpha(ImageChops.multiply(key_glow.getchannel("A"), cut))
    canvas.alpha_composite(key_glow)


# ---------------------------------------------------------------------------
# 整体绘制
# ---------------------------------------------------------------------------

def render_master() -> Image.Image:
    canvas = build_background()
    build_ring(canvas)
    build_shield(canvas)
    # 极轻的整体冷色边缘光（不为过，仅让主体与背景更融合）
    add_vignette(canvas, strength=0.16, start=0.62, power=2.0)
    master = add_grain(canvas, amount=0.09)
    return master


def render_size(master: Image.Image, px: int) -> Image.Image:
    """主图为 3x 超采样画布，所有输出尺寸（含 1024）统一由主图下采样。"""
    if master.size == (px, px):
        return master.copy()
    return master.resize((px, px), Image.LANCZOS)


# ---------------------------------------------------------------------------
# 资源目录 / Contents.json
# ---------------------------------------------------------------------------

def appicon_contents() -> dict:
    images = []
    for idiom, size, scale, _px, filename in ICON_ENTRIES:
        images.append({
            "filename": filename,
            "idiom": idiom,
            "scale": scale,
            "size": size,
        })
    return {
        "images": images,
        "info": {"author": "xcode", "version": 1},
    }


def accent_color(components, appearances=None) -> dict:
    entry = {
        "color": {
            "color-space": "srgb",
            "components": {
                "alpha": "1.000",
                "blue": "0x%02X" % components[2],
                "green": "0x%02X" % components[1],
                "red": "0x%02X" % components[0],
            },
        },
        "idiom": "universal",
    }
    if appearances:
        entry["appearances"] = appearances
    return entry


def accent_contents() -> dict:
    return {
        "colors": [
            accent_color(ACCENT_LIGHT),
            accent_color(
                ACCENT_DARK,
                appearances=[{"appearance": "luminosity", "value": "dark"}],
            ),
        ],
        "info": {"author": "xcode", "version": 1},
    }


def write_json(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8", newline="\n") as fh:
        json.dump(payload, fh, ensure_ascii=False, indent=2)
        fh.write("\n")


def write_pngs(master: Image.Image) -> None:
    APPICON_DIR.mkdir(parents=True, exist_ok=True)
    rendered = {}
    for idiom, size, scale, px, filename in ICON_ENTRIES:
        if px not in rendered:
            rendered[px] = render_size(master, px).convert("RGB")
        img = rendered[px]
        img.save(APPICON_DIR / filename, format="PNG", optimize=True)
    # 清理不属于当前清单的旧 PNG，保证 filename 与实际文件一一对应
    expected = {entry[4] for entry in ICON_ENTRIES}
    for stale in APPICON_DIR.glob("*.png"):
        if stale.name not in expected:
            stale.unlink()


def write_catalog(master: Image.Image) -> None:
    ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    APPICON_DIR.mkdir(parents=True, exist_ok=True)
    ACCENT_DIR.mkdir(parents=True, exist_ok=True)

    write_json(ASSETS_DIR / "Contents.json", {"info": {"author": "xcode", "version": 1}})
    write_json(ACCENT_DIR / "Contents.json", accent_contents())
    write_json(APPICON_DIR / "Contents.json", appicon_contents())
    write_pngs(master)


# ---------------------------------------------------------------------------
# 校验
# ---------------------------------------------------------------------------

def validate() -> None:
    errors = []

    def fail(message: str) -> None:
        errors.append(message)

    # 根目录
    root = json.loads((ASSETS_DIR / "Contents.json").read_text(encoding="utf-8"))
    if root.get("info", {}).get("version") != 1:
        fail("根 Contents.json 缺少 info.version = 1")

    # AccentColor
    accent = json.loads((ACCENT_DIR / "Contents.json").read_text(encoding="utf-8"))
    colors = accent.get("colors", [])
    if len(colors) != 2:
        fail(f"AccentColor 应有 2 个颜色（亮/暗），实际 {len(colors)}")
    else:
        light = colors[0]["color"]["components"]
        dark = colors[1]["color"]["components"]
        dark_appearance = colors[1].get("appearances", [{}])[0]
        if (light["red"], light["green"], light["blue"]) != ("0x3F", "0x6B", "0xFF"):
            fail(f"亮色 AccentColor 不是 #3F6BFF: {light}")
        if (dark["red"], dark["green"], dark["blue"]) != ("0x6E", "0x9B", "0xFF"):
            fail(f"深色 AccentColor 不是 #6E9BFF: {dark}")
        if dark_appearance.get("appearance") != "luminosity" or dark_appearance.get("value") != "dark":
            fail("深色 AccentColor 的 appearances 不正确")

    # AppIcon
    appicon = json.loads((APPICON_DIR / "Contents.json").read_text(encoding="utf-8"))
    images = appicon.get("images", [])
    if len(images) != len(ICON_ENTRIES):
        fail(f"AppIcon 槽位数量应为 {len(ICON_ENTRIES)}，实际 {len(images)}")

    expected_by_name = {entry[4]: entry for entry in ICON_ENTRIES}
    seen = set()
    for image in images:
        filename = image.get("filename")
        if not filename:
            fail(f"AppIcon 槽位缺少 filename: {image}")
            continue
        if filename in seen:
            fail(f"filename 重复: {filename}")
        seen.add(filename)
        entry = expected_by_name.get(filename)
        if entry is None:
            fail(f"未知 filename: {filename}")
            continue
        idiom, size, scale, px, _ = entry
        if (image.get("idiom"), image.get("size"), image.get("scale")) != (idiom, size, scale):
            fail(f"{filename} 的槽位声明不一致: {image}")
        path = APPICON_DIR / filename
        if not path.exists():
            fail(f"缺少文件: {filename}")
            continue
        try:
            with Image.open(path) as im:
                im.load()
                if im.size != (px, px):
                    fail(f"{filename} 尺寸应为 {px}x{px}，实际 {im.size}")
                if im.format != "PNG":
                    fail(f"{filename} 不是 PNG")
                if im.mode != "RGB":
                    fail(f"{filename} 应为 RGB（无 alpha），实际 {im.mode}")
                rgba = im.convert("RGBA")
                lo, _hi = rgba.getchannel("A").getextrema()
                if lo != 255:
                    fail(f"{filename} 存在非不透明像素（alpha 最小值 {lo}）")
                # 无透明通道且不透明；四角必须有内容（满幅、无圆角）
                for corner in ((0, 0), (px - 1, 0), (0, px - 1), (px - 1, px - 1)):
                    if rgba.getpixel(corner)[3] != 255:
                        fail(f"{filename} 角落像素透明: {corner}")
        except Exception as exc:  # noqa: BLE001
            fail(f"读取 {filename} 失败: {exc}")

    on_disk = {p.name for p in APPICON_DIR.glob("*.png")}
    extra = sorted(on_disk - seen)
    if extra:
        fail(f"AppIcon.appiconset 中存在未在 Contents.json 声明的 PNG: {extra}")
    missing = sorted(seen - on_disk)
    if missing:
        fail(f"Contents.json 声明的文件缺失: {missing}")

    # 检查 1024 大图尺寸与“满幅无圆角”：四角都应是不透明深色
    icon_1024 = APPICON_DIR / "AppIcon-1024.png"
    if icon_1024.exists():
        with Image.open(icon_1024) as im:
            if im.size != (1024, 1024):
                fail("1024 图标尺寸错误")
            if im.mode != "RGB":
                fail("1024 图标应为 RGB（无 alpha 通道）")

    if errors:
        print("\n[校验失败]")
        for err in errors:
            print("  - " + err)
        raise SystemExit(1)

    print("\n[校验通过]")
    print(f"  - AppIcon 槽位 {len(images)} 个，PNG {len(on_disk)} 个，filename 一一对应")
    print("  - 全部 PNG 尺寸正确、RGB 无 alpha 通道（等价 RGBA 全不透明 alpha=255）")
    print("  - 1024 图标 1024x1024、满幅无圆角、无透明")
    print("  - AccentColor：亮 #3F6BFF / 深 #6E9BFF（srgb）")
    print("  - 所有 Contents.json 可解析")


# ---------------------------------------------------------------------------
# 入口
# ---------------------------------------------------------------------------

def main() -> int:
    master = render_master()
    write_catalog(master)
    validate()

    print("\n生成文件：")
    print(f"  {ASSETS_DIR / 'Contents.json'}")
    print(f"  {ACCENT_DIR / 'Contents.json'}")
    print(f"  {APPICON_DIR / 'Contents.json'}")
    for _idiom, _size, _scale, px, filename in ICON_ENTRIES:
        print(f"  {APPICON_DIR / filename}  ({px}x{px})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
