# px

**Write C++, not CMake boilerplate.** Put code in a directory, say what it uses,
and build it.

px is a **CMake framework**, a **project template** and a **command line**. It handles:

- **Dependencies**: fetched from git, or found on your system.
- **Checks**: strict warnings, sanitizers, clang-tidy and coverage, each one a flag.
- **Fast builds**: a compiler cache and a fast linker, if you have them.
- **Shipping**: install rules and packages, already written.

## Install

```sh
# Linux, macOS
curl -fsSL https://github.com/byBretema/px/releases/latest/download/install.sh | sh
```

```powershell
# Windows
irm https://github.com/byBretema/px/releases/latest/download/install.ps1 | iex
```

## Start

**1. Create a project** with an executable, and run it:

```sh
px init hello && cd hello
px new hello
px run hello
```

**2. Add a library** with `px new utils --lib`. Each target is a directory, and every
source file in it is compiled:

```
projects/hello/       your executable
projects/utils/       your library
tests/                one test per file
cmake/deps.cmake      third-party libraries (px add <org>/<repo>)
```

**3. Use it.** List it in `projects/hello/CMakeLists.txt`, then
`#include "hello/utils/utils.hpp"` in your code:

```cmake
px_make_exe(hello DEPS hello::utils)
```

The library's own `CMakeLists.txt` is one line too: `px_make_lib(utils SHARED)`.

**4. Test it.** Create `tests/test_utils.cpp`, and run it with the address sanitizer on:

```sh
px new utils --test
px test --asan
```

From here, `px -h` lists every command and `px docs` prints the docs.

## Docs

- [Project](docs/project.md): create, upgrade and clean a project.
- [Targets](docs/targets.md): executables, libraries, plugins and tests.
- [Dependencies](docs/dependencies.md): fetched, system and prebuilt libraries.
- [Configuration](docs/configuration.md): presets, options, compilers, checks.
- [Install and package](docs/install.md): what gets installed, and how to use it.
- [Subprojects](docs/subprojects.md): px inside other CMake projects.
- [Migrating](docs/migrating.md): move an existing project to px.
- [Contributing](CONTRIBUTING.md): work on px itself.
- [Changelog](CHANGELOG.md)

## Requirements

- CMake 3.28+, Ninja, git and a C++23 compiler.
- Linux, Windows or macOS. Linux is the most tested.
- [uv](https://docs.astral.sh/uv/), which the installer adds if it's missing.
