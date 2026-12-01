#!/usr/bin/env python3
"""يولّد أيقونة تطبيق «مخبزك» (سنبلة قمح داخل دائرة على أخضر) كملفات PNG لأندرويد.

الناتج في tools/android_res/ بهيكل مجلد res لأندرويد، وتنسخه خطوة في
.github/workflows/android.yml إلى android/app/src/main/res/ بعد توليد المشروع.
الهندسة نفسها في lib/features/splash/brand_logo.dart: غيّر الأرقام في الملفين معاً.

التشغيل (يحتاج playwright المثبّت مع Chromium):  python3 tools/make_icons.py
"""
import os
import sys

from playwright.sync_api import sync_playwright

GREEN = "#0E6B58"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "android_res")

# هندسة الشعار بوحدة نصف قطر الدائرة (المحور الرأسي نحو الأسفل).
STROKE = 0.045
HALF_WIDTH = 0.085
STEM_TOP, STEM_BOTTOM = -0.43, 0.63
TOP_GRAIN = (-0.43, 0.0, -0.74)  # (baseY, tipX, tipY)
SIDE_GRAINS = [(-0.16, -0.23, -0.39), (0.18, -0.21, -0.07)]


def leaf(cx, cy, r, base_y, tip_x, tip_y):
    bx, by = cx, cy + base_y * r
    tx, ty = cx + tip_x * r, cy + tip_y * r
    mx, my = (bx + tx) / 2, (by + ty) / 2
    dx, dy = tx - bx, ty - by
    length = (dx * dx + dy * dy) ** 0.5
    nx, ny = -dy / length, dx / length
    k = HALF_WIDTH * 2 * r
    c1 = (mx + nx * k, my + ny * k)
    c2 = (mx - nx * k, my - ny * k)
    return (
        f"M{bx:.2f},{by:.2f} Q{c1[0]:.2f},{c1[1]:.2f} {tx:.2f},{ty:.2f} "
        f"Q{c2[0]:.2f},{c2[1]:.2f} {bx:.2f},{by:.2f} Z"
    )


def logo_svg(size, diameter_fraction, background):
    """background: None (شفاف) أو 'square' (مربع أخضر بزوايا مدوّرة) أو 'full'."""
    cx = cy = size / 2
    r = size * diameter_fraction / 2
    stroke = r * STROKE
    parts = []
    if background == "square":
        radius = size * 0.22
        parts.append(f'<rect width="{size}" height="{size}" rx="{radius}" fill="{GREEN}"/>')
    elif background == "full":
        parts.append(f'<rect width="{size}" height="{size}" fill="{GREEN}"/>')
    parts.append(f'<circle cx="{cx}" cy="{cy}" r="{r - stroke / 2:.2f}"/>')
    parts.append(
        f'<line x1="{cx}" y1="{cy + STEM_TOP * r:.2f}" x2="{cx}" y2="{cy + STEM_BOTTOM * r:.2f}"/>'
    )
    paths = [leaf(cx, cy, r, *TOP_GRAIN)]
    for base_y, tip_x, tip_y in SIDE_GRAINS:
        paths.append(leaf(cx, cy, r, base_y, tip_x, tip_y))
        paths.append(leaf(cx, cy, r, base_y, -tip_x, tip_y))
    for d in paths:
        parts.append(f'<path d="{d}"/>')
    body = "".join(parts)
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
        f'viewBox="0 0 {size} {size}">'
        f'<g fill="none" stroke="#fff" stroke-width="{stroke:.3f}" '
        f'stroke-linecap="round" stroke-linejoin="round">{body}</g></svg>'
    ).replace(
        # المربع الأخضر يُرسم قبل المجموعة البيضاء: ننقله خارجها.
        f'<g fill="none" stroke="#fff"', f'<g fill="none" stroke="#fff"'
    )


def fix_background(svg):
    """يخرج مستطيل الخلفية من مجموعة الخط (حتى لا يأخذ حداً أبيض)."""
    import re

    match = re.search(r'<rect [^>]*/>', svg)
    if not match:
        return svg
    rect = match.group(0)
    svg = svg.replace(rect, "", 1)
    return svg.replace("<g ", rect + "<g ", 1)


def render(page, svg, size, path):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    page.set_viewport_size({"width": size, "height": size})
    page.set_content(
        '<html><body style="margin:0;background:transparent">' + svg + "</body></html>"
    )
    page.screenshot(path=path, omit_background=True, clip={"x": 0, "y": 0, "width": size, "height": size})


def main():
    legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
    foreground = {"mdpi": 108, "hdpi": 162, "xhdpi": 216, "xxhdpi": 324, "xxxhdpi": 432}
    with sync_playwright() as p:
        browser = p.chromium.launch()
        page = browser.new_page(device_scale_factor=1)
        for density, size in legacy.items():
            svg = fix_background(logo_svg(size, 0.66, "square"))
            render(page, svg, size, os.path.join(OUT, f"mipmap-{density}", "ic_launcher.png"))
        for density, size in foreground.items():
            # المنطقة الآمنة للأيقونة التكيفية: دائرة قطرها 61% من اللوحة.
            svg = logo_svg(size, 0.58, None)
            render(page, svg, size, os.path.join(OUT, f"drawable-{density}", "ic_launcher_foreground.png"))
        browser.close()

    write(
        os.path.join(OUT, "mipmap-anydpi-v26", "ic_launcher.xml"),
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@color/ic_launcher_background"/>\n'
        '    <foreground android:drawable="@drawable/ic_launcher_foreground"/>\n'
        "</adaptive-icon>\n",
    )
    write(
        os.path.join(OUT, "values", "ic_launcher_background.xml"),
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        f'    <color name="ic_launcher_background">{GREEN}</color>\n'
        "</resources>\n",
    )
    # شاشة الإقلاع الأصلية (قبل أول إطار من Flutter): أخضر مصمت كشاشة البداية.
    launch = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <item android:drawable="@color/ic_launcher_background"/>\n'
        "</layer-list>\n"
    )
    write(os.path.join(OUT, "drawable", "launch_background.xml"), launch)
    write(os.path.join(OUT, "drawable-v21", "launch_background.xml"), launch)
    # أندرويد 12 فما فوق: خلفية شاشة الإقلاع النظامية خضراء (الأيقونة تؤخذ من التطبيق).
    splash12 = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        '    <style name="LaunchTheme" parent="@android:style/Theme.Light.NoTitleBar">\n'
        '        <item name="android:windowBackground">@drawable/launch_background</item>\n'
        '        <item name="android:windowSplashScreenBackground">@color/ic_launcher_background</item>\n'
        '        <item name="android:windowSplashScreenAnimatedIcon">@drawable/splash_empty</item>\n'
        "    </style>\n"
        "</resources>\n"
    )
    write(
        os.path.join(OUT, "drawable", "splash_empty.xml"),
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
        '    android:width="48dp" android:height="48dp"\n'
        '    android:viewportWidth="48" android:viewportHeight="48">\n'
        '    <path android:fillColor="#00000000" android:pathData="M0,0h48v48h-48z"/>\n'
        "</vector>\n",
    )
    write(os.path.join(OUT, "values-v31", "styles.xml"), splash12)
    write(os.path.join(OUT, "values-night-v31", "styles.xml"), splash12)
    print("تم:", OUT)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


if __name__ == "__main__":
    sys.exit(main())
