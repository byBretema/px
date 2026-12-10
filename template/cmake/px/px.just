# px's recipes, imported by the project's justfile. Owned by px: `just
# upgrade` replaces cmake/px/, so add recipes to the justfile instead.
set shell := ["bash", "-ceu"]
# Environment from .env, if any (e.g. PX_DIR, CC, CXX): git ignores it.
set dotenv-load

# --- Options ---

# Defaults to the last configured preset (see _active).
preset := `p="$(sed -n 1p .build/active_preset 2>/dev/null || true)"; echo "${p:-debug}"`
config_flags := '' # --fresh

# Checks: true / false. Given ones reconfigure; the build dir's cache keeps
# them (as with cmake -D) until set again. CMake rejects bad combinations.
strict := '' # warnings as errors
asan := ''
ubsan := ''
tsan := ''
msan := '' # Clang only
lsan := ''
hardening := '' # on by default
stl_assertions := '' # beyond Debug
tidy := '' # clang-tidy while building (.clang-tidy)

build_flags := '' # --clean-first
cores_percent := '80'

# --- Functions ---

_print_list title items:
    @if [[ -n "{{ items }}" ]]; then echo "{{ title }}:"; echo "    {{ replace(items, "\n", "\n    ") }}"; echo; fi

_num_of_jobs:
    @cores="$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)"; \
    echo $(( (cores * {{ cores_percent }} + 99) / 100 ))

# px's framework dir: PX_DIR, else the one the last configure loaded
# (configuring first if needed: px may still have to be fetched).
_px:
    #!/usr/bin/env bash
    set -eu
    if [[ -n "${PX_DIR:-}" ]]; then echo "$PX_DIR"; exit; fi
    just preset="{{ preset }}" _config >&2
    sed -n 3p "{{ _active }}"

# --- Auto vars ---

_root := justfile_directory()

_build_dir := _root / '.build'
_active := _build_dir / 'active_preset'
_cache_dir := _root / '.cache'
_deps_dir := _root / '.deps'

_checks := \
    (if strict != '' { '-D PX_WARNINGS_AS_ERRORS=' + strict + ' ' } else { '' }) + \
    (if asan != '' { '-D PX_ENABLE_ASAN=' + asan + ' ' } else { '' }) + \
    (if ubsan != '' { '-D PX_ENABLE_UBSAN=' + ubsan + ' ' } else { '' }) + \
    (if tsan != '' { '-D PX_ENABLE_TSAN=' + tsan + ' ' } else { '' }) + \
    (if msan != '' { '-D PX_ENABLE_MSAN=' + msan + ' ' } else { '' }) + \
    (if lsan != '' { '-D PX_ENABLE_LSAN=' + lsan + ' ' } else { '' }) + \
    (if hardening != '' { '-D PX_ENABLE_HARDENING=' + hardening + ' ' } else { '' }) + \
    (if stl_assertions != '' { '-D PX_ENABLE_STL_ASSERTIONS=' + stl_assertions + ' ' } else { '' }) + \
    (if tidy != '' { '-D PX_USE_CLANG_TIDY=' + tidy + ' ' } else { '' })

_exes := `shopt -s nullglob; for d in projects/*/; do grep -qs 'px_make_exe(' "$d/CMakeLists.txt" && basename "$d"; done; true`
_libs := `shopt -s nullglob; for d in projects/*/; do grep -qs 'px_make_lib(' "$d/CMakeLists.txt" && basename "$d"; done; true`
_tests := `   shopt -s nullglob; for d in tests/*/;    do [ -f "$d/CMakeLists.txt" ] && basename "$d"; done`

# --- Env ---

export NINJA_STATUS := "[%p] "

# --- List ---

# Projects, tests, checks and recipes; `list all` adds presets
list what="":
    @echo
    @just _list_{{ what }}
    @just -l -u

_list_:
    @just _print_list "Executables (just run <name>)" "{{ _exes }}"
    @just _print_list "Libraries" "{{ _libs }}"
    @just _print_list "Available tests" "{{ _tests }}"
    @echo "Checks (e.g. just asan=true ubsan=true build; =false turns one off):"
    @echo "    strict asan ubsan tsan msan lsan hardening stl_assertions tidy"
    @echo

_list_all:
    @just _list_
    @echo "Available presets (* active):"
    @cd "{{ _root }}" && cmake --list-presets 2>/dev/null | awk -F'"' '/^[[:space:]]+"/ {print $2}' | while read -r p; do [ "$p" = "{{ preset }}" ] && echo "  * $p" || echo "    $p"; done
    @echo

# --- Config ---

# Always configures (e.g. after editing CMakePresets.json)
config: (_config "always")

# Configures only on first use, preset switch, config_flags or checks;
# otherwise `cmake --build` re-runs CMake by itself when CMake files change.
[private]
_config when="needed":
    #!/usr/bin/env bash
    set -eu
    active="$(sed -n 1p "{{ _active }}" 2>/dev/null || true)"
    dir="$(sed -n 2p "{{ _active }}" 2>/dev/null || true)"
    if [[ "{{ when }}" == "needed" && "{{ preset }}" == "$active" && -f "$dir/CMakeCache.txt" \
          && -z "{{ config_flags }}{{ _checks }}" ]]; then
        exit 0
    fi
    echo
    echo "- - - - - - - - - - - - - - - - - [ CONFIG ] - - - - - - - - - - - - - - - - -"
    cmake -S "{{ _root }}" --preset {{ preset }} {{ _checks }} {{ config_flags }}

# --- Per target ---

# Builds the given targets, or all
[no-exit-message]
build *targets: _config
    #!/usr/bin/env bash
    set -eu;
    echo
    echo "- - - - - - - - - - - - - - - - - [ BUILD ] - - - - - - - - - - - - - - - - -"
    echo

    # ${a[@]+...}: an empty array is unbound under set -u in bash 3.2 (macOS).
    cmake_args=()
    [[ -n "{{ build_flags }}" ]] && cmake_args+=({{ build_flags }})
    [[ -n "{{ targets }}"     ]] && cmake_args+=(--target {{ targets }})
    cmake --build --preset {{ preset }} -j "$(just _num_of_jobs)" ${cmake_args[@]+"${cmake_args[@]}"}

# Builds and runs an executable with args
[no-exit-message]
run target *args: (build target)
    #!/usr/bin/env bash
    set -eu;
    echo
    echo "- - - - - - - - - - - - - - - - - [ RUN ] - - - - - - - - - - - - - - - - - -"
    echo
    # Path written by CMake (px_make_exe/px_make_test).
    bin="$(cat "$(sed -n 2p "{{ _active }}")/exe/{{ target }}" 2>/dev/null || true)"
    if [[ -z "$bin" ]]; then
        echo "no executable found for target '{{ target }}'"
        exit 1
    fi
    "$bin" {{ args }}

# Builds and runs the given tests, or all
test *tests: (build tests)
    #!/usr/bin/env bash
    set -euo pipefail; echo
    regex=""
    if [[ -n "{{ tests }}" ]]; then
        regex="^({{ replace(tests, ' ', '|') }})$"
    fi
    args=(--preset {{ preset }})
    if [[ -n "$regex" ]]; then
        args+=(-R "$regex")
    fi
    ctest "${args[@]}" | grep -v "^    Start"

# Coverage of projects/ by the tests: summary + HTML report
[no-exit-message]
coverage:
    #!/usr/bin/env bash
    set -eu
    # Its own Debug build dir (checks apply), the active preset's left as it
    # is; report in .build/coverage/coverage/html/.
    dir="{{ _build_dir }}/coverage"
    cmake -S "{{ _root }}" --preset debug -B "$dir" -D PX_ACTIVE_PRESET= -D PX_ENABLE_COVERAGE=ON {{ _checks }} {{ config_flags }}
    cmake --build "$dir" -j "$(just _num_of_jobs)" --target coverage

# Install tree into the preset's installDir (.install/<preset>/)
install: (build "install")

# CPack archive of the install tree (<build>/packages/)
package: (build "package")

# --- Cleanup ---

# Removes build outputs: build (default), deps or all
clean what="build":
    @just _clean_{{ what }}

_clean_build:
    @rm -rf "{{ _build_dir }}"
    @rm -rf "{{ _root }}/.install"
    @rm -rf "{{ _cache_dir }}"
    @rm -f "{{ _root }}/compile_commands.json"

_clean_deps:
    @rm -rf "{{ _deps_dir }}"

_clean_all:
    @just _clean_build
    @just _clean_deps

# --- Upgrade ---

# Updates cmake/px/ to a px release: the latest of this major, or the given one
upgrade version="":
    @cmake -D "VERSION={{ version }}" -P "$(just _px)/utils/upgrade.cmake"

# --- Format ---

# clang-format over projects/ and tests/
format:
    @cmake -P "$(just _px)/utils/format.cmake"

# Fails on unformatted files (what CI runs)
format_check:
    @cmake -D CHECK=ON -P "$(just _px)/utils/format.cmake"

# --- Crashes ---

# The target's last crash as the OS recorded it: cause and stack
crash target:
    @cmake -D "NAME={{ target }}" -P "$(just _px)/utils/crash.cmake"

# The target's last crash in a debugger (Linux, Windows with dumps on)
crash_debug target:
    @cmake -D "NAME={{ target }}" -D MODE=debug -P "$(just _px)/utils/crash.cmake"

# Windows: WER full dumps of the target, on / off (admin shell)
crash_dumps target state="on":
    @cmake -D "NAME={{ target }}" -D MODE=dumps -D "STATE={{ state }}" -P "$(just _px)/utils/crash.cmake"

# --- Scaffolding ---

# New executable in projects/<name>/
add_exe name:
    @cmake -D "NAME={{ name }}" -D TYPE=EXE -P "$(just _px)/utils/new_target.cmake"

# New lib in projects/<name>/: SHARED, STATIC or HEADER_ONLY
add_lib name type="SHARED":
    @cmake -D "NAME={{ name }}" -D "TYPE={{ type }}" -P "$(just _px)/utils/new_target.cmake"
