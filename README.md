# px

A C++ project template that takes the CMake boilerplate off your hands. You
write code in directories, list the libraries each target uses, and px takes
care of the rest: fetching and patching dependencies, compiler warnings,
sanitizers, ccache (or sccache) and a fast linker (wild, mold or lld), `compile_commands.json`, install rules and
packages. A px project works alone, as a monorepo, or as a subproject of any
CMake project.

```
framework/    px itself
template/     the skeleton a new project starts from
cli/          px, the command line (pyproject.toml; installed by install.sh, install.ps1)
tests/        px's own tests (CI)
docs/         the details
```

## Requirements

- CMake 3.28+, Ninja, git, a C++23 compiler.
- Optional: [uv](https://docs.astral.sh/uv/) (installs the `px` command), ccache or sccache, wild, mold or lld, clang-format,
  clang-tidy, a coverage tool ([Coverage](docs/configuration.md#coverage)).

Linux is the primary platform (CI: Ubuntu 24.04, GCC and Clang); Windows
(CI: MSVC and clang-cl, a subset) and macOS (CI: AppleClang) are supported.
On Windows, `px` and `cmake` work from any terminal: when the build would
use `cl` or `clang-cl` and the terminal lacks Visual Studio's compiler
environment, configure takes it from VS's `vcvarsall.bat` (found with
vswhere; VS 2017 or later, or its Build Tools, with "Desktop development
with C++") and bakes it into the build dir
([details](docs/configuration.md#visual-studios-compiler-environment)).

## Install px

The `px` command, through [uv](https://docs.astral.sh/uv/) (installed first
if it's missing):

```sh
curl -fsSL https://github.com/byBretema/px/releases/latest/download/install.sh | sh
```

```powershell
irm https://github.com/byBretema/px/releases/latest/download/install.ps1 | iex
```

Or with uv directly: `uv tool install "git+https://github.com/byBretema/px@v<version>"`.
`px self update` moves it to the latest release. `px docs` lists these docs
and `px docs <topic>` prints one (`px docs migrating`): offline, and those of
the installed release.

## Start a project

```sh
px init hello           # in hello/, which names it ('-' made '_'; no name: the current dir; --name: another)
cd hello
px set-remote git@github.com:me/hello.git   # its git origin (added or replaced)
px new hello            # projects/hello/: an executable
px run hello            # configure, build, run (args after --)
px new util --lib       # projects/util/: a shared lib (or --static, --header, --module)
px new geo --test       # tests/test_geo.cpp: a test (exit code 0 passes)
px test                 # build and run tests/
px build --release --asan   # checks and presets are flags (px build -h)
px user ana             # your preset (compiler, flags): cmake/presets/users/ana.json, px build --preset ana
px -h                   # everything else
```

`px init` copies the template shipped with `px` (no download) and makes it
a git repo (unless it's inside one); a dir that isn't empty is asked about
first (`--force` skips the question), and keeps its own files where the
template has one of the same name (listed, to merge by hand), but for
`cmake/px/`, which is px's. Without `px`: copy `template/` and
rename `myproj` in its `CMakeLists.txt`.

Past `px init`, `px` only triggers plain CMake: `cmake --preset debug`,
`cmake --build --preset debug`, `ctest --preset debug`, or all three as
`cmake --workflow --preset debug`. In a project on another px release than
the installed `px` (another major, or minor in 0.x), `px` runs that
release's: from the copy of it the first configure fetched into `.deps/`
(offline), else through `uvx`.

The first configure fetches px (the release it was made from) into `.deps/`, unless px is
installed or `PX_DIR` points at a px `framework/` dir. The `px` command
installed from that release copies its own there instead (`px init`, or
the first `px` command that configures), so nothing is fetched. A template copy inside
this repo needs `PX_DIR=<repo>/framework`.

## How it works

```
cmake/deps.cmake      third-party deps, one px_import_dependency() block each
projects/<name>/      one target per directory, every source in it compiled
tests/*.cpp           one test per file (tests/common/ shared), or tests/<name>/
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
- [Migrating a project](docs/migrating.md): layout, includes, deps, changed
  defaults, from an existing build.
- [Developing px](docs/developing-px.md): tests, releasing.
- [Changelog](CHANGELOG.md)
