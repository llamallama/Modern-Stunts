#!/usr/bin/env bash
# [RELEASE=1] ./build.sh [Linux|macOS ...]: debug exports in build/,
# release ones in build/release/ (docs/tools.md)
set -euo pipefail
cd "$(dirname "$0")"

IMAGE=localhost/stunts-godot
presets=("$@")
[ ${#presets[@]} -eq 0 ] && presets=(Linux)

mkdir -p build/{linux,windows,macos} build/release/{linux,windows,macos}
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

for p in "${presets[@]}"; do
	native/build.sh "${p,,}"
	if [ -n "${RELEASE:-}" ]; then
		case $p in
			Windows) out=../build/release/windows/stunts.exe ;;
			macOS) out=../build/release/macos/stunts-macos.zip ;;
			*) out=../build/release/linux/stunts ;;
		esac
		cmd="--export-release '$p' $out"
	else
		cmd="--export-debug '$p'"
	fi
	podman run --rm -v "$PWD":/work:Z -w /work/game "$IMAGE" \
		sh -c "godot --headless --import >/dev/null 2>&1; godot --headless $cmd"
	if [ -n "${RELEASE:-}" ]; then
		cp THIRD-PARTY-NOTICES.txt "build/release/${p,,}/"
		if [ "$p" = Linux ]; then appimage/build.sh; fi
		if [ "$p" = macOS ] && [ -n "${MACOS_SIGNING:-}" ]; then sign_macos; fi
	fi
done
