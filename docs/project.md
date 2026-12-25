# Project

How to create a px project, what is in it, and how to keep its px up to date.

## Creating a project

```sh
px init hello
cd hello
px set-remote git@github.com:me/hello.git   # optional: its git origin
px new hello
px run hello
```

`px init hello` creates `hello/` from the template shipped with `px`, so it
downloads nothing. It also makes it a git repo, unless it is inside one already.

- The directory names the project, with `-` changed to `_`. `--name <name>`
  picks another name.
- Without a directory, `px init` uses the current one.
- If the directory isn't empty, `px init` asks before it goes on. `--force`
  skips the question. Your own files are kept, and px lists the ones you should
  merge with the template's by hand. Only `cmake/px/` is replaced.

To start without the `px` command, copy `template/` from the px repo and rename
`myproj` in its `CMakeLists.txt`.

## Requirements

You need CMake 3.28+, Ninja, git and a C++23 compiler. For an older C++ standard,
see [`PX_CXX_STANDARD`](configuration.md#customizing).

These are optional, and px uses them when it finds them:

| Tool | Used for |
|---|---|
| [uv](https://docs.astral.sh/uv/) | Installing the `px` command. |
| ccache or sccache | Faster rebuilds. |
| wild, mold or lld | Faster links on Linux. |
| clang-format, clang-tidy | [`px format`](configuration.md#formatting), [`px build --tidy`](configuration.md#static-analysis). |
| A coverage tool | [`px coverage`](configuration.md#coverage). |

Linux is the main platform. px is tested there with GCC and Clang, on Windows
with MSVC and clang-cl, and on macOS with Apple's Clang.

On Windows, `px` and `cmake` work from any terminal. px finds Visual Studio's
compiler by itself:
[Visual Studio's compiler environment](configuration.md#visual-studios-compiler-environment).

## Layout

```
CMakeLists.txt        project name, version, and the px calls
CMakePresets.json     build presets: px's (included), then yours
cmake/px/             owned by px, replaced by `px upgrade`: don't edit it
cmake/deps.cmake      the third-party dependencies, one block each
cmake/deps.lock       the commit of each dependency (written by configure)
cmake/patches/        your changes to dependencies
projects/<name>/      one target per directory: an executable or a library
tests/*.cpp           one test per file, tests/common/ shared
tests/test_<name>/    a test with its own files or dependencies
vendor/               third-party code you copy in
.github/workflows/    CI with GCC and Clang

.build/  .deps/  .install/  .cache/     generated, ignored by git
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

## Without the px command

After `px init`, the `px` command only runs CMake. These do the same without it:

```sh
cmake --preset debug             # px config
cmake --build --preset debug     # px build
ctest --preset debug             # px test
cmake --workflow --preset debug  # all three
```

## The px command

```sh
px self update             # update to the latest release
px self update <version>   # or to a given one
px docs                    # the topics of these docs, offline
px docs migrating          # print one
```

To install it with uv directly:

```sh
uv tool install "git+https://github.com/byBretema/px@v<version>"
```

A project written for another px release than the installed one still works: `px`
runs the matching release. It uses the copy in the project's `.deps/`, or gets it
with `uvx`. This applies to another major version, or another minor in 0.x.

## Upgrading px

```sh
px self update    # the px command
px upgrade        # the project
```

`px upgrade` moves the project to the release of the installed `px` (for its
dependencies, see [`px update`](dependencies.md#px-update)):

1. It replaces `cmake/px/`. The old one goes to `cmake/px_<old version>.bak/`,
   ignored by git. Delete it when you don't miss anything in it.
2. It prints the changelog between both versions.
3. It lists your files that differ from the new template (`.clang-format`,
   `.clang-tidy`, `.gitignore`, the CI workflow, `CMakePresets.json`). It doesn't
   change them.

Once the project builds with the new px, raise `px_pre_project(PX_VERSION x.y)`
in `CMakeLists.txt`.

`px upgrade` never moves a project back. To upgrade to a release that isn't the
installed one:

```sh
uvx --from "git+https://github.com/byBretema/px@v<version>" px upgrade
```

Without the `px` command, copy that release's `template/cmake/px/` over yours.

## Which px a project loads

`cmake/px/px.cmake` loads px from the first of these:

1. `PX_DIR`, the `framework/` directory of a px checkout. Set it as a cache
   variable or an environment variable, usually in your
   [personal presets](configuration.md#personal-presets).
2. A px installed as a CMake package, if it has the same minor version as
   `cmake/px/`.
3. The release `cmake/px/` comes from, fetched once into `.deps/`. A `px` command
   of that same release copies its own instead, so nothing is downloaded.

`PX_GIT_REPOSITORY` and `PX_GIT_TAG` change what the third one fetches. The tag
must not move: a fetched copy is never updated.

`px_pre_project(PX_VERSION x.y)` says which px the project was written for. px
refuses a project that doesn't say it, or one written for a newer px. In 0.x, a
px takes projects written for its own minor version or the one before it. From
1.0 on, it takes any older one of the same major.

## Stability

While px is 0.x, a minor release may break projects. The changelog lists those
changes under "Breaking", and they apply to every project that loads that px.

From 1.0 on, a release keeps working with projects made for an older one of the
same major. A release may add functions, keywords, options and commands, but
doesn't remove, rename or change them. If a later release does change what px
does, a project written for an older one keeps the old behaviour until you raise
its `PX_VERSION`.

What a later major will remove is deprecated first. It keeps working, and warns
with the name of its replacement. CMake's `-Wno-deprecated` hides these warnings,
and `-Werror=deprecated` makes them errors.

This covers:

- **Functions and their keywords**: `px_pre_project`, `px_post_project`,
  `px_make_exe`, `px_make_lib`, `px_make_test`, `px_make_tests`,
  `px_setup_testing`, `px_setup_export`, `px_import_dependency`,
  `px_find_dependency`, `px_import_prebuilt`, `px_dep_source_dir`,
  `px_runtime_files`, `px_glob`, `px_add_legacy` and the
  [logging functions](#logging-from-your-cmake-files).
- **Options and variables**: the `PX_*` ones in
  [Configuration](configuration.md), `PX_CXX_STANDARD`, `PX_EXTRA_WARNINGS`,
  `PX_GENERATED_DIR`, and `PX_DEP_SOURCE_DIR` in dependency patches.
- **Generated names**: `<project>::<name>`, `<project>::tests_common`, executable
  names, the `<project>/<name>/` include prefix, `<PROJECT>_<NAME>_API`,
  `<project>/<name>/export.hpp`, and the `coverage` and `verify_headers` targets.
- **Files**: the layout above, and an older `cmake/px/` with a newer px.
- **Commands**: `px` and its options, the `debug`, `profile` and `release`
  presets, and the options of `install.sh` and `install.ps1`.

Anything else may change in any release. That includes CMake names starting with
`_` and the files px keeps for itself in `.deps/`.

## Logging from your CMake files

These print in the style of px's own log. Each takes the text, as `message()`
does: `px_log_status("SDK -> ${sdk_dir}")`.

| Function | |
|---|---|
| `px_log_status` | A line of information. |
| `px_log_warning` | A warning. |
| `px_log_error` | An error: configure goes on, but generates nothing. |
| `px_log_fatal` | An error that stops configure. |
| `px_log_header` | A `[ section ]` title. |
| `px_log_ln()` | An empty line. |

`-D PX_PRE_LOG_TAG=<text>` puts a text before each line of px's log, to tell it from
a parent project's.

## Cleaning

```sh
px clean            # builds, installs, .cache/ and compile_commands.json
px clean --deps     # fetched dependencies
px clean --all      # both
```
