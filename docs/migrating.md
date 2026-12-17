# Migrating a project

Moving an existing CMake (or vcpkg, qmake) project to px. Most of the work is
in the layout and in what the old build did implicitly. The configure log
names most pitfalls: read its warnings after each step.

## Layout

- `px init <name>` in a new directory, or `px init --force` in the old one
  (`--name <name>` when the directory's name isn't the project's): its own
  files are kept and listed, for merging the template's in by hand.
- One target per directory under `projects/`, one test per directory under
  `tests/` (`px new <name> --test` makes one). Nested test trees flatten into names
  (`tests/core/math/geo.cpp` becomes `tests/core_math_geo/`). A
  `CMakeLists.txt` inside a target's tree (a standalone tool in a docs
  folder) stops configure: move it out, make it a test, or `EXCLUDE` its
  directory.
- Sources are globbed, so files the old lists left out are compiled now:
  dead code, another platform's files, a stale copy of a file kept under
  another folder. `px migrate-check <old build>/compile_commands.json`
  (after `px build`) pairs each source with the old build's, by the longest
  matching path tail, so moved directories still pair, and lists the rest:
  a second file of a name the old build compiled once (the stale copy),
  and old sources gone (not moved, or an `EXCLUDE` too many). `EXCLUDE`
  what the old build didn't compile.
- Source paths baked into the code break silently: they compile, then fail
  at run time. Grep for them: defines holding the source dir, asset lists,
  hot-reload watchers, and `../` includes reaching another target's
  directory.

## Includes and names

- Library headers are included as `"<project>/<lib>/<path>"`. Until the
  includes move, `LEGACY_INCLUDES` (or `LEGACY_INCLUDES **`, every directory
  holding a header) keeps `"<path>"` working; configure warns, naming the
  libraries.
- A library's file is `lib<project>_<name>`. A plugin nothing links
  (loaded with `QPluginLoader`, `dlopen`) is a `MODULE`, named `<name>` and
  built next to the exes. Other code loading a lib by name (deploy scripts,
  a licence check) needs
  `set_target_properties(${PX_TARGET} PROPERTIES OUTPUT_NAME <name>)` after
  its `px_make_lib`.

Two warnings stay on every configure until the code is fixed, on purpose:
they mark migration debt, and nothing silences them. `LEGACY_INCLUDES`
goes once the includes are `"<project>/<lib>/<path>"`; a header-only lib
with `Q_OBJECT` once it is SHARED (meanwhile one consumer can list its
headers: [Targets](targets.md)).

## Dependencies

- Each fetched dep is one `px_import_dependency` in `cmake/deps.cmake`. A
  vcpkg overlay port's patches apply unchanged as `PATCH`; a dep without
  CMake gets one from a `.cmake` `PATCH` ([Dependencies](dependencies.md)).
- System libraries (Qt, Boost, OpenSSL): `find_package()` there. Qt
  specifics: [Targets](targets.md#qt).
- Binary-only SDKs: `px_import_prebuilt`. Files loaded at run time that
  nothing links (Qt's OpenSSL, plugins, data): `px_runtime_files`.
- Tools a dep's build needs (nasm): `find_program(... REQUIRED)` before its
  import, or the build fails deep inside the dep.

## Install

The old install rules (or none) don't carry over: px installs every target
but `NO_INSTALL` ones, and leaves out on its own a lib that only NO_INSTALL
targets link, so an internal tool's helper libs vanish with it. Check the
configure log's `Export` section after the first configure: it lists what is
installed and what isn't, and why. A lib meant for other projects whose only
user here is a NO_INSTALL tool or benchmark needs `INSTALL`. Details:
[What is installed](install.md#what-is-installed).

## Defaults that change behaviour

- Symbols are hidden: code without export macros on everything other libs
  use links on Linux only after
  `set(CMAKE_CXX_VISIBILITY_PRESET default)` and
  `set(CMAKE_VISIBILITY_INLINES_HIDDEN OFF)` after `px_post_project()`
  ([Targets](targets.md)).
- Warnings are px's strict set. For code being brought up to it,
  `set(PX_WARNINGS baseline)` before `px_post_project()` makes `baseline`
  the project's default; `px build --warnings strict` still checks against
  the full set.
- LTO is on in Release: it can find ODR bugs the old build never showed
  (`-Wodr`). `LTO OFF` turns it off for one target.
- C++23 unless `PX_CXX_STANDARD` says otherwise.

## Output layout is behaviour

Exes and DLLs land in `<build>/bin`, libs in `<build>/lib`: a flat `bin/`,
as installed. An app that changes what it does by what sits next to it (a
launcher, a licensing tool, plugins) behaves as installed from the first
run. Keep such targets apart with
`set_target_properties(<target> PROPERTIES RUNTIME_OUTPUT_DIRECTORY ...)`.

## Build dirs

One build dir per preset (`.build/debug`), so switching Qt version or
compiler in it is a `--fresh` rebuild. A `CMakeUserPresets.json` entry per
kit, inheriting `debug`, keeps one dir each, as an IDE's per-kit dirs do
([Configuration](configuration.md)). IDEs that open `CMakePresets.json`
(Qt Creator, VS Code, CLion) share these dirs with `px`.
