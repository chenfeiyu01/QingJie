#!/bin/sh
set -eu
src=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
app="${1:-$PWD/轻截.app}"
mkdir -p "$app/Contents/MacOS"
cp "$src/Info.plist" "$app/Contents/Info.plist"
xcrun clang -arch arm64 -arch x86_64 -Os -Wall -Wextra -Wno-unused-parameter -Werror -fobjc-arc -mmacosx-version-min=12.0 \
  "$src/main.m" "$src/ShortcutSettings.m" "$src/SelectionView.m" "$src/FrozenScreen.m" "$src/Markup.m" "$src/CLIPath.m" -framework UniformTypeIdentifiers -weak_framework ScreenCaptureKit -framework QuartzCore -framework Cocoa -framework Carbon -framework CoreGraphics -o "$app/Contents/MacOS/QingJie"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
