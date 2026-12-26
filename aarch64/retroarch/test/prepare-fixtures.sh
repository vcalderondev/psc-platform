#!/bin/sh
# Generate the owned fixtures and fetch the two redistributable third-party ones.
set -eu

HERE=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
OUT=${AARCH64_FIXTURE_DIR:-$HERE/out/fixtures}

python3 "$HERE/generate-fixtures.py" generate "$OUT"
python3 "$HERE/generate-fixtures.py" fetch "$OUT"
