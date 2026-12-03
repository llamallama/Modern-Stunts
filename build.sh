#!/usr/bin/env bash
# [RELEASE=1] ./build.sh [Linux|Windows|macOS|PortMaster ...]: debug exports
# in build/, release ones in build/release/ (docs/tools.md)
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=localhost/stunts-godot
# the player's folders, shipped empty beside the game with export/README.TXT
FOLDERS=(stunts roms music/menus music/radio plugins)
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Linux)

mkdir -p build/{linux,windows,macos,portmaster/modernstunts} \
	build/release/{linux,windows,macos,portmaster/modernstunts}
podman build -q -t "$IMAGE" export >/dev/null

# rcodesign finds the API key by its ID in ~/.appstoreconnect/private_keys
sign_macos() {
	local key id
	key=$(basename "$MACOS_SIGNING"/AuthKey_*.p8)
	id=${key#AuthKey_} && id=${id%.p8}
	podman run --rm -v "$PWD":/work:Z -w /work \
		-v "$MACOS_SIGNING/developer_id.p12:/signing/developer_id.p12:ro,Z" \
		-v "$MACOS_SIGNING/p12-password.txt:/signing/p12-password.txt:ro,Z" \
		-v "$MACOS_SIGNING/$key:/root/.appstoreconnect/private_keys/$key:ro,Z" \
		-e APPLE_API_ISSUER -e APPLE_API_KEY_ID="$id" \
		"$IMAGE" export/sign_macos.sh build/release/macos/stunts-macos.zip
}

# Godot's zip holds the bare .app; this puts it in Modern Stunts/ with FOLDERS
# and the two text files
pack_macos() {
	podman run --rm -v "$PWD":/work:Z -w /work/build/release/macos "$IMAGE" sh -c '
		set -eu
		dir=$(mktemp -d)
		unzip -q stunts-macos.zip -d "$dir/Modern Stunts"
		cp README.TXT THIRD-PARTY-NOTICES.txt "$dir/Modern Stunts/"
		(cd "$dir/Modern Stunts" && mkdir -p "$@")
		out=$(pwd)
		rm -f stunts-macos.new.zip
		(cd "$dir" && zip -qry "$out/stunts-macos.new.zip" "Modern Stunts")
		mv "$out/stunts-macos.new.zip" "$out/stunts-macos.zip"' sh "${FOLDERS[@]}"
}

# the AppImage is one file; this packs it in Modern Stunts/ with FOLDERS and
# the two text files
pack_appimage() {
	podman run --rm -v "$PWD":/work:Z -w /work "$IMAGE" sh -c '
		set -eu
		dir=$(mktemp -d)
		mkdir "$dir/Modern Stunts"
		cp build/release/Modern-Stunts-x86_64.AppImage THIRD-PARTY-NOTICES.txt export/README.TXT "$dir/Modern Stunts/"
		(cd "$dir/Modern Stunts" && mkdir -p "$@")
		tar -czf build/release/stunts-appimage.tar.gz -C "$dir" "Modern Stunts"' sh "${FOLDERS[@]}"
}

# the PortMaster port, debug builds too: its launcher and port.json beside
# modernstunts/, which holds the game, FOLDERS and the two text files
pack_portmaster() {
	cp "portmaster/Modern Stunts.sh" portmaster/port.json "$1/"
	cp THIRD-PARTY-NOTICES.txt export/README.TXT "$1/modernstunts/"
	(cd "$1/modernstunts" && mkdir -p "${FOLDERS[@]}")
}

for p in "${presets[@]}"; do
	case $p in
		PortMaster) native/build.sh linux-arm64 ;;
		*) native/build.sh "${p,,}" ;;
	esac
	if [ -n "${RELEASE:-}" ]; then
		case $p in
			Windows) out=../build/release/windows/modern-stunts.exe ;;
			macOS) out=../build/release/macos/stunts-macos.zip ;;
			PortMaster) out=../build/release/portmaster/modernstunts/modernstunts.aarch64 ;;
			*) out=../build/release/linux/modern-stunts ;;
		esac
		cmd="--export-release '$p' $out"
	else
		cmd="--export-debug '$p'"
	fi
	podman run --rm -v "$PWD":/work:Z -w /work/game "$IMAGE" \
		sh -c "godot --headless --import >/dev/null 2>&1; godot --headless $cmd"
	if [ "$p" = PortMaster ]; then
		pack_portmaster "build/${RELEASE:+release/}portmaster"
	elif [ -n "${RELEASE:-}" ]; then
		cp THIRD-PARTY-NOTICES.txt export/README.TXT "build/release/${p,,}/"
		if [ "$p" = Linux ]; then appimage/build.sh; pack_appimage; fi
		if [ "$p" = macOS ] && [ -n "${MACOS_SIGNING:-}" ]; then sign_macos; fi
		if [ "$p" = macOS ]; then pack_macos; else (cd "build/release/${p,,}" && mkdir -p "${FOLDERS[@]}"); fi
	fi
done
