"""Builds the amber app icon (design/Snore App Screens.html, "Logo and app icon")
as SVG sources, then renders every Android and iOS launcher icon with rsvg-convert.

Run from the project root:  python3 design/icon/make_icons.py
"""
import json
import os
import subprocess

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
RES = os.path.join(ROOT, 'android/app/src/main/res')
IOS = os.path.join(ROOT, 'ios/Runner/Assets.xcassets/AppIcon.appiconset')

GRAD = ('<linearGradient id="g" gradientUnits="userSpaceOnUse" x1="0" y1="400" '
        'x2="0" y2="160"><stop offset="0" stop-color="#3D2706"/>'
        '<stop offset="1" stop-color="#0B0B0B"/></linearGradient>')


def mark(color):
    rings = ''.join(
        f'<circle cx="200" cy="200" r="{r}" fill="none" stroke="{color}" '
        f'stroke-opacity="{o}" stroke-width="{w}"/>'
        for r, o, w in [(168, 0.14, 4), (130, 0.3, 5), (92, 0.6, 6)])
    moon = (f'<path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z" '
            f'transform="translate(140 140) scale(5)" fill="{color}"/>')
    return rings + moon


def svg(view_box, body, defs=''):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{view_box}">'
            f'<defs>{defs}</defs>{body}</svg>')


# The design's 400×400 box is the visible part of the icon. Adaptive icons
# are 108dp with 72dp visible, so their canvas is 600 units centred on it.
ADAPTIVE = '-100 -100 600 600'
SOURCES = {
    'icon.svg': svg('0 0 400 400',
                    '<rect width="400" height="400" fill="url(#g)"/>' +
                    mark('#FFB020'), GRAD),
    'icon_rounded.svg': svg('0 0 400 400',
                            '<rect width="400" height="400" rx="92" '
                            'fill="url(#g)"/>' + mark('#FFB020'), GRAD),
    'adaptive_foreground.svg': svg(ADAPTIVE, mark('#FFB020')),
    'adaptive_background.svg': svg(
        ADAPTIVE, '<rect x="-100" y="-100" width="600" height="600" '
        'fill="url(#g)"/>', GRAD),
    'adaptive_monochrome.svg': svg(ADAPTIVE, mark('#FFFFFF')),
}


def render(src, out, px):
    os.makedirs(os.path.dirname(out), exist_ok=True)
    subprocess.run(['rsvg-convert', '-w', str(px), '-h', str(px),
                    os.path.join(HERE, src), '-o', out], check=True)


def main():
    for name, text in SOURCES.items():
        with open(os.path.join(HERE, name), 'w') as f:
            f.write(text)

    densities = {'mdpi': 1, 'hdpi': 1.5, 'xhdpi': 2, 'xxhdpi': 3, 'xxxhdpi': 4}
    for d, k in densities.items():
        folder = os.path.join(RES, f'mipmap-{d}')
        render('icon_rounded.svg', os.path.join(folder, 'ic_launcher.png'),
               round(48 * k))
        for layer in ('foreground', 'background', 'monochrome'):
            render(f'adaptive_{layer}.svg',
                   os.path.join(folder, f'ic_launcher_{layer}.png'),
                   round(108 * k))

    anydpi = os.path.join(RES, 'mipmap-anydpi-v26')
    os.makedirs(anydpi, exist_ok=True)
    with open(os.path.join(anydpi, 'ic_launcher.xml'), 'w') as f:
        f.write('<?xml version="1.0" encoding="utf-8"?>\n'
                '<adaptive-icon xmlns:android='
                '"http://schemas.android.com/apk/res/android">\n'
                '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
                '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
                '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n'
                '</adaptive-icon>\n')

    # iOS: re-render every icon listed in the asset catalogue at its size.
    with open(os.path.join(IOS, 'Contents.json')) as f:
        images = json.load(f)['images']
    for img in images:
        name = img.get('filename')
        if not name:
            continue
        size = float(img['size'].split('x')[0])
        scale = int(img['scale'].rstrip('x'))
        render('icon.svg', os.path.join(IOS, name), round(size * scale))

    print('Icons written.')


if __name__ == '__main__':
    main()
