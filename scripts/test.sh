#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
python3 tests/localization.py
cargo test --locked --release --workspace
cargo build --locked --release -p jieping-desktop
bash scripts/compile.sh target/integration -D TESTING tests/Integration.swift
target/integration --jp-selftest "$PWD/target/qa"
bash crates/desktop/tests/offscreen.sh
