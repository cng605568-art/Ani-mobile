#!/usr/bin/env python3
"""Idempotently apply Ani's platform customisations to the Flutter-generated
android/ and ios/ folders: permissions, cleartext/ATS for HLS mirrors, app
name, OLED-black launch screens and the launcher icons in assets/branding/.

Run after `flutter create` (see tool/scaffold_platforms.sh). Every step checks
before it writes, so running it twice changes nothing.
"""

from __future__ import annotations

import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
APP_NAME = "Ani"


def log(msg: str) -> None:
    print(f"[patch] {msg}")


def write_if_changed(path: Path, text: str) -> None:
    if path.read_text(encoding="utf-8") != text:
        path.write_text(text, encoding="utf-8")
        log(f"updated {path.relative_to(ROOT)}")


# --------------------------------------------------------------------- android

def patch_android() -> None:
    manifest = ROOT / "android/app/src/main/AndroidManifest.xml"
    if not manifest.exists():
        log("no Android manifest, skipping Android")
        return
    text = manifest.read_text(encoding="utf-8")

    permissions = [
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
    ]
    for perm in permissions:
        if perm not in text:
            text = text.replace(
                "<application",
                f'<uses-permission android:name="{perm}" />\n    <application',
                1,
            )

    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_NAME}"', text, count=1)

    if "usesCleartextTraffic" not in text:
        text = text.replace("<application", '<application\n        android:usesCleartextTraffic="true"', 1)

    write_if_changed(manifest, text)

    res = ROOT / "android/app/src/main/res"
    launch_bg = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<layer-list xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <item android:drawable="@android:color/black" />\n'
        "</layer-list>\n"
    )
    for folder in ("drawable", "drawable-v21"):
        path = res / folder / "launch_background.xml"
        if path.exists():
            write_if_changed(path, launch_bg)

    styles = (
        '<?xml version="1.0" encoding="utf-8"?>\n'
        "<resources>\n"
        '    <style name="LaunchTheme" parent="@android:style/Theme.Black.NoTitleBar">\n'
        '        <item name="android:windowBackground">@drawable/launch_background</item>\n'
        '        <item name="android:statusBarColor">@android:color/black</item>\n'
        '        <item name="android:navigationBarColor">@android:color/black</item>\n'
        "    </style>\n"
        '    <style name="NormalTheme" parent="@android:style/Theme.Black.NoTitleBar">\n'
        '        <item name="android:windowBackground">@android:color/black</item>\n'
        "    </style>\n"
        "</resources>\n"
    )
    for folder in ("values", "values-night"):
        path = res / folder / "styles.xml"
        if path.exists():
            write_if_changed(path, styles)

    icons = ROOT / "assets/branding/android"
    if icons.exists():
        for src in icons.glob("mipmap-*/ic_launcher.png"):
            dest = res / src.parent.name / "ic_launcher.png"
            if dest.parent.exists() and (not dest.exists() or dest.read_bytes() != src.read_bytes()):
                shutil.copyfile(src, dest)
                log(f"icon {dest.relative_to(ROOT)}")


# ------------------------------------------------------------------------- ios

def plist_set(text: str, key: str, value_xml: str) -> str:
    """Set <key>key</key><value/> inside the top-level dict."""
    pattern = re.compile(
        rf"(\s*<key>{re.escape(key)}</key>\s*)(<string>.*?</string>|<true/>|<false/>|<dict>.*?</dict>|<array>.*?</array>)",
        re.DOTALL,
    )
    if pattern.search(text):
        return pattern.sub(lambda m: m.group(1) + value_xml, text, count=1)
    idx = text.rfind("</dict>")
    return text[:idx] + f"\t<key>{key}</key>\n\t{value_xml}\n" + text[idx:]


def patch_ios() -> None:
    plist = ROOT / "ios/Runner/Info.plist"
    if not plist.exists():
        log("no Info.plist, skipping iOS")
        return
    text = plist.read_text(encoding="utf-8")
    text = plist_set(text, "CFBundleDisplayName", f"<string>{APP_NAME}</string>")
    text = plist_set(
        text,
        "NSAppTransportSecurity",
        "<dict>\n\t\t<key>NSAllowsArbitraryLoads</key>\n\t\t<true/>\n\t</dict>",
    )
    text = plist_set(text, "UIStatusBarHidden", "<false/>")
    write_if_changed(plist, text)

    storyboard = ROOT / "ios/Runner/Base.lproj/LaunchScreen.storyboard"
    if storyboard.exists():
        sb = storyboard.read_text(encoding="utf-8")
        sb_new = re.sub(
            r'<color key="backgroundColor"[^>]*/>',
            '<color key="backgroundColor" red="0" green="0" blue="0" alpha="1" colorSpace="custom" customColorSpace="sRGB"/>',
            sb,
        )
        write_if_changed(storyboard, sb_new)

    icons = ROOT / "assets/branding/ios/AppIcon.appiconset"
    dest_dir = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
    if icons.exists() and dest_dir.exists():
        for src in icons.glob("*.png"):
            dest = dest_dir / src.name
            if dest.exists() and dest.read_bytes() != src.read_bytes():
                shutil.copyfile(src, dest)
                log(f"icon {dest.relative_to(ROOT)}")


def main() -> int:
    patch_android()
    patch_ios()
    return 0


if __name__ == "__main__":
    sys.exit(main())
