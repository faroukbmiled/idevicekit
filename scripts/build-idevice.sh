#!/bin/bash
# The official v0.1.68 build has jktcp 0.1.7, which freezes tunnels on large uploads
set -euo pipefail

version=v0.1.68
jktcp=0.1.8
work=${1:?usage: build-idevice.sh <work folder>}

command -v cargo >/dev/null || { echo "Install Rust first: https://rustup.rs"; exit 1; }
command -v just >/dev/null || { echo "Install just first: brew install just"; exit 1; }

[ -d "$work/idevice" ] || git clone --depth 1 -b "$version" https://github.com/jkcoxson/idevice "$work/idevice"
cd "$work/idevice"
cargo update -p jktcp --precise "$jktcp"
just xcframework

zip="$work/idevice-xcframework-$version-jktcp-$jktcp.zip"
mv swift/bundle.zip "$zip"
echo "$zip"
echo "checksum: $(shasum -a 256 "$zip" | cut -d' ' -f1)"
