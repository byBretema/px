# Project

## Layout

```
CMakeLists.txt        project name, version, and the px calls (see below)
justfile              shortcuts: px's (imported), then yours
CMakePresets.json     build presets: px's (included), then yours
cmake/px/             owned by px, replaced by `just upgrade`: px.cmake loads
                      px (below), px.just the recipes, presets.json the presets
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
include(cmake/px/px.cmake)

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

The template loads px through `cmake/px/px.cmake`, before `project()`, from the
first of:
1. `PX_DIR`: a px `framework/` dir (cache variable, or the `PX_DIR`
   environment variable for both CMake and `just`);
2. an installed px, found by `find_package(px <version>)`, `<version>` being
   `__px_version` in `cmake/px/px.cmake` (the release of its `cmake/px/`);
3. `PX_GIT_TAG` (default `v<version>`) of `PX_GIT_REPOSITORY`, fetched once into
   the deps dir as `px-<tag>`. A fetched copy is never updated, so the tag
   must not move.

## Upgrading px

```sh
just upgrade            # the latest release of the project's major
just upgrade 1.4.0      # that release (another major too)
```

It replaces `cmake/px/` with the release's (so the project then loads that
px) and prints the CHANGELOG sections in between. Your files stay as they
are; it lists those the release's template has otherwise (`.clang-format`,
`.clang-tidy`, `.gitignore`, the CI workflow, `justfile`,
`CMakePresets.json`), to compare if you like. Once the project builds with
it, raise `px_pre_project(PX_VERSION x.y)`.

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
- how a project's own files reach `cmake/px/`: `include(cmake/px/px.cmake)`,
  the `justfile`'s `import 'cmake/px/px.just'`, the `CMakePresets.json`'s
  `include`, and `just upgrade`;
- an older `cmake/px/` of the same major keeps working with a newer px
  (installed, or `PX_DIR`), until `just upgrade`.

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
