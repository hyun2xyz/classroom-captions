#!/bin/bash
set -euo pipefail

usage() {
    printf 'Usage: %s [--hy-mt2]\n' "${0##*/}"
    printf 'Install Classroom Captions and its offline engine. Add --hy-mt2 for optional final-caption translation.\n'
}

hy_mt2=false
case "${1:-}" in
    '') ;;
    --hy-mt2) hy_mt2=true ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
esac
if [[ "$#" -gt 1 ]]; then
    usage >&2
    exit 2
fi

if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
    printf 'Use an Apple Silicon Mac and a terminal running natively in arm64 mode.\n' >&2
    exit 1
fi

macos_version="$(sw_vers -productVersion)"
if [[ "${macos_version%%.*}" -lt 15 ]]; then
    printf 'Classroom Captions requires macOS 15 or later.\n' >&2
    exit 1
fi

sdk_version="$(xcrun --sdk macosx --show-sdk-version 2>/dev/null || true)"
if [[ -z "$sdk_version" ]] || ! xcrun --find swiftc >/dev/null 2>&1; then
    printf 'Install the Xcode Command Line Tools with xcode-select --install, then run this script again.\n' >&2
    exit 1
fi
if [[ "${sdk_version%%.*}" -lt 15 ]]; then
    printf 'Update Xcode or its Command Line Tools to get the macOS 15 SDK or later, then run this script again.\n' >&2
    exit 1
fi

root="$(cd "$(dirname "$0")/.." && pwd)"
runtime="$HOME/Library/Application Support/Classroom Captions"
export CAPTIONS_RUNTIME="$runtime"

install_uv() (
    local bin="$1" scratch archive
    local release='https://github.com/astral-sh/uv/releases/download/0.13.10'
    local digest='e419bf07533bdbf48795fc793601c834dd79db57a8c49ce8e25cfe3a8639958d'
    mkdir -p "$bin"
    scratch="$(mktemp -d "$bin/uv.XXXXXX")"
    trap 'rm -rf "$scratch"' EXIT
    archive="$scratch/uv.tar.gz"
    printf 'Downloading uv for the local Python environment…\n'
    curl --fail --location --retry 3 --silent --show-error \
        "$release/uv-aarch64-apple-darwin.tar.gz" -o "$archive"
    printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c --status
    tar -xzf "$archive" -C "$scratch" uv-aarch64-apple-darwin/uv
    mv -f "$scratch/uv-aarch64-apple-darwin/uv" "$bin/uv"
)

if ! command -v uv >/dev/null 2>&1; then
    if [[ ! -x "$runtime/bin/uv" ]]; then
        install_uv "$runtime/bin"
    fi
    export PATH="$runtime/bin:$PATH"
fi

"$root/scripts/setup-engine.sh"
if "$hy_mt2"; then
    "$root/scripts/setup-engine.sh" --hy-mt2
fi
CAPTIONS_SIGN_IDENTITY="${CAPTIONS_SIGN_IDENTITY:--}" "$root/scripts/build-app.sh" --install
