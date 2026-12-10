#!/bin/sh
# Installs px, the command line (`px init <name>`, `px build`...), with uv,
# installing uv first if it's missing:
#     curl -fsSL https://github.com/byBretema/px/releases/latest/download/install.sh | sh
# Options after `sh -s --` (`-h` lists them): [-t|--tag <version>] [--repo <url>]
# install.ps1 is the Windows twin: keep both in step.
set -eu

# Set by the release job in the copy it publishes.
tag=""
repo=https://github.com/byBretema/px.git

usage() {
    cat <<'HELP'
px install: [options]
  -t, --tag <ver>    px release: 0.5.0 or v0.5.0 (default: this script's)
  --repo <url>       px repo to install it from (default: the upstream one)
  -h, --help         this help
HELP
}

while [ $# -gt 0 ]; do
    case "$1" in
    -t | --tag | --repo)
        [ $# -ge 2 ] || { echo "px: $1 needs a value" >&2; exit 1; }
        case "$1" in --repo) repo="$2" ;; *) tag="$2" ;; esac
        shift
        ;;
    -h | --help) usage; exit 0 ;;
    *) echo "px: unknown argument $1" >&2; usage >&2; exit 1 ;;
    esac
    shift
done
case "$tag" in [0-9]*) tag="v$tag" ;; esac
[ -n "$tag" ] || { echo "px: no release to install: pass -t <version>" >&2; exit 1; }

for tool in cmake git; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "px: $tool not found; px needs CMake 3.28+ and git" >&2
        exit 1
    fi
done

if command -v uv >/dev/null 2>&1; then
    uv=uv
else
    echo "px: installing uv (https://docs.astral.sh/uv/)"
    curl -fsSL https://astral.sh/uv/install.sh | sh
    uv="${XDG_BIN_HOME:-$HOME/.local/bin}/uv"
fi

"$uv" tool install --force "git+$repo@$tag"

if command -v px >/dev/null 2>&1; then
    echo "px: installed. Next: px init <name>"
else
    echo "px: installed, but $("$uv" tool dir --bin) isn't on PATH: run \`$uv tool update-shell\` and open a new shell"
fi
