#!/bin/sh
# Makes a px project in <name>/, or in the current dir, named after its dir,
# with new.cmake from the same px release:
#     mkdir hello && cd hello && curl -fsSL https://github.com/byBretema/px/releases/latest/download/new.sh | sh
# Options after `sh -s --` (`-h` lists them):
#     ... | sh -s -- [<name>] [-f|--force] [-t|--tag <version>] [--repo <url>]
# new.ps1 is the Windows twin: keep both in step.
# The release job pins the URL below to its own release.
set -eu

url=https://github.com/byBretema/px/releases/latest/download/new.cmake

usage() {
    cat <<'EOF'
px new project: [<name>] [options]
  <name>             made in <name>/, which also names it and its lib
                     namespace (default: the current dir, by its name)
  -f, --force        go on in a dir that isn't empty, replacing files named
                     like the template's
  -t, --tag <ver>    px release to start from: 0.2.0 or v0.2.0 (default:
                     this script's release)
  --repo <url>       px repo to fetch it from (default: the upstream one)
  -h, --help         this help
EOF
}

name=""
force=""
tag=""
repo=""
while [ $# -gt 0 ]; do
    case "$1" in
    -f | --force) force=ON ;;
    -t | --tag | --repo)
        [ $# -ge 2 ] || { echo "px: $1 needs a value" >&2; exit 1; }
        case "$1" in --repo) repo="$2" ;; *) tag="$2" ;; esac
        shift
        ;;
    -h | --help) usage; exit 0 ;;
    -*) echo "px: unknown option $1" >&2; usage >&2; exit 1 ;;
    *)
        [ -z "$name" ] || { echo "px: one name only, got '$name' and '$1'" >&2; exit 1; }
        name="$1"
        ;;
    esac
    shift
done
case "$tag" in [0-9]*) tag="v$tag" ;; esac

for tool in cmake git curl; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "px: $tool not found; px needs CMake 3.28+ and git (curl to fetch this)" >&2
        exit 1
    fi
done

if [ -n "$name" ]; then
    mkdir -p "$name"
    cd "$name"
fi

# new.cmake refuses a non-empty dir without FORCE; ask here, as CMake can't.
# Read from the terminal: stdin is this script, piped in.
if [ -z "$force" ] && [ -n "$(ls -A | grep -vx .git || true)" ]; then
    printf "px: %s isn't empty; files named like the template's will be replaced. Continue? [y/N] " "$PWD"
    if ! { read -r answer </dev/tty; } 2>/dev/null; then
        printf "\npx: no terminal to ask on; pass --force (... | sh -s -- --force)\n" >&2
        exit 1
    fi
    case "$answer" in
    [yY]*) force=ON ;;
    *)
        echo "px: aborted"
        exit 1
        ;;
    esac
fi

set --
[ -z "$force" ] || set -- "$@" -D FORCE=ON
[ -z "$tag" ] || set -- "$@" -D "PX_GIT_TAG=$tag"
[ -z "$repo" ] || set -- "$@" -D "PX_GIT_REPOSITORY=$repo"

script="$(mktemp)"
trap 'rm -f "$script"' EXIT
curl -fsSL "$url" -o "$script"
cmake "$@" -P "$script"
