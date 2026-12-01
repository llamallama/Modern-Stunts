#!/bin/sh
# export/sign_macos.sh ZIP, in the image: signs the app in Godot's macOS zip
# with the Developer ID in /signing, notarizes it and staples the ticket
set -eu
zip=$(realpath "$1")
dir=$(mktemp -d)
unzip -q "$zip" -d "$dir"
app="$dir/Modern Stunts.app"
rcodesign sign --for-notarization --p12-file /signing/developer_id.p12 \
	--p12-password-file /signing/p12-password.txt "$app"
# rcodesign stops waiting after 10 minutes, and Apple took longer than that
rcodesign notary-submit --api-issuer "$APPLE_API_ISSUER" \
	--api-key "$APPLE_API_KEY_ID" --max-wait-seconds 7200 --staple "$app"
rm "$zip"
cd "$dir" && zip -qry "$zip" "Modern Stunts.app"
