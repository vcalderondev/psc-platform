#!/bin/sh
set -eu

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$here/../.." && pwd)
version=7.3.9
digest=0b4e36affa68dcfe85fee4575e1760060fbf5d47b1794d63f9509c1a5dcc34ae
output="$root/out/mainline"
archive="linux-$version.tar.xz"
builder=psc-mainline-build:bookworm
mkdir -p "$output/cache" "$output/artifacts"

verify_archive() {
    printf '%s  %s\n' "$digest" "$1" | shasum -a 256 -c -
}

if [ ! -f "$output/cache/$archive" ]; then
    download=$(mktemp "$output/cache/$archive.XXXXXX")
    trap 'rm -f "$download"' EXIT
    curl -fsSL --retry 3 "https://cdn.kernel.org/pub/linux/kernel/v7.x/$archive" -o "$download"
    verify_archive "$download"
    mv "$download" "$output/cache/$archive"
fi
verify_archive "$output/cache/$archive"

docker build -q --platform linux/arm64 -t "$builder" "$here"
docker run --rm --platform linux/arm64 \
    --mount "type=bind,src=$here,dst=/recipe,readonly" \
    --mount "type=bind,src=$output/cache,dst=/cache,readonly" \
    --mount "type=bind,src=$output/artifacts,dst=/artifacts" \
    -e "JOBS=${JOBS:-4}" "$builder" sh /recipe/build-in-container.sh "$version"
(cd "$output/artifacts" && shasum -a 256 Image mt8167-sony-rockman.dtb diagnostic.cpio .config > SHA256SUMS)
