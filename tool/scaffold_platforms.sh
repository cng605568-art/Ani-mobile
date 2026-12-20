#!/usr/bin/env bash
# Generate any missing Android/iOS platform files from the pinned Flutter
# version's templates, then apply the app's customisations on top.
# Safe to run repeatedly; existing files are never overwritten by `create`.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ ! -d android ] || [ ! -d ios ]; then
  flutter create \
    --no-pub \
    --project-name ani_mobile \
    --org com.cng605568 \
    --platforms=android,ios \
    --description "Ani: ani-cli inspired anime player" \
    .
fi

python3 tool/patch_platforms.py
