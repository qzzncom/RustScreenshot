#!/bin/bash
set -euo pipefail
output="$1"
shift
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" -O -whole-module-optimization -import-objc-header mac/Bridge.h mac/*.swift target/release/libjieping_desktop.a -framework AppKit -framework ScreenCaptureKit -framework Carbon -framework Security -framework IOKit -framework CoreText -framework CoreGraphics -framework QuartzCore -framework ImageIO -framework CoreVideo -framework Metal -framework MetalKit -framework CoreServices -framework UniformTypeIdentifiers -framework AVFoundation -framework CoreMedia -framework SystemConfiguration -framework Vision -framework ServiceManagement -framework Network -framework IOSurface -liconv -lz -lc++ "$@" -o "$output"
