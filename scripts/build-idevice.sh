#!/bin/bash
# Our own build of idevice:
# - the official one has jktcp 0.1.7, which freezes tunnels on large uploads
# - patches/jktcp.patch: closing a connection that still receives data left the device waiting, which blocked its log service
# - patches/idevice.patch: damaged log lines ended the whole app, and logs can be read without a tunnel
set -euo pipefail

version=v0.1.68
jktcp=0.1.8
jktcp_checksum=f67259b6408391e66f7d7fd3dbef41ef3bc65e1d67f4c8d5512f2e59835f7844
name=idevice-xcframework-$version-ryuksign-1
work=${1:?usage: build-idevice.sh <empty work folder>}
patches=$(cd "$(dirname "$0")/patches" && pwd)

command -v cargo >/dev/null || { echo "Install Rust first: https://rustup.rs"; exit 1; }
command -v just >/dev/null || { echo "Install just first: brew install just"; exit 1; }

git clone --depth 1 -b "$version" https://github.com/jkcoxson/idevice "$work/idevice"
git -C "$work/idevice" apply "$patches/idevice.patch"

curl -sSfL "https://static.crates.io/crates/jktcp/jktcp-$jktcp.crate" -o "$work/jktcp.crate"
echo "$jktcp_checksum  $work/jktcp.crate" | shasum -a 256 -c
tar xzf "$work/jktcp.crate" -C "$work"
patch -d "$work/jktcp-$jktcp" -p0 < "$patches/jktcp.patch"

cd "$work/idevice"
printf '\n[patch.crates-io]\njktcp = { path = "../jktcp-%s" }\n' "$jktcp" >> Cargo.toml
cargo update -p jktcp
just xcframework

zip="$work/$name.zip"
mv swift/bundle.zip "$zip"
echo "$zip"
echo "checksum: $(shasum -a 256 "$zip" | cut -d' ' -f1)"
