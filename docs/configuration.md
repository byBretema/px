# Configuration

How to choose a build type and a compiler, turn checks on, and change px's
defaults.

## Presets and checks

A preset is a build type: `debug`, `profile` (optimized, with debug info) or
`release`. Checks go on top of any of them:

```sh
px build --release          # another preset (also --profile, --preset <name>)
px build --asan --ubsan     # sanitizers on
px build                    # same preset, same checks: px remembers them
px build --no-asan          # one of them off
px build --fresh            # start again from the defaults
```

Each preset builds in `.build/<preset>/`. Checks stay on in that directory until you
change them or use `--fresh`.

| Flag | Option | Default | |
|---|---|---|---|
| `--strict` | `PX_WARNINGS_AS_ERRORS` | `OFF` | Warnings are errors. |
| `--warnings <level>` | `PX_WARNINGS` | `strict` | `baseline`: only `-Wall -Wextra -Wpedantic` (`/W4`), for code not ready for `strict`. |
| `--asan` | `PX_ENABLE_ASAN` | `OFF` | Out-of-bounds access, use after free, leaks on Linux. |
| `--ubsan` | `PX_ENABLE_UBSAN` | `OFF` | Undefined behaviour: overflow, bad casts, null access. |
| `--tsan` | `PX_ENABLE_TSAN` | `OFF` | Data races. 5 to 15 times slower. |
| `--msan` | `PX_ENABLE_MSAN` | `OFF` | Reads of uninitialized memory. Clang only. |
| `--lsan` | `PX_ENABLE_LSAN` | `OFF` | Leaks only, cheap. |
| `--hardening` | `PX_ENABLE_HARDENING` | `ON` | Stops on memory bugs: [Hardening](#hardening). |
| `--stl-assertions` | `PX_ENABLE_STL_ASSERTIONS` | `OFF` | Standard library bounds checks outside Debug too. |
| `--tidy` | `PX_USE_CLANG_TIDY` | `OFF` | clang-tidy while building: [Static analysis](#static-analysis). |
| `--lto` | `PX_USE_LTO` | `ON` | [LTO](targets.md#lto) in release and profile. |
| `--pch` | `PX_USE_PCH` | `OFF` | [Precompiled headers](targets.md#precompiled-headers). |
| `--deps-warnings` | `PX_DEPS_WARNINGS` | `OFF` | Warnings and messages of your dependencies. |

`--no-<flag>` turns one off: `px build --no-lto`.

`config`, `build`, `run`, `test`, `install`, `package` and `coverage` take these
flags, and also:

| Flag | |
|---|---|
| `-j <jobs>` | Parallel jobs, as a count or a percentage of the cores. The default is `80%`, or `PX_JOBS` from the environment. |
| `-k` | Go on after errors, to see them all. Not for `config` and `coverage`. |

What goes after `--` is for the tool px runs:

```sh
px build -- -v                             # Ninja
px test -- --output-junit junit.xml        # ctest
px run app -- --input data.txt             # your program
```

With a single executable in the project, `px run` needs no name.

With plain CMake, use the options:

```sh
cmake --preset debug -D PX_ENABLE_ASAN=ON
```

## Options

Set these with `-D`, in a preset, or [as your project's default](#customizing). The
checks above are options too.

| Option | Default | |
|---|---|---|
| `PX_COMPILER_CACHE` | `auto` | `auto`, `ccache`, `sccache` or `none`: [Compiler cache](#compiler-cache). |
| `PX_LINKER` | `auto` | `auto`, `default`, `wild`, `mold` or `lld`: [Linker](#linker). |
| `PX_USE_COMPILE_COMMANDS` | `ON` | Writes `compile_commands.json` in the project root. |
| `PX_ENABLE_COVERAGE` | `OFF` | Adds the `coverage` target: [Coverage](#coverage). |
| `PX_DEPS_DIR` | `.deps/` | Where dependencies are fetched. Also from the environment. |
| `PX_DEPS_BUILD_TYPE` | your build type | Build type of the dependencies: [Deps build as your project](dependencies.md#deps-build-as-your-project). |
| `PX_DEPS_MIRROR` | none | Other servers to fetch from: [Mirrors](dependencies.md#mirrors). Also from the environment. |
| `PX_DEPS_LOCK` | `cmake/deps.lock` | The [lock file](dependencies.md#lock-file). Empty: none. |
| `PX_MSVC_ENV` | `ON` | Windows: finds [Visual Studio's compiler environment](#visual-studios-compiler-environment). |
| `PX_DIR` | none | A px `framework/` directory to use. Also from the environment. |
| `PX_GIT_REPOSITORY`, `PX_GIT_TAG` | px's repo and release | Where px is fetched from: [Which px a project loads](project.md#which-px-a-project-loads). |

clangd and other tools find `compile_commands.json` without setup. Each build updates
it, of one target too, so it has the flags of the preset you last built. It lists
only your sources.

If you configure with plain `cmake -B build` and give no build type, px uses the
same one as `profile`. With MSVC and clang-cl it is Debug, which is CMake's own
default.

## Choosing the compiler

```sh
px build --clang             # in .build/debug-clang/
px test --gcc --release      # in .build/release-gcc/
px build --msvc              # Windows only
```

Each compiler has its own build directory, so switching between them rebuilds
nothing. px keeps using the last one. `--release`, `--profile` and
`--preset debug` without a compiler flag go back to the default one.

Without these flags, CMake chooses: `CC` and `CXX` from the environment, or else the
system's default.

- `--clang` means `clang-cl` on Windows. If it isn't on `PATH`, px takes Visual
  Studio's, from its "C++ Clang tools" component.
- If `clang++` or `g++` isn't on `PATH`, px takes the newest one with a version in its
  name (`clang++-19`, `g++-14`). On macOS, `--gcc` needs one of these, because `g++`
  there is Apple's Clang.
- The flag adds a preset such as `debug-clang` to `CMakeUserPresets.json`, which git
  ignores. `cmake --preset debug-clang` and your IDE can use it too. If you already
  have a preset with that name, px uses yours.

## Personal presets

Settings only you need, such as a Qt directory, a compiler or a px checkout, go in
your own presets:

```sh
px user ana
px build --preset ana
```

`px user ana` writes two files:

- `cmake/presets/users/ana.json`, with an `ana` preset based on `debug`. Commit it, so
  you have it on every machine.
- `CMakeUserPresets.json`, which includes the first one. Git ignores it. On another
  machine, run `px user ana` again to create it.

Then edit your file. For example:

```json
{
  "version": 8,
  "include": ["../../../CMakePresets.json"],
  "configurePresets": [
    { "name": "ana", "inherits": "debug",
      "cacheVariables": { "PX_DIR": "/home/ana/src/px/framework" } },
    { "name": "ana-asan", "inherits": "debug",
      "cacheVariables": { "PX_ENABLE_ASAN": "ON", "PX_ENABLE_UBSAN": "ON" } },
    { "name": "ana-qt", "inherits": "debug",
      "cacheVariables": { "CMAKE_PREFIX_PATH": "C:/Qt/6.12.1/msvc2022_64" } }
  ]
}
```

- Start preset names with yours. Two included files can't have a preset with the same
  name.
- Paths can use `$env{HOME}` and `${sourceDir}`.
- Each preset has its own build directory, so one per Qt version or compiler lets you
  switch without rebuilding.
- `px build` and `px test` need only the configure preset. For
  `cmake --build --preset` and some IDEs, add a build and a test preset too, like the
  ones `px user` writes for `ana`.

## Customizing

You change px from your project, never by editing `cmake/px/`. Most settings go in the
root `CMakeLists.txt`, before `px_post_project()`:

```cmake
px_pre_project(PX_VERSION x.y)
project(myproj VERSION 0.1.0 DESCRIPTION "")

set(PX_CXX_STANDARD 20)        # default: 23
set(PX_WARNINGS baseline)      # this project's default for a px option
set(PX_EXTRA_WARNINGS -Wno-shadow)

px_post_project()
```

| What | Where |
|---|---|
| `PX_CXX_STANDARD` | Before `px_post_project()`. |
| Your default for a `PX_*` option | Before `px_post_project()`. `-D` and `px` flags still win. Set later, it has no effect, and configure warns. |
| `PX_EXTRA_WARNINGS`: flags added after px's, so they can also turn one off | Before the targets it is for: in the root, or in one target's `CMakeLists.txt` before its `px_make_*`. |
| `CMAKE_RUNTIME_OUTPUT_DIRECTORY`, `CMAKE_LIBRARY_OUTPUT_DIRECTORY`, `CMAKE_ARCHIVE_OUTPUT_DIRECTORY` | Before `px_post_project()`. |
| `CMAKE_INSTALL_RPATH` | Before `px_post_project()`. |
| Variables a `find_package` needs | At the top of `cmake/deps.cmake`. |
| Other CMake variables px sets, such as `CMAKE_CXX_VISIBILITY_PRESET` | After `px_post_project()`. For LTO, use [px's own settings](targets.md#lto). |
| `CPACK_*` | Before `px_setup_export()`. |
| One target | After its `px_make_*`, with [`${PX_TARGET}`](targets.md#changing-a-target-further). |

`px_post_project()` runs `cmake/deps.cmake`. Variables you set there also reach
`projects/`.

### When a default changes

If you change a default in `CMakeLists.txt`, or a new px changes one, existing build
directories follow it. A value you set with `-D` or a flag stays. Configure prints a
warning with both:

```
px <old> -> <new>, option defaults changed for this build dir:
  PX_USE_PCH -> 'ON' (its default changed from 'OFF': followed)
  PX_USE_LTO -> 'OFF' (yours, kept: its default is now 'ON': -D PX_USE_LTO=ON follows it)
```

### Output directories

Executables and DLLs go to `<build>/bin`, and libraries to `<build>/lib`. It is the
same layout as when installed, so an app that looks for files next to its executable
finds them in both. To move one target:

```cmake
set_target_properties(${PX_TARGET} PROPERTIES RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/tools)
```

## Sanitizers

Sanitizers find bugs while your program runs. They check your targets, not your
dependencies: see
[what that misses](dependencies.md#sanitizers-and-dependencies).

| | Compilers | Can't be combined with |
|---|---|---|
| ASan | All | TSan, MSan |
| UBSan | GCC, Clang, clang-cl | |
| TSan | GCC, Clang | ASan, MSan, LSan |
| MSan | Clang | ASan, TSan, LSan |
| LSan | GCC, Clang | TSan, MSan |

Configure stops if the compiler can't do what you ask.

- **TSan** may stop at startup with "unexpected memory mapping" on recent Linux
  kernels. Run `sudo sysctl vm.mmap_rnd_bits=28`, or start the program with
  `setarch -R <exe>`.
- **MSan** gives false positives for memory written by dependencies and the standard
  library.
- **LSan** is already part of ASan on Linux.
- **ASan on Windows** needs its DLL. px copies it next to each executable.
- **ASan with clang-cl** builds everything with the release runtime (`/MD`), even in
  Debug, because it doesn't work with the debug one.

## Hardening

Hardening makes a memory bug stop the program with a message, such as
`*** buffer overflow detected ***`, instead of running on with bad data. It costs 0
to 3%, and Linux distributions build their packages with the same flags. It is on by
default. `px build --no-hardening` turns it off.

With GCC and Clang, px adds what the compiler supports from:

- Stack protection: `-fstack-protector-strong`, `-fstack-clash-protection`.
- Control-flow protection: `-fcf-protection` (x86), `-mbranch-protection=standard`
  (ARM64).
- Read-only relocations on Linux: `-z relro -z now`.
- `_FORTIFY_SOURCE` in optimized builds without sanitizers.
- Standard library checks in Debug, such as the bounds of `operator[]`.
  `--stl-assertions` turns them on in every build.

MSVC already does the equivalent by default.

## Formatting

```sh
px format           # clang-format over projects/ and tests/
px format --check   # fails on unformatted files (CI)
```

The style is in `.clang-format`. Its `# clang-format-version: <version>` line says
which clang-format to use, because each one formats a little differently. px warns
about another version, and stops if yours has an older major version.

px looks for `clang-format-<major>`, then `clang-format`, then the newest
`clang-format-<n>`. `CLANG_FORMAT=<path>` in the environment picks one.

## Static analysis

```sh
px build --tidy             # clang-tidy on each of your files as it compiles
px build --tidy --strict    # its findings are errors (CI)
```

The checks are in `.clang-tidy`. Only your code in `projects/` and `tests/` is
checked. Builds are slower while it is on.

To ignore a finding, add `// NOLINT(<check>)` to its line.

px looks for the `clang-tidy-<n>` of your Clang version, then `clang-tidy`, then the
newest `clang-tidy-<n>`. `CLANG_TIDY=<path>` in the environment picks one.

## Coverage

```sh
px coverage
```

It builds in `.build/coverage/`, runs the tests, and prints which lines of your
executables and libraries they ran. The HTML report is
`.build/coverage/coverage/html/index.html`.

| Compiler | Tool to install |
|---|---|
| Clang, clang-cl | `llvm-cov` and `llvm-profdata`, of the same version |
| Apple's Clang | None: Xcode has them |
| GCC | [gcovr](https://gcovr.com) 8.4+: `pip install gcovr` |
| MSVC | [OpenCppCoverage](https://github.com/OpenCppCoverage/OpenCppCoverage): `choco install opencppcoverage` |

With Clang, an executable that no test runs is missing from the report.

With plain CMake, configure with `-D PX_ENABLE_COVERAGE=ON`, then
`cmake --build <dir> --target coverage`. The project needs `px_setup_testing()`, as
the template has.

## Crashes

```sh
px crash app                # why app crashed last, and where
px crash app --debug        # open that crash in a debugger
px crash app --dumps on     # Windows, admin shell: keep full dumps (off: --dumps off)
```

| System | What you need |
|---|---|
| Linux | `systemd-coredump`, and gdb for `--debug`. |
| Windows | Nothing for the basic report. For a stack, turn dumps on and install the Windows SDK's Debugging Tools. `--debug` opens the dump in WinDbg or Visual Studio. |
| macOS | Nothing. There are no core dumps, so `--debug` doesn't work: run the program in `lldb`. |

## Compiler cache

A compiler cache reuses what it compiled before. With `PX_COMPILER_CACHE=auto`, px
takes the first one it finds: ccache, then sccache.

- If sccache has remote storage in the environment (`SCCACHE_BUCKET`,
  `SCCACHE_GHA_ENABLED`, `SCCACHE_REDIS_ENDPOINT` and others), it goes first.
- With `ccache` or `sccache`, configure stops if it isn't found.
- A `CMAKE_<LANG>_COMPILER_LAUNCHER` that you set wins.
- The cache uses its own directory and settings, such as `CCACHE_DIR`.
- With MSVC and clang-cl, debug info goes inside the object files (`/Z7`), because
  the default can't be cached. Set `CMAKE_MSVC_DEBUG_INFORMATION_FORMAT` to change it.

## Sharing the cache across worktrees

By default, a second worktree or clone of a project can't reuse what the first one
compiled, because the cache keeps absolute paths. To share it with ccache:

1. Set the directory that holds your worktrees in `ccache.conf`:

   ```ini
   base_dir = /home/ana/src
   ```

2. For debug builds, add this to your [personal preset](#personal-presets):

   ```json
   { "name": "ana", "inherits": "debug",
     "cacheVariables": {
       "CMAKE_C_FLAGS": "-fdebug-prefix-map=${sourceDir}=.",
       "CMAKE_CXX_FLAGS": "-fdebug-prefix-map=${sourceDir}=." } }
   ```

The price is relative paths in compiler messages, `__FILE__` and debug info. Start the
debugger in the worktree's root. Don't add Clang's `-fdiagnostics-absolute-paths`: the
messages would name the worktree that compiled the file first.

With sccache, set `SCCACHE_BASEDIRS` to the root of every worktree, separated by
colons, before its server starts.

## Linker

On Linux, `PX_LINKER=auto` takes the first of wild, mold and lld that works with your
compiler, or else the compiler's own. `default` always uses the compiler's own. With
`wild`, `mold` or `lld`, configure stops if it doesn't work.

A linker you choose with `CMAKE_LINKER_TYPE`, `-fuse-ld=`, `--ld-path=` or `LDFLAGS`
wins. On Windows and macOS, px keeps the system's.

### Fewer links while editing

On Linux and macOS, a change in a SHARED library links again everything that uses it.
To avoid it, add this to your personal preset:

```json
{ "name": "ana", "inherits": "debug",
  "cacheVariables": { "CMAKE_LINK_DEPENDS_NO_SHARED": "ON" } }
```

Keep it off in CI, because it can hide mistakes. If you remove a function that
something still uses, that fails when it runs instead of when it links. Files made by
running one of your own programs also aren't updated when only a library changed.

## Visual Studio's compiler environment

On Windows, Ninja needs settings that only a Developer PowerShell or Command Prompt
has. In any other terminal, px gets them from Visual Studio when it configures, so
`px` and `cmake` work there too.

You need Visual Studio 2017 or later, or its Build Tools, with "Desktop development
with C++".

- px does this for `cl` and `clang-cl`, or when no compiler is on `PATH`. It leaves
  others, such as MinGW's `g++`, alone.
- With plain `cmake`, `clang-cl` must be on `PATH`, or named by its full path. `px build
  --clang` finds it.
- After a Visual Studio update, configure may tell you to run again with `--fresh`.
- To build for another architecture, use a Developer prompt for it.
- `-D PX_MSVC_ENV=OFF` turns this off.

## Accents in paths

Projects under a path such as `C:\Users\José\app` build normally. On Windows, there are
some differences:

- `PX_COMPILER_CACHE=auto` uses no cache, because ccache can crash there and sccache
  can miss changes in headers. To use ccache 4.12 or later anyway, set
  `-D PX_COMPILER_CACHE=ccache`.
- If only your user folder has the accent, ccache older than 4.11 crashes. px then
  builds without it. Update ccache to use it.
- With `cl` and plain `cmake`, run `chcp 65001` first. Otherwise every build compiles
  everything again. Configure warns when you need it, and `px` commands do it for you.

## Multi-config generators

px's presets use Ninja, with one build type per directory. If you use Ninja
Multi-Config, Visual Studio or Xcode instead:

- Dependencies build in each configuration, and `PX_DEPS_BUILD_TYPE` does nothing.
- `ctest` needs `-C <config>`.
- Install each configuration in its own directory:
  `cmake --install <build> --config <config> --prefix <dir>`. In the same one, they
  overwrite each other.
- `px run` runs the configuration `cmake --build` builds by default.
- `compile_commands.json` is written only with Ninja and Makefiles.
