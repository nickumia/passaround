#!/usr/bin/env bash
# Fills build/layer/python with the lambda's packages, from requirements.lock,
# for the Lambda runtime (Linux x86_64, Python 3.12). Run before terraform
# plan. Binary wheels only and hashes checked, so nothing is compiled and
# nothing unpinned gets in.
#   usage: api/build_layer.sh [out dir]   (default: build/layer next to api/)
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:-$here/../build/layer}
rm -rf "$out"
python3 -m pip install --quiet --disable-pip-version-check --no-compile --only-binary=:all: \
  --platform manylinux2014_x86_64 --implementation cp --python-version 3.12 \
  --target "$out/python" --no-deps --ignore-requires-python \
  --require-hashes -r "$here/requirements.lock"
echo "built $(du -sh "$out" | cut -f1) in $out"
