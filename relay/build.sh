#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Builds bin/open0-relay: universal (arm64 + x86_64), optimized, stripped, < 256 KiB, then signs it.
#
#   relay/build.sh             build and sign (Developer ID if configured, otherwise ad-hoc)
#   relay/build.sh --unsigned  build into relay/build/ only, ad-hoc signed, for comparing with the committed binary
#
# Signing settings come from the environment or from relay/.signing.local (gitignored, never committed):
#   OPEN0_SIGN_IDENTITY   a codesign identity name or SHA-1 hash, or
#   OPEN0_TEAM_ID         pick the "Developer ID Application" identity of this team from the keychain
#   OPEN0_NOTARY_PROFILE  a `xcrun notarytool store-credentials` profile; notarizes only when it is set
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
root="$(dirname "$here")"
limit=$((256 * 1024))
min_macos=14.0
unsigned=0
[[ "${1:-}" == "--unsigned" ]] && unsigned=1

[[ -f "$here/.signing.local" ]] && source "$here/.signing.local"

work="$here/build"
rm -rf "$work"
mkdir -p "$work"

# Relative paths only, so no home folder ends up in the binary.
cd "$here"
for arch in arm64 x86_64; do
    xcrun swiftc -O -wmo -swift-version 5 \
        -target "$arch-apple-macos$min_macos" \
        -module-name open0_relay \
        -Xlinker -dead_strip \
        -o "build/open0-relay-$arch" \
        Sources/open0-relay/main.swift
done
xcrun lipo -create -output build/open0-relay build/open0-relay-arm64 build/open0-relay-x86_64
xcrun strip -x -S build/open0-relay
out="$work/open0-relay"

if strings "$out" | grep -E '/Users/|/home/' >/dev/null; then
    echo "error: the binary contains a home folder path" >&2
    exit 1
fi

identity="${OPEN0_SIGN_IDENTITY:-}"
if [[ -z "$identity" && -n "${OPEN0_TEAM_ID:-}" && $unsigned == 0 ]]; then
    identity=$(security find-identity -v -p codesigning \
        | grep "Developer ID Application" | grep "(${OPEN0_TEAM_ID})" | head -1 | awk '{print $2}' || true)
    [[ -z "$identity" ]] && echo "note: no Developer ID Application identity for the team in the keychain"
fi

if [[ $unsigned == 1 || -z "$identity" ]]; then
    # Apple silicon runs nothing unsigned; an ad-hoc signature is the minimum.
    codesign --force --sign - --identifier dev.open0.relay "$out"
    signed="ad-hoc"
else
    codesign --force --sign "$identity" --identifier dev.open0.relay --options runtime --timestamp "$out" >/dev/null
    signed="Developer ID"
fi
codesign --verify --strict "$out"

size=$(stat -f %z "$out")
echo "open0-relay: $size bytes signed (limit $limit), $(xcrun lipo -archs "$out")"
if (( size >= limit )); then
    echo "error: open0-relay is $size bytes, the directory's limit is $limit" >&2
    exit 1
fi

if [[ $unsigned == 1 ]]; then
    echo "built $out ($signed)"
    exit 0
fi

if [[ "$signed" == "Developer ID" && -n "${OPEN0_NOTARY_PROFILE:-}" ]]; then
    zip="$work/open0-relay.zip"
    ditto -c -k "$out" "$zip"
    xcrun notarytool submit "$zip" --keychain-profile "$OPEN0_NOTARY_PROFILE" --wait
    signed="$signed, notarized"     # a bare Mach-O can't be stapled; Gatekeeper checks the ticket online
fi

mkdir -p "$root/bin"
cp "$out" "$root/bin/open0-relay"
xcrun swiftc --version 2>/dev/null | head -1 > "$root/bin/open0-relay.toolchain"
echo "wrote bin/open0-relay ($signed)"
