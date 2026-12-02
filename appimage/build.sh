#!/usr/bin/env bash
# appimage/build.sh: packs the Linux release export into
# build/release/Modern-Stunts-x86_64.AppImage; build.sh runs it
set -euo pipefail
cd "$(dirname "$0")/.."
RUNTIME=build/appimage-runtime-20251108
RUNTIME_SHA256=2fca8b443c92510f1483a883f60061ad09b46b978b2631c807cd873a47ec260d
APPDIR=build/appdir
[ -f "$RUNTIME" ] || curl -fsSL -o "$RUNTIME" \
	https://github.com/AppImage/type2-runtime/releases/download/20251108/runtime-x86_64
echo "$RUNTIME_SHA256  $RUNTIME" | sha256sum -c --quiet
mkdir -p "$APPDIR"
cp build/release/linux/{modern-stunts,libstunts_native.linux.x86_64.so,THIRD-PARTY-NOTICES.txt} \
	appimage/stunts.desktop "$APPDIR/"
cp game/icon.png "$APPDIR/stunts.png"
ln -sf stunts.png "$APPDIR/.DirIcon"
ln -sf modern-stunts "$APPDIR/AppRun"
podman run --rm -v "$PWD":/work:Z -w /work localhost/stunts-native \
	mksquashfs "$APPDIR" build/appdir.squashfs -root-owned -noappend -comp zstd -quiet -no-progress
cat "$RUNTIME" build/appdir.squashfs > build/release/Modern-Stunts-x86_64.AppImage
chmod +x build/release/Modern-Stunts-x86_64.AppImage
