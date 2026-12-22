# Migrating a project

Moving an existing CMake (or vcpkg, qmake) project to px. Most of the work is
in the layout and in what the old build did implicitly. The configure log
names most pitfalls: read its warnings after each step.

## A target at a time

A large build doesn't have to move at once. `px_add_legacy(<dir>)` adds a dir
of plain CMake (`add_library`, `add_executable`, its own include dirs) as it
is, next to px targets:

```cmake
# projects/CMakeLists.txt
px_add_legacy(old)          # projects/old/CMakeLists.txt, unchanged
add_subdirectory(app)       # px_make_exe(app DEPS myproj::oldcore)
```

- Its targets get px's toolchain (compiler, ccache, the linker, PIC, output
  dirs) and can link px deps (`fmt::fmt` links px's wrapper of it) and px
  libs. Each lib gets the alias `<project>::<name>`, so px targets link it as
  they will once it is converted.
- Its `add_test()`s run with the project's (`px test`, ctest).
- They get none of px's warnings, sanitizers, hardening, visibility, C++
  standard or header layout: what px guarantees (and its checks catch) holds
  for px targets only.
- `INSTALL`: its exes and libs join `px_setup_export`'s install rules and
  package (else none is installed, and an installed px target linking one
  stops configure). Their interfaces must not point into the tree: include
  dirs as `$<BUILD_INTERFACE:...>` and `$<INSTALL_INTERFACE:include>`, headers
  installed by the dir (`install(DIRECTORY include/ DESTINATION include)`),
  no `install(TARGETS)` of its own; configure stops otherwise, saying so.
- `WRITES_SOURCES`: its configure writes into the source tree
  (`configure_file` next to its sources), which px forbids elsewhere: allowed
  for that dir, warned every configure.
- Top-level project only: a project still holding legacy dirs can't be
  nested in another.

Every configure says what is left, in full: `Legacy -> 2 dirs, 9 targets
outside px`. `px list` and `px migrate-check` list them in the order to
convert them in: first those no other legacy target links (exes, then libs
only px targets link), so each conversion changes its own include paths
before its consumers'. Each lib converted is a `px_make_lib` of its own dir,
its headers included as `"<project>/<lib>/<path>"` (`LEGACY_INCLUDES` eases
that step), then its line goes from the legacy dir.

## What usually changes in the code

Expect these, each covered below:

- Includes: library headers as `"<project>/<lib>/<path>"`, and no `../`
  includes into another target's directory.
- Each target lists what it uses: includes the old build got through another
  target or a shared include dir fail until the target lists the dep.
- Shared libraries export only what is marked `<PROJECT>_<NAME>_API`; code
  written for default visibility needs the marks or the old default back.
- `Q_OBJECT` classes in headers several targets include move into a SHARED
  library, so moc runs once.
- Source paths baked into the code break at run time.
- Files the old lists left out are compiled: `EXCLUDE` them.
- Code that finds files by name or by what sits next to the exe: library
  file names (`OUTPUT_NAME`), the output layout.
- An old export macro switched by a define the old build set
  (`SKCORE_LIBRARY`): point it at px's instead of setting the define, in
  the lib's existing macro header:

  ```cpp
  #include "myproj/core/export.hpp"
  #define CORE_EXPORT MYPROJ_CORE_API  // was: #ifdef CORE_LIBRARY ... Q_DECL_EXPORT
  ```

  `MYPROJ_CORE_API` exports while the lib builds, imports elsewhere, and is
  empty for a STATIC one.
- Tests compiling an exe's `.cpp` files again (`../../projects/app/x.cpp`):
  move the exe's logic into a lib, keep a thin `main.cpp`, and link the lib.
  For a SHARED lib's: [Testing unexported code](targets.md#testing-unexported-code).
- `../` includes of another target's headers (`"../core/types.hpp"`): `px
  build verify_headers` lists them all, with file and line.
- Per-OS blocks (`if(WIN32) target_sources(... app.rc)`, `set(os_libs ...)`)
  go: `.rc` files are globbed on Windows, system libs take an OS prefix
  (`windows:winmm`, [Targets](targets.md)).

## Layout

- `px init <name>` in a new directory, or `px init --force` in the old one
  (`--name <name>` when the directory's name isn't the project's): its own
  files are kept and listed, for merging the template's in by hand.
- One target per directory under `projects/`. One-file tests go straight
  into `tests/` (`px_make_tests`, one deps list for all, `tests/common/`
  shared; `px new <name> --test` makes one), a test with its own deps into
  a directory (`px_make_test`). Nested test trees flatten into names
  (`tests/core/math/geo.cpp` becomes `tests/core_math_geo.cpp`). A
  `CMakeLists.txt` inside a target's tree (a standalone tool in a docs
  folder) stops configure: move it out, make it a test, or `EXCLUDE` its
  directory.
- Sources are globbed, so files the old lists left out are compiled now:
  dead code, another platform's files, a stale copy of a file kept under
  another folder. `px migrate-check <old build>/compile_commands.json`
  (after `px build`) pairs each source with the old build's, by the longest
  matching path tail, so moved directories still pair, and lists the rest:
  a second file of a name the old build compiled once (the stale copy),
  old sources gone (not moved, or an `EXCLUDE` too many), and files of a
  common name (`main.cpp`) that match only by name, to check by hand. A
  directory whose sources are all on one side (tests the old build never
  compiled) is one line, `tests/ (13 sources)`.
  Sources the old build generated (Qt's `qrc_*.cpp`) are left out.
  `EXCLUDE` what the old build didn't compile.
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

Two warnings stay until the code is fixed, on purpose: they mark migration
debt, and nothing silences them. Each prints in full on a build dir's first
configure and when its text changes, then as one `px warning:` line
(`--fresh` shows it in full again). `LEGACY_INCLUDES`
goes once the includes are `"<project>/<lib>/<path>"`; a header-only lib
with `Q_OBJECT` once it is SHARED (meanwhile one consumer can list its
headers: [Targets](targets.md)).

## Dependencies

- Each fetched dep is one `px_import_dependency` in `cmake/deps.cmake`. A
  vcpkg overlay port's patches apply unchanged as `PATCH`; a dep without
  CMake gets one from a `.cmake` `PATCH` ([Dependencies](dependencies.md)).
- System libraries (Qt, Boost, OpenSSL), and packages a vcpkg or Conan
  manifest provides: `px_find_dependency()` there
  ([System packages](dependencies.md#system-packages)). Qt specifics:
  [Targets](targets.md#qt).
- Binary-only SDKs: `px_import_prebuilt`. Files loaded at run time that
  nothing links (Qt's OpenSSL, plugins, data): `px_runtime_files`.
- Tools a dep's build needs (nasm): `find_program(... REQUIRED)` before its
  import, or the build fails deep inside the dep.
- `TAG` takes the commit the old recipe pinned, not the tag named in its
  comment: a vcpkg port's `REF` is often a few commits past its version's
  tag. `cmake/deps.lock` then records what you asked for, not what the old
  build used.

## Install

The old install rules (or none) don't carry over: px installs every target
but `NO_INSTALL` ones, and leaves out on its own a lib that only NO_INSTALL
targets link, so an internal tool's helper libs vanish with it. Check the
configure log's `Export` section after the first configure: it lists what is
installed and what isn't, and why. A lib meant for other projects whose only
user here is a NO_INSTALL tool or benchmark needs `INSTALL`. An app whose
libs serve only it: `px_setup_export(NO_PACKAGE)`, so no headers and no
`find_package` package are installed. Details:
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
- Precompiled headers are off: code that leaned on the old build's PCH for
  its includes fails with what look like missing includes. List the header
  with `PCH` on the target and `set(PX_USE_PCH ON)` before
  `px_post_project()` until the includes are fixed ([Targets](targets.md)).
  `verify_headers` keeps failing on those headers until then.

## Output layout is behaviour

Exes and DLLs land in `<build>/bin`, libs in `<build>/lib`: a flat `bin/`,
as installed. An app that changes what it does by what sits next to it (a
launcher, a licensing tool, plugins) behaves as installed from the first
run. Keep such targets apart with
`set_target_properties(<target> PROPERTIES RUNTIME_OUTPUT_DIRECTORY ...)`.
The first sign is often a bare abort with nothing printed: `px crash <exe>`
names the function that failed.

## Build dirs

One build dir per preset (`.build/debug`), so switching Qt version or
compiler in it is a `--fresh` rebuild. A personal preset per kit
(`px user <name>`), inheriting `debug`, keeps one dir each, as an IDE's
per-kit dirs do ([Personal presets](configuration.md#personal-presets)). IDEs that open `CMakePresets.json`
(Qt Creator, VS Code, CLion) share these dirs with `px`.
