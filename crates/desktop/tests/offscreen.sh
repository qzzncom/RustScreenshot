#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
source scripts/env.sh
cargo build --locked -p jieping-desktop --release
mkdir -p target/console-test
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
  -import-objc-header mac/Shell.h crates/desktop/tests/offscreen.swift \
  target/release/libjieping_desktop.a -framework Carbon -framework CoreGraphics \
  -framework IOKit -framework Network -framework CoreText -framework ImageIO \
  -framework IOSurface -framework AppKit -framework QuartzCore -framework Foundation \
  -framework CoreFoundation -lobjc -liconv -o target/console-test/verify
target/console-test/verify
target/console-test/verify dark
