#!/bin/sh
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
output="$root/out/mainline"
builder=psc-mainline-fit:bookworm
mkdir -p "$output/fit"

docker build -q -f "$here/Dockerfile.fit" -t "$builder" "$here"
docker run --rm \
    --mount "type=bind,src=$here,dst=/recipe,readonly" \
    --mount "type=bind,src=$output/artifacts,dst=/artifacts,readonly" \
    --mount "type=bind,src=$output/fit,dst=/fit" \
    "$builder" sh -ec '
        cd /tmp
        cp /recipe/rockman-diagnostic.its /artifacts/mt8167-sony-rockman.dtb /artifacts/diagnostic.cpio .
        lz4 -l -9 -q /artifacts/Image Image.lz4
        python3 -c "import os,struct; open(\"Image.lz4\", \"ab\").write(struct.pack(\"<I\", os.path.getsize(\"/artifacts/Image\")))"
        mkimage -f rockman-diagnostic.its rockman-7.3.9-diagnostic.itb > /tmp/fit-info.txt
        python3 /recipe/verify-fit.py /artifacts rockman-7.3.9-diagnostic.itb
        install -m 644 rockman-7.3.9-diagnostic.itb /fit/
    '
