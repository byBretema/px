# px

px is a CMake framework, a project template and a command line for C++. You
put code in directories and list what each target uses. px fetches the
dependencies, sets up warnings, sanitizers and a compiler cache, and writes the
install rules.

## Requirements

- CMake 3.28+, Ninja, git and a C++23 compiler.
- Linux, Windows or macOS. Linux is the most tested.

## Install

```sh
# Linux, macOS
curl -fsSL https://github.com/byBretema/px/releases/latest/download/install.sh | sh
```

```powershell
# Windows
irm https://github.com/byBretema/px/releases/latest/download/install.ps1 | iex
```

This uses [uv](https://docs.astral.sh/uv/), and installs it if it's missing.

## Start

```sh
px init hello         # a new project, in hello/
cd hello
px new hello          # an executable
px new util --lib     # a shared library
px new util --test    # a test
px run hello          # configure, build and run
px test               # build and run the tests
```

`px -h` lists the other commands, and `px docs` prints these docs.

## Layout

```
cmake/deps.cmake      third-party dependencies
projects/<name>/      one executable or library per directory
tests/*.cpp           one test per file
```

Every source file in a target's directory is compiled. Its `CMakeLists.txt`
says what it is and what it uses:

```cmake
# projects/util/CMakeLists.txt
px_make_lib(util SHARED)
# projects/hello/CMakeLists.txt
px_make_exe(hello DEPS hello::util)
```

`hello` can now `#include "hello/util/util.hpp"`.

## Docs

- [Project](docs/project.md): create, upgrade and clean a project.
- [Targets](docs/targets.md): executables, libraries, plugins and tests.
- [Dependencies](docs/dependencies.md): fetched, system and prebuilt libraries.
- [Configuration](docs/configuration.md): presets, options, compilers, checks.
- [Install and package](docs/install.md): what gets installed, and how to use it.
- [Subprojects](docs/subprojects.md): px inside other CMake projects.
- [Migrating](docs/migrating.md): move an existing project to px.
- [Developing px](docs/developing-px.md): for contributors.
- [Changelog](CHANGELOG.md)
