#!/bin/bash
# Copyright (C) 2026 @benhuss360 | SPDX-License-Identifier: GPL-3.0-only
set -eu
cd "$(dirname "$0")"
app="${DOTDECK_APP:-../DotDeck Music.app}"
cache="$PWD/.build"
mkdir -p "$app/Contents/MacOS" "$cache"
flags=(-module-cache-path "$cache" -target "$(uname -m)-apple-macosx14.2" -O)
swiftc "${flags[@]}" Panel.swift Spectrum.swift Capture.swift ClearBars.swift Mixxx.swift Check.swift -o "$cache/Check"
"$cache/Check"
swiftc "${flags[@]}" Panel.swift Spectrum.swift Capture.swift Track.swift Display.swift ClearBars.swift Mixxx.swift DeckStrip.swift Music.swift -o "$app/Contents/MacOS/DotDeckMusic"
cp Info.plist "$app/Contents/"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
