# Project

## Layout

```
CMakeLists.txt        project name, version, and the px calls (see below)
justfile              shortcuts
CMakePresets.json     build presets
cmake/px.cmake        loads px (below)
cmake/deps.cmake      the third-party dependencies, one block each
cmake/deps.lock       the commit each one resolved to (written by configure)
cmake/patches/        local changes to dependencies
projects/<name>/      one target per directory: an exe or a lib
tests/<name>/         one test per directory
vendor/               third-party code you copy in (on the include path)
.github/workflows/    CI: GCC and Clang, ASan, UBSan, warnings as errors, format

.build/  .deps/  .install/  .cache/     generated, git-ignored
```

The root `CMakeLists.txt` is all the top-level CMake a project needs:

```cmake
cmake_minimum_required(VERSION 3.28)
include(cmake/px.cmake)

px_pre_project(PX_VERSION x.y)   # the px it was written for
project(myproj VERSION 1.0.0)
px_post_project()

add_subdirectory(projects)
if(PROJECT_IS_TOP_LEVEL)
  px_setup_testing()
  add_subdirectory(tests)
endif()

px_setup_export()
```

The project name is also the namespace of your libraries (`myproj::util`) and
the name of the installed package (`find_package(myproj)`).

## Loading px

The template loads px through `cmake/px.cmake`, before `project()`, from the
first of:
1. `PX_DIR`: a px `framework/` dir (cache variable, or the `PX_DIR`
   environment variable for both CMake and `just`);
2. an installed px, found by `find_package(px <version>)`, `<version>` being
   `__px_version` in `cmake/px.cmake` (the release the project was made from);
3. `PX_GIT_TAG` (default `v<version>`) of `PX_GIT_REPOSITORY`, fetched once into
   the deps dir as `px-<tag>`. A fetched copy is never updated, so the tag
   must not move: change `PX_GIT_TAG` to upgrade.

A copy kept inside this repo needs `PX_DIR=<repo>/framework`, or it fetches
the tagged px instead of the local one.

px is versioned (`framework/version.cmake`). A request for `0.1` accepts any
`0.1.x`; from 1.0 on, any newer version of the same major. In 0.x a minor
release may break projects.

## Stability

`px_pre_project(PX_VERSION x.y)` declares the px the project was written
for: a new project gets its release's. px refuses a project without it, or
written for a newer px. Raise it after adapting the project to a newer px's
changes (the CHANGELOG lists them).

From 1.0 on, a release keeps working with the projects of an older one of the
same major. What that covers:
- functions: `px_pre_project`, `px_post_project`, `px_make_exe`,
  `px_make_lib`, `px_make_test`, `px_setup_testing`, `px_setup_export`,
  `px_import_dependency`, and the logging ones (`px_log_header`,
  `px_log_status`, `px_log_warning`, `px_log_error`, `px_log_fatal`,
  `px_log_ln`), with their keywords;
- options and variables: the `PX_*` ones in [Configuration](configuration.md),
  plus `PX_CXX_STANDARD` and `PX_EXTRA_WARNINGS`;
- names px generates: `<project>::<name>` libs, exe names, the
  `<project>/<name>/` include prefix, `<PROJECT>_<NAME>_API` and
  `<project>/<name>/export.hpp`, the `coverage` and `verify_headers` targets;
- files: the project layout above, `cmake/deps.cmake`, `cmake/deps.lock`,
  `cmake/patches/`;
- `just` recipes and their variables, the presets `debug`, `profile` and
  `release`, and the options of `new.sh` / `new.ps1`;
- what a project's copies of `justfile`, `CMakePresets.json` and
  `cmake/px.cmake` rely on, as a newer px doesn't update them: the scripts
  `utils/format.cmake` (`CHECK`), `utils/crash.cmake` (`NAME`, `MODE`,
  `STATE`) and `utils/new_target.cmake` (`NAME`, `TYPE`) in px's dir;
  `PX_ACTIVE_PRESET` and the `.build/active_preset` it writes (lines:
  preset, build dir, px dir); `<build>/exe/<name>` (the exe's path); and
  `PX_DIR`, `PX_DEPS_DIR`, `PX_GIT_TAG`, `PX_GIT_REPOSITORY` with px fetched
  into `<deps>/px-<tag>`.

Within a major, these only grow: a release may add a function, keyword,
option or recipe, but never removes or renames one, nor changes what it
does. What a later major will remove is deprecated first: it keeps working
through the rest of the major and warns (`message(DEPRECATION)`: an error
with `-Werror=deprecated`, hidden with `-Wno-deprecated`), naming what
replaces it.

Anything else is internal and may change in any release: names starting
with `_` (CMake functions, variables, properties, `just` recipes), and the
files px keeps for itself (`.deps/*.stamp`).

## Cleaning

```sh
just clean          # builds, installs, ccache, compile_commands.json
just clean deps     # fetched dependency sources
just clean all      # both
```
