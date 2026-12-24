# Migrating a project

How to move an existing CMake, vcpkg or qmake project to px. Most of the work is in the
directory layout, and in what the old build did without saying it. Read the warnings in
the configure log after each step: they name most problems.

## Steps

1. Add px to the project. In its directory, run `px init --force`. Use
   `--name <name>` if the directory isn't named like the project. Your files are kept,
   and px lists the ones to merge with the template's.
2. Move each target to `projects/<name>/`: [Layout](#layout).
3. Declare third-party libraries: [Dependencies](#dependencies).
4. Fix the includes: [Includes and names](#includes-and-names).
5. Build with `px build`, and compare with the old build:
   `px migrate-check <old build>/compile_commands.json`.
6. Check what is installed: [Install](#install).

You can also do it [a target at a time](#a-target-at-a-time).

## What usually changes in the code

| Before | With px |
|---|---|
| Headers included by any path that worked | `"<project>/<lib>/<path>"`. |
| `../` includes into another target | List the library in `DEPS`. `px build verify_headers` finds them all. |
| Includes that came from another target | Each target lists what it uses. |
| Every symbol exported (Linux) | Only what has the `<PROJECT>_<NAME>_API` macro: [Exporting symbols](targets.md#exporting-symbols). |
| `Q_OBJECT` classes in headers that several targets include | In a SHARED library: [Qt](targets.md#q_object-in-a-librarys-headers). |
| Files missing from the source lists | They are compiled now. `EXCLUDE` them. |
| Tests that compile an app's `.cpp` files again | Move the app's code to a library, keep a small `main.cpp`, and link the library. For unexported code, see [Testing unexported code](targets.md#testing-unexported-code). |
| `if(WIN32)` blocks for `.rc` files and system libraries | `.rc` files are found on Windows. System libraries take a prefix: `windows:winmm` ([Linking](targets.md#system-libraries)). |

### Existing export macros

If the code already has an export macro, keep its header and point it to px's:

```cpp
#include "myproj/core/export.hpp"
#define CORE_EXPORT MYPROJ_CORE_API  // was: #ifdef CORE_LIBRARY ... Q_DECL_EXPORT
```

Don't set the old definition (`CORE_LIBRARY`) in the build.

### Paths that break at run time

Source paths inside the code still compile after you move files, but fail when the
program runs. Search for them: definitions with the source directory, lists of assets,
code that watches files.

## Layout

- Each target is one directory under `projects/`.
- One-file tests go directly in `tests/`, and what they share in `tests/common/`. Put the
  old directory in the file's name: `tests/core/math/geo.cpp` becomes
  `tests/core_math_geo.cpp`.
- A test with its own dependencies gets a directory: [Tests](targets.md#tests).
- A second `CMakeLists.txt` inside a target's directory stops configure. Move it out, make
  it a test, or `EXCLUDE` its directory.

### Comparing with the old build

px compiles every source in a target's directory. That can include dead code, files for
another system, or an old copy of a file. To find them:

```sh
px migrate-check <old build>/compile_commands.json
```

It matches the files of both builds, even if they moved, and lists the rest:

- **Only in the new build**: files the old one didn't compile. `EXCLUDE` or delete them.
- **Only in the old build**: files you didn't move, or excluded by mistake.
- **Only the name matches**: files with a common name, such as `main.cpp`. Check them
  yourself.

It ignores sources that the old build generated.

## Includes and names

Library headers are included as `"<project>/<lib>/<path>"`. While you change them,
`LEGACY_INCLUDES` on the library keeps the old paths working:
[Old include paths](targets.md#old-include-paths).

Library files are named `lib<project>_<name>`. If something finds one by name, such as a
deploy script, change it: [File names](targets.md#file-names-of-other-libraries). A
library that the app loads at run time is a `MODULE`: [Plugins](targets.md#plugins).

Two warnings stay until you fix the code, and you can't turn them off: `LEGACY_INCLUDES`,
and `Q_OBJECT` in a header-only library. After the first time, they are one line.
`--fresh` shows them in full again.

## Dependencies

| Before | With px |
|---|---|
| Libraries built from source | [`px_import_dependency`](dependencies.md). |
| Qt, Boost, OpenSSL, packages from vcpkg or Conan | [`px_find_dependency`](dependencies.md#system-packages). |
| SDKs that are only binaries | [`px_import_prebuilt`](dependencies.md#prebuilt-libraries). |
| Files copied next to the app | [`px_runtime_files`](dependencies.md#files-loaded-at-run-time). |

- The patches of a vcpkg overlay port work unchanged as `PATCH`.
- For `TAG`, use the commit that the old build used. In a vcpkg port, `REF` is often some
  commits after the version's tag.
- Look for the tools a library needs before its import:
  [Tools a dependency needs](dependencies.md#tools-a-dependency-needs).

## Install

Your old install rules don't move over. px installs every target that isn't `NO_INSTALL`,
and leaves out libraries that only those use. Check the `Export` section of the configure
log, which lists what is installed and what isn't.

- A library for other projects that only an internal tool uses here needs `INSTALL`.
- An app that ships no headers needs `px_setup_export(NO_PACKAGE)`.

See [What is installed](install.md#what-is-installed).

## Defaults that change behaviour

| px's default | To change it |
|---|---|
| Hidden symbols | [Code without export macros](targets.md#code-without-export-macros). |
| Strict warnings | `set(PX_WARNINGS baseline)` before `px_post_project()`. `px build --warnings strict` still checks everything. |
| LTO in release and profile. It can show old bugs, such as types defined twice (`-Wodr`). | `LTO OFF` on a target. |
| C++23 | `set(PX_CXX_STANDARD <n>)` before `px_post_project()`. |
| No precompiled headers. Code that needs them fails with missing includes. | `PCH` on the target and `set(PX_USE_PCH ON)` before `px_post_project()`, until you fix the includes. `verify_headers` still reports them. |

### Output directories

Executables and DLLs go to `<build>/bin`, and libraries to `<build>/lib`, as when
installed. An app that acts on what is next to it, such as a launcher, now behaves as
installed. If it shouldn't, move that target:
[Output directories](configuration.md#output-directories).

If a program stops without a message, `px crash <exe>` shows where.

### Build directories

Each preset has one build directory. If you had one per Qt version or compiler, make a
[personal preset](configuration.md#personal-presets) for each. IDEs that open
`CMakePresets.json` (Qt Creator, VS Code, CLion) use the same directories as `px`.

## A target at a time

A large project doesn't have to move at once. `px_add_legacy` adds a directory of plain
CMake as it is, next to px targets:

```cmake
# projects/CMakeLists.txt
px_add_legacy(old)          # projects/old/CMakeLists.txt, unchanged
add_subdirectory(app)       # px_make_exe(app DEPS myproj::oldcore)
```

- Its targets use the same compiler, cache, linker and output directories. They can link
  px libraries and dependencies.
- px targets link its libraries as `<project>::<name>`, the same name they will have once
  you convert them.
- Its tests run with `px test`.
- px's warnings, sanitizers, hardening, C++ standard and include paths don't apply to it.

| Keyword | |
|---|---|
| `INSTALL` | Installs its targets with the project's. Without it, none is installed, and configure stops if an installed target links one. |
| `WRITES_SOURCES` | Lets its CMake write into the source tree. Configure warns each time. |

With `INSTALL`:

- Write its include directories as `$<BUILD_INTERFACE:...>` and
  `$<INSTALL_INTERFACE:include>`. Configure stops otherwise.
- Install its headers in that directory:
  `install(DIRECTORY include/ DESTINATION include)`.
- Remove its own `install(TARGETS)`.

`px list` and `px migrate-check` list the targets left, in the best order to convert them:
first those that no other old target uses. For each one, make a directory with its
`px_make_*`, and remove it from the old one.

A project with `px_add_legacy` can't be inside another one.
