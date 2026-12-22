# Project

## Layout

```
CMakeLists.txt        project name, version, and the px calls (see below)
CMakePresets.json     build presets: px's (included), then yours
cmake/px/             owned by px, replaced by `px upgrade`: px.cmake loads
                      px (below), presets.json the presets
cmake/deps.cmake      the third-party dependencies, one block each
cmake/deps.lock       the commit each one resolved to (written by configure)
cmake/patches/        local changes to dependencies
projects/<name>/      one target per directory: an exe or a lib
tests/*.cpp           one test per file (tests/common/ shared), or tests/<name>/
vendor/               third-party code you copy in (<project>::vendor)
.github/workflows/    CI: GCC and Clang, ASan, UBSan, warnings as errors, format

.build/  .deps/  .install/  .cache/     generated, git-ignored
```

The root `CMakeLists.txt` is all the top-level CMake a project needs:

```cmake
cmake_minimum_required(VERSION 3.28)
include(cmake/px/px.cmake)

px_pre_project(PX_VERSION x.y)   # the px it was written for
project(myproj VERSION 0.1.0 DESCRIPTION "")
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
   environment variable; a px checkout's goes in your
   [personal presets](configuration.md#personal-presets), which `px` reads
   too);
2. an installed px of the same minor, found by `find_package(px
   <version>...<next minor>)`, `<version>` being `__px_version` in
   `cmake/px/px.cmake` (the release of its `cmake/px/`): a newer minor
   installed doesn't replace the one the project pins;
3. `PX_GIT_TAG` (default `v<version>`) of `PX_GIT_REPOSITORY`, fetched once into
   the deps dir as `px-<tag>`. A fetched copy is never updated, so the tag
   must not move. The `px` command, installed from that tag of that repo,
   ships the same `framework/`: `px init` and the first `px` command that
   configures copy it there instead, so a project on the installed release
   fetches nothing, and plain `cmake --preset` finds that copy too (in
   `PX_DEPS_DIR`, the preset's or the environment's).

## Upgrading px

```sh
px self update          # the latest px release (or: px self update 1.4.0)
px upgrade              # the project to the installed px's release
px docs migrating       # these docs, of the installed release (px docs: the topics)
```

`px upgrade` replaces `cmake/px/` with the installed px's (so the project
then loads that px) and prints the CHANGELOG sections in between. The old
`cmake/px/` moves to `cmake/px_<old version>.bak/`, git-ignored, so an edit
made there despite the rule isn't lost: delete it once nothing is missed. It never
moves a project back: an older `px` refuses. For another release than the
installed one: `uvx --from "git+https://github.com/byBretema/px@v<version>" px upgrade`.
Without `px`: copy that release's `template/cmake/px/` over yours. Your files stay as they
are; it lists those the release's template has otherwise (`.clang-format`,
`.clang-tidy`, `.gitignore`, the CI workflow, `CMakePresets.json`), to compare if you like. Once the project builds with
it, raise `px_pre_project(PX_VERSION x.y)`.

A copy kept inside this repo needs `PX_DIR=<repo>/framework`, or it fetches
the tagged px instead of the local one.

px is versioned (`framework/version.cmake`). From 1.0 on, a request for a
version accepts any newer one of the same major. In 0.x a minor release may
break projects, so a px accepts requests for its own minor and the one before
it (`PX_COMPAT_OLDEST`): a px of minor N loads a project, or a nested px
project, written for N-1. While 0.x, its changes apply to that project too.

## Stability

`px_pre_project(PX_VERSION x.y)` declares the px the project was written
for: a new project gets its release's. px refuses a project without it, or
written for a newer px; an older one is logged as `Compat ->`. Each nested
px project keeps its own. Raise it after adapting the project to a newer px's
changes (the CHANGELOG lists them). While px is 0.x a minor release may break
projects outright (CHANGELOG "Breaking"); from 1.0, where a later release
changes what px does, a project written for an older one keeps the old
behaviour.

From 1.0 on, a release keeps working with the projects of an older one of the
same major. What that covers:
- functions: `px_pre_project`, `px_post_project`, `px_make_exe`,
  `px_make_lib`, `px_make_test`, `px_make_tests`, `px_setup_testing`, `px_setup_export`,
  `px_import_dependency`, `px_find_dependency`, `px_import_prebuilt`, `px_dep_source_dir`,
  `px_runtime_files`, `px_glob`, `px_add_legacy`, with their keywords
  (`DEPS`, `PRIVATE_DEPS`, `INTERNALS_OF`, `EXCLUDE`, `LTO`, `NO_INSTALL`, `GUI`,
  `LEGACY_INCLUDES`, ...: [Targets](targets.md), [Dependencies](dependencies.md));
- the logging ones, each taking the text to print, as `message()` does
  (`px_log_status("SDK -> ${sdk_dir}")`): `px_log_status`, `px_log_warning`,
  `px_log_error` (configure goes on, generate fails), `px_log_fatal` (stops),
  `px_log_header` (a `[ section ]` line), `px_log_ln()` (a blank line);
- options and variables: the `PX_*` ones in [Configuration](configuration.md),
  plus `PX_CXX_STANDARD`, `PX_EXTRA_WARNINGS`, `PX_GENERATED_DIR` and, in
  `.cmake` patches, `PX_DEP_SOURCE_DIR`;
- names px generates: `<project>::<name>` libs and exes, `<project>::tests_common`, exe names, the
  `<project>/<name>/` include prefix, `<PROJECT>_<NAME>_API` and
  `<project>/<name>/export.hpp`, the `coverage` and `verify_headers` targets;
- files: the project layout above, `cmake/deps.cmake`, `cmake/deps.lock`,
  `cmake/patches/`;
- `px` commands and their options, the presets `debug`, `profile` and
  `release`, and the options of `install.sh` / `install.ps1`; any `px` of
  the major works with any of its projects;
- how a project's own files reach `cmake/px/`: `include(cmake/px/px.cmake)`,
  the `CMakePresets.json`'s `include`, and `px upgrade`;
- an older `cmake/px/` of the same major keeps working with a newer px
  (installed, or `PX_DIR`), until `px upgrade`.

Within a major, these only grow: a release may add a function, keyword,
option or command, but never removes or renames one, nor changes what it
does. What a later major will remove is deprecated first: it keeps working
through the rest of the major and warns (`message(DEPRECATION)`: an error
with `-Werror=deprecated`, hidden with `-Wno-deprecated`), naming what
replaces it.

Anything else is internal and may change in any release: names starting
with `_` (CMake functions, variables, properties), and the
files px keeps for itself (`.deps/*.stamp`).

## Cleaning

```sh
px clean            # builds, installs, .cache/ (old projects' ccache), compile_commands.json
px clean --deps     # fetched dependency sources
px clean --all      # both
```
