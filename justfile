set shell := ["bash", "-ceu"]

# Template preset and checks (true / false) template_example_project builds with
preset := 'debug'
strict := 'true'
asan := 'false'
ubsan := 'false'
tsan := 'false'
msan := 'false'
lsan := 'false'
tidy := 'false'

_checks := '-DPX_WARNINGS_AS_ERRORS=' + strict + ';-DPX_ENABLE_ASAN=' + asan + ';-DPX_ENABLE_UBSAN=' + ubsan + \
    ';-DPX_ENABLE_TSAN=' + tsan + ';-DPX_ENABLE_MSAN=' + msan + ';-DPX_ENABLE_LSAN=' + lsan + \
    ';-DPX_USE_CLANG_TIDY=' + tidy

_build := justfile_directory() / '.build' / 'tests'

[private]
default:
    @just --list

# Fixtures under tests/fixtures: all, or the named ones (e.g. template_example_project)
test *names:
    @cmake -S tests -B "{{ _build }}" -D PX_TEST_PRESET={{ preset }} -D "PX_TEST_CHECKS={{ _checks }}" > /dev/null
    @ctest --test-dir "{{ _build }}" -j 4 --output-on-failure {{ if names == "" { "" } else { '-R "^(' + replace(names, ' ', '|') + ')(_|$)"' } }}

# Real, popular libraries (all, or the named ones, <name>[@<version>]) added, installed
# and used from plain CMake: needs the network, takes minutes
test_real *names:
    @python3 tests/real_libs.py {{ names }}

# Template project fixtures (all, or the named ones) as copies of the template
# in .build/tests/<name>/, where px works (px test --tsan)
prepare *names:
    @cmake -D "OUT={{ _build }}" -D "NAMES={{ replace(names, ' ', ';') }}" -P tests/prepare.cmake

# Sets the version (framework and template), commits everything as v<version>,
# tags it and pushes both; CI releases it. CHANGELOG.md needs its section first.
# The version may already be set (a minor raised while being worked on): not tagged yet.
publish_tag version:
    #!/usr/bin/env bash
    set -eu
    v="{{ version }}"
    [[ "$v" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must be X.Y.Z, got '$v'" >&2; exit 1; }
    cur="$(sed -n 's/^set(PX_VERSION \(.*\))$/\1/p' framework/version.cmake)"
    # The current one too: a minor's work raises it first (its PX_VERSION gates
    # need it), and it's tagged once, below.
    [[ "$(printf '%s\n' "$cur" "$v" | sort -V | tail -1)" == "$v" ]] \
        || { echo "version $v is below the current $cur" >&2; exit 1; }
    grep -qx "## $v" CHANGELOG.md || { echo "CHANGELOG.md has no '## $v' section" >&2; exit 1; }
    ! git rev-parse -q --verify "refs/tags/v$v" >/dev/null || { echo "tag v$v already exists" >&2; exit 1; }
    # Not sed -i: its flag differs between GNU and BSD sed.
    set_var() {
        local tmp; tmp="$(mktemp)"
        sed "s/^set($2 .*)$/set($2 $v)/" "$1" > "$tmp" && cat "$tmp" > "$1"
        grep -qx "set($2 $v)" "$1" || { echo "no 'set($2 ...)' line in $1" >&2; exit 1; }
    }
    set_var framework/version.cmake PX_VERSION
    set_var template/cmake/px/px.cmake __px_version
    tmp="$(mktemp)"
    sed "s/^version = \".*\"$/version = \"$v\"/" pyproject.toml > "$tmp" && cat "$tmp" > pyproject.toml
    grep -qx "version = \"$v\"" pyproject.toml || { echo "no 'version = \"...\"' line in pyproject.toml" >&2; exit 1; }
    # New projects are written for this release.
    tmp="$(mktemp)"
    sed "s/^px_pre_project(PX_VERSION .*)$/px_pre_project(PX_VERSION ${v%.*})/" template/CMakeLists.txt > "$tmp" && cat "$tmp" > template/CMakeLists.txt
    grep -qx "px_pre_project(PX_VERSION ${v%.*})" template/CMakeLists.txt || { echo "no 'px_pre_project(PX_VERSION ...)' line in template/CMakeLists.txt" >&2; exit 1; }
    git add -A
    git commit --allow-empty -m "v$v"
    git tag -a "v$v" -m "px $v"
    git push --atomic origin HEAD "v$v"
