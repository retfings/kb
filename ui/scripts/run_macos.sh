#!/usr/bin/env sh
set -eu
UI="$(cd "$(dirname "$0")/.." && pwd)"
REPO="$(cd "$UI/.." && pwd)"
cd "$UI"

if [ ! -f "$REPO/_build/native/release/build/cmd/main/main" ]; then
  echo "Building kb CLI (release)..."
  (cd "$REPO" && moon build --release)
fi

moon update
moon build macos_skia --target native

EXE_DIR="_build/native/debug/build/macos_skia"
ICU="$(find .mooncakes/wzzc-dev/moui_skia -name icudtl.dat -print -quit 2>/dev/null || true)"
if [ -n "$ICU" ]; then
  cp "$ICU" "$EXE_DIR/icudtl.dat"
fi

exec "$EXE_DIR/macos_skia"
