# px

A C++ project template that takes the CMake boilerplate off your hands. You
write code in directories, list the libraries each target uses, and px takes
care of the rest: fetching and patching dependencies, compiler warnings,
sanitizers, ccache and mold, `compile_commands.json`, install rules and
packages. A px project works alone, as a monorepo, or as a subproject of any
CMake project.

```
framework/    px itself
template/     the skeleton a new project starts from
new.cmake     makes a new project from a release's template (via new.sh, new.ps1)
tests/        px's own tests (CI)
docs/         the details
```

## Requirements

- CMake 3.28+, Ninja, git, a C++23 compiler.
- Optional: [just](https://github.com/casey/just), ccache, mold, clang-format, clang-tidy, a coverage
  tool ([Coverage](docs/configuration.md#coverage)).

Linux is the primary platform (CI: Ubuntu 24.04, GCC and Clang); Windows
(CI: MSVC and clang-cl, a subset) and macOS (CI: AppleClang) are supported.

## Start a project

In a new dir, which becomes the project and names it:

```sh
mkdir hello && cd hello && curl -fsSL https://github.com/byBretema/px/releases/latest/download/new.sh | sh
```

```powershell
mkdir hello; cd hello; irm https://github.com/byBretema/px/releases/latest/download/new.ps1 | iex
```

This checks for CMake and git, copies the latest release's template and
makes it a git repo (unless it's inside one). A dir that isn't empty is
asked about first. Options go after `| sh -s --`: a name apart from the
dir's, `--force` (no question), `--tag 0.2.0` (another release), `--repo
<url>`; `-h` lists them. Both scripts run `new.cmake`, which also runs alone:
`cmake -P new.cmake`.
Copying `template/` by hand and renaming `myproj` in its `CMakeLists.txt`
works too. Then, in it:

```sh
just add_exe hello      # projects/hello/
just run hello          # configure, build, run
just add_lib util       # projects/util/ (SHARED; or STATIC, HEADER_ONLY)
just test               # build and run tests/
just --list             # everything else
```

`just` only triggers plain CMake: `cmake --preset debug`,
`cmake --build --preset debug`, `ctest --preset debug`, or all three as
`cmake --workflow --preset debug`.

The first configure fetches px (the release it was made from) into `.deps/`, unless px is
installed or `PX_DIR` points at a px `framework/` dir. A template copy inside
this repo needs `PX_DIR=<repo>/framework`.

## How it works

```
cmake/deps.cmake      third-party deps, one px_import_dependency() block each
projects/<name>/      one target per directory, every source in it compiled
tests/<name>/         one test per directory
```

```cmake
# projects/app/CMakeLists.txt
px_make_exe(app DEPS myproj::util fmt::fmt)

# projects/util/CMakeLists.txt
px_make_lib(util STATIC DEPS glm::glm PRIVATE_DEPS fmt::fmt)
```

A target sees only the deps it lists. Libraries are linked as
`<project>::<name>`, their headers included as `"<project>/<name>/..."`, and
export only what is marked `<PROJECT>_<NAME>_API`.

## Docs

- [Project](docs/project.md): layout, how px is loaded and versioned,
  cleaning.
- [Targets](docs/targets.md): `px_make_*`, deps, exported symbols, defaults.
- [Dependencies](docs/dependencies.md): `px_import_dependency`, patches, sources, lock file.
- [Configuration](docs/configuration.md): presets, options, customizing, static analysis,
  formatting.
- [Install and package](docs/install.md)
- [Subprojects](docs/subprojects.md): monorepo, under another project, px
  inside px.
- [Developing px](docs/developing-px.md): tests, releasing.
- [Changelog](CHANGELOG.md)
