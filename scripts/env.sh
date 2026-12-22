# From the repository root, run source scripts/env.sh
export MACOSX_DEPLOYMENT_TARGET=14.0
if [ -x "$PWD/.local/cargo/bin/rustc" ]; then
  export CARGO_HOME="$PWD/.local/cargo" RUSTUP_HOME="$PWD/.local/rustup"
  export PATH="$CARGO_HOME/bin:$PATH"
fi
export CARGO_NET_RETRY=4
