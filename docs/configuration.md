# Configuration

## Presets and checks

Presets are the build types: `debug`, `profile` (RelWithDebInfo) and
`release`. Select one with `px build --release` (`--profile`,
`--preset <name>`); `px` then remembers the last configured preset. The build goes to `.build/<preset>/`.
Plain `cmake -B build` with no `CMAKE_BUILD_TYPE` gets RelWithDebInfo, as
`profile`: optimised, with debug info for crash stack traces (a top-level
px project only; a parent's choice, even empty, is left alone). With MSVC
and clang-cl, CMake itself picks Debug there, which px keeps.

Checks are options on top of any preset: sanitizers, warnings as errors, the
warning level.

| `px` | CMake | |
|---|---|---|
| `--strict` | `-D PX_WARNINGS_AS_ERRORS=ON` | Warnings are errors (what CI uses). |
| `--warnings baseline` | `-D PX_WARNINGS=baseline` | Only `-Wall -Wextra -Wpedantic` (`/W4`), for code being brought up to px's set; `--warnings strict` (the default) goes back. |
| `--asan` | `-D PX_ENABLE_ASAN=ON` | Out-of-bounds access, use-after-free, leaks on Linux. |
| `--ubsan` | `-D PX_ENABLE_UBSAN=ON` | Undefined behaviour: overflow, bad casts, null access. |
| `--tsan` | `-D PX_ENABLE_TSAN=ON` | Data races. 5-15x slower. |
| `--msan` | `-D PX_ENABLE_MSAN=ON` | Reads of uninitialized memory. Clang only. |
| `--lsan` | `-D PX_ENABLE_LSAN=ON` | Leaks only, cheap. |
| `--no-hardening` | `-D PX_ENABLE_HARDENING=OFF` | Hardening is on by default, see below. |
| `--stl-assertions` | `-D PX_ENABLE_STL_ASSERTIONS=ON` | Standard library bounds checks in every config, not only Debug. |
| `--no-lto` | `-D PX_USE_LTO=OFF` | LTO is on in release and profile by default; one target: `LTO OFF` on its `px_make_*` (STATIC libs: off unless `LTO ON`). |
| `--tidy` | `-D PX_USE_CLANG_TIDY=ON` | clang-tidy while building, see [Static analysis](#static-analysis). |
| `--deps-warnings` | `-D PX_DEPS_WARNINGS=ON` | Deps' own compiler warnings and configure messages, hidden by default (changing it rebuilds them). |
| `--pch` | `-D PX_USE_PCH=ON` | Precompiled headers of targets with `PCH` ([Targets](targets.md)): for cold builds (CI). |

```sh
px build --asan --ubsan    # = cmake --preset debug -D PX_ENABLE_ASAN=ON -D PX_ENABLE_UBSAN=ON
px build                   # same checks: the build dir keeps them
px build --no-asan         # ASan off, UBSan still on
```

`config`, `build`, `run`, `test`, `install`, `package` and `coverage` take
them, plus `--fresh` (reconfigure from scratch) and `-j` (jobs: a count, or
a percent of the cores; default `80%`, or `PX_JOBS`). The building ones also
take `-k` (`--keep-going`: build on after errors, to see them all; Ninja and
Makefiles, other generators take their own flag after `--`). After
`--`, `px build` passes args to the build tool (Ninja), `px test` to ctest
(`px test -- --output-junit junit.xml`), `px run` to the program.

As with any `-D`, a check stays in the build dir's cache until set again
(`--fresh` clears them all). The configure log prints the active ones
(`Sanitizers ->`, `Warnings ->`). In an IDE, set them in its CMake cache
editor or in your personal presets.

## Choosing the compiler

```sh
px build --clang             # preset debug-clang, built in .build/debug-clang/
px test --gcc --release      # release-gcc
px build --msvc              # Windows
```

- Without a flag, the last configured preset is used again, with its
  compiler. A preset that names none (`debug`, `profile`, `release`) gets
  CMake's choice at its first configure: `CC`/`CXX` from the environment,
  else the system's default (`cc`/`c++` on Linux, usually GCC; Apple's Clang
  on macOS; `cl` on Windows). The build dir then keeps it.
- The flag makes a preset `<preset>-<compiler>` that sets `CC` and `CXX`, in
  this machine's `CMakeUserPresets.json` (ignored by git), the first time;
  one of that name you already have is used as it is. Plain
  `cmake --preset debug-clang` and IDEs see it too. A compiler set by the
  preset it inherits (`CMAKE_CXX_COMPILER`, a toolchain file) wins.
- One build dir per compiler, as CMake can't change a build dir's compiler:
  switching back and forth rebuilds nothing.
- `px build --gcc` after `--clang` stays on the same build type.
  `--release`, `--profile` and `--preset debug` alone go back to the presets
  without a compiler.
- `--clang` is `clang-cl` on Windows, Visual Studio's when none is on `PATH`
  (its "C++ Clang tools" component). Where `clang++` or `g++` isn't on
  `PATH`, the newest versioned one is taken (`clang++-19`, Homebrew's
  `g++-14`; macOS's own `g++` is Apple's Clang, so it never counts as GCC).

## Personal presets

Settings only you need (a sanitizer preset, a Qt kit, a compiler, `PX_DIR`
for a px checkout, a vcpkg toolchain) go in presets of your own, in a file
committed with the project, so they follow you to every clone and machine:

```sh
px user ana
```

writes `cmake/presets/users/ana.json` (if missing; commit it), with an `ana`
preset inheriting `debug` (configure, build and test), and this machine's `CMakeUserPresets.json`
(ignored by git, CMake reads it next to `CMakePresets.json`) that includes it.
On another machine, `px user ana` writes only the include. Edit the file as
any presets file; it includes `../../../CMakePresets.json`, so its presets
inherit px's:

```json
{
  "version": 8,
  "include": ["../../../CMakePresets.json"],
  "configurePresets": [
    { "name": "ana", "inherits": "debug",
      "cacheVariables": { "PX_DIR": "/home/ana/src/px/framework" } },
    { "name": "ana-asan", "inherits": "debug",
      "cacheVariables": { "PX_ENABLE_ASAN": "ON", "PX_ENABLE_UBSAN": "ON" } },
    { "name": "ana-qt612", "inherits": "debug",
      "cacheVariables": { "CMAKE_PREFIX_PATH": "C:/Qt/6.12.1/msvc2022_64" } }
  ]
}
```

Name them after you: every person's file is in the repo, but read only where
a `CMakeUserPresets.json` includes it, and two included files can't hold the
same preset name. Paths can use `$env{HOME}` or `${sourceDir}`; a value that
differs per machine stays in the environment instead.

`px` reads `PX_DIR` and `PX_DEPS_DIR` as the chosen preset's configure sees
them (its `cacheVariables`, else its `environment`, else the environment),
so plain `cmake --preset ana`, an IDE and `px build --preset ana` load the
same px.

Each preset builds into `.build/<name>/`, so switching to it and back rebuilds
nothing: one per toolchain (a Qt version, a compiler through `"environment":
{ "CC": "clang", "CXX": "clang++" }`) keeps a build dir per kit, as Qt
Creator's do. A configure entry is enough for `px build --preset <name>`
and `px test`: without a build or test preset of that name, px uses the
preset's build dir. Plain `cmake --build --preset` and IDEs that run build
presets need them added for each configure preset you add (`"buildPresets":
[{ "name": "ana-qt612", "configurePreset": "ana-qt612" }]`, the same for
`testPresets`, inheriting `test-base`), as `px user` does for its first.

## Sanitizers, hardening and options

Sanitizers instrument the project's own targets, not its deps:
- TSan (data races) can't be combined with ASan, MSan or LSan, and misses
  races inside deps. On kernels with high ASLR entropy, older TSan runtimes
  abort at startup with "unexpected memory mapping": lower it
  (`sudo sysctl vm.mmap_rnd_bits=28`) or run with ASLR off
  (`setarch -R <exe>`);
- MSan (uninitialized reads) is Clang only and can't be combined with ASan
  or LSan. Values written by uninstrumented code (deps, the standard
  library) count as uninitialized, so expect false positives;
- LSan (leaks) is already part of ASan on Linux; alone it is the cheap
  leak-only check;
- Windows: MSVC has ASan only, clang-cl ASan and UBSan. ASan turns
  incremental linking off for own targets, adds debug info in every config
  (`/Z7`, for its reports), turns the STL's container overflow checks off
  (deps build without ASan, and every object must agree), and copies its runtime DLL
  (`clang_rt.asan_dynamic-<arch>.dll`) next to each exe, so they also run
  outside a developer prompt. Clang's ASan rejects the debug CRT, so with
  clang-cl an ASan build uses the release CRT (`/MD`, or `/MT` if
  `CMAKE_MSVC_RUNTIME_LIBRARY` asks for the static one) for the whole tree,
  deps included; the configure log shows it (`CRT ->`).

Combinations the compilers reject fail at configure.

Hardening (on by default, own targets only) makes a memory bug abort with a
message on stderr (`*** buffer overflow detected ***`, `stack smashing
detected`), instead of running on with corrupted memory. It costs about
0-3%, and matches what Linux distros build their packages with:
- `-fstack-protector-strong`, `-fstack-clash-protection`, `-fcf-protection`
  (x86) or `-mbranch-protection=standard` (AArch64), and `-z relro -z now`
  on ELF, where the toolchain supports them;
- `_FORTIFY_SOURCE=3` in optimized builds without sanitizers (they check
  the same calls), `2` where the toolchain can't take 3 without a warning
  (GCC before 12 with glibc 2.34+), not on MinGW;
- standard library assertions (`_GLIBCXX_ASSERTIONS`, libc++'s fast
  hardening mode) in Debug: bounds checks on `operator[]`, `front()`, ...
  They also abort on bugs that seemed to work, so they are opt-in for
  other builds (`px build --stl-assertions`);
- nothing on MSVC: `/GS`, `/DYNAMICBASE` and `/NXCOMPAT` are its defaults.

When an exe crashes, the OS keeps a record of it:

```sh
px crash app                # cause and stack of app's last crash
px crash app --debug        # that crash in a debugger
px crash app --dumps on     # Windows, admin shell: keep full dumps (off: `--dumps off`)
```

- Linux: systemd-coredump (`coredumpctl info` / `debug`, gdb). Without it,
  install `systemd-coredump`.
- Windows: WER. `px crash` shows its report (exception code, faulting
  module); with dumps on (in `.build/crashes/`), the stack through `cdb`
  (Windows SDK Debugging Tools), and `px crash <exe> --debug` opens the
  dump in WinDbg or Visual Studio.
- macOS: the system's crash report (`~/Library/Logs/DiagnosticReports/`).
  It keeps no core dumps, so for a debugger run the exe under `lldb`.

Options, settable with `-D` or in a preset:

| Option | Default | |
|---|---|---|
| `PX_COMPILER_CACHE` | `auto` | `auto`: sccache when its remote storage is set in the environment (`SCCACHE_BUCKET`, `SCCACHE_GHA_ENABLED`, `SCCACHE_REDIS_ENDPOINT`, ...: CI, a team cache), else the first of ccache, sccache found, else none (on Windows, none under a path with accents: "Accents in paths", below); `ccache`, `sccache` (not found: configure stops) or `none`. Each keeps its own cache dir and config (`CCACHE_DIR`, `ccache.conf`; `SCCACHE_*`). px sets no path settings, so worktrees and clones miss each other's objects unless you opt in ("Sharing the cache across worktrees", below). With MSVC or clang-cl, debug info goes in the objects (`/Z7`, unless `CMAKE_MSVC_DEBUG_INFORMATION_FORMAT` is set): `/Zi`'s shared PDB can't be cached. A compiler launcher the project, toolchain or environment sets (`CMAKE_<LANG>_COMPILER_LAUNCHER`: distcc) wins. |
| `PX_USE_COMPILE_COMMANDS` | `ON` | `compile_commands.json` at the root. |
| `PX_LINKER` | `auto` | The linker when the project, toolchain or environment sets none (`CMAKE_LINKER_TYPE`, `-fuse-ld=` or `--ld-path=` in the flags, `LDFLAGS`): `auto` takes the first of wild, mold and lld that links here (LTO objects with plain ones too, when the build uses LTO: lld can't link GCC's, wild 0.10 not always), else the compiler's own; `default` is the compiler's own; `wild`, `mold` or `lld` that one, or configure stops. Linux and other ELF platforms only: Windows and macOS keep the toolchain's. |
| `PX_ENABLE_ASAN`, `PX_ENABLE_UBSAN`, `PX_ENABLE_TSAN`, `PX_ENABLE_MSAN`, `PX_ENABLE_LSAN` | `OFF` | Sanitizers, see above. Libs pass the sanitizer link flag on to whatever links them. |
| `PX_WARNINGS_AS_ERRORS` | `OFF` | Warnings as errors (`px build --strict`). |
| `PX_WARNINGS` | `strict` | `baseline`: the common warnings only (`px build --warnings baseline`). |
| `PX_ENABLE_HARDENING` | `ON` | Hardening, see above (`px build --no-hardening`). |
| `PX_ENABLE_STL_ASSERTIONS` | `OFF` | Standard library assertions beyond Debug (`px build --stl-assertions`). |
| `PX_USE_CLANG_TIDY` | `OFF` | clang-tidy on own targets while building (`px build --tidy`), see [Static analysis](#static-analysis). |
| `PX_ENABLE_COVERAGE` | `OFF` | Coverage instrumentation and the `coverage` target (`px coverage`), see [Coverage](#coverage). |
| `PX_USE_LTO` | `ON` | LTO in Release and RelWithDebInfo, when supported (`px build --no-lto`). |
| `PX_USE_PCH` | `OFF` | Precompiled headers of targets with `PCH` (`px build --pch`); ccache is told to cache their compiles. |
| `PX_DEPS_DIR` | `.deps/` | Where dependency sources live (or `$PX_DEPS_DIR`). |
| `PX_DEPS_MIRROR` | empty | Fetch deps from mirrors: `<url prefix>=<mirror prefix>;...` (or `$PX_DEPS_MIRROR`); [Mirrors](dependencies.md#mirrors). |
| `PX_DEPS_BUILD_TYPE` | empty: the project's | Build type of dependencies (`Release` for faster deps under a Debug project: [Deps build as your project](dependencies.md#deps-build-as-your-project)). On Windows they keep the project's CRT (`/MDd` in Debug): MSVC can't link objects of two CRTs. |
| `PX_DEPS_WARNINGS` | `OFF` | Deps' own compiler warnings (`-w`, `/w`; MSVC: their own warning levels removed first) and configure messages (only errors shown), hidden by default. |
| `PX_DIR` | empty | px `framework/` dir to use (or `$PX_DIR`); empty: installed or fetched. |
| `PX_GIT_REPOSITORY`, `PX_GIT_TAG` | px repo, `v<__px_version>` (`cmake/px/px.cmake`) | px to fetch when not found. |

`compile_commands.json` is copied to the repo root on every build, so clangd
works with no setup. It lists your sources only: deps' headers resolve
through your targets' flags, and their sources aren't indexed.

The presets use Ninja. With a multi-config generator of your own (Ninja
Multi-Config, Visual Studio, Xcode):
- deps build in each config, and `PX_DEPS_BUILD_TYPE` is ignored;
- `ctest` needs `-C <config>`;
- install one config per prefix (`cmake --install <build> --config <config>
  --prefix <dir>`): there is no debug postfix, so configs installed into one
  prefix overwrite each other's files;
- `compile_commands.json` (Ninja only) lists each file once per config;
  clangd uses the first;
- `px run` runs the config `cmake --build` builds by default
  (`CMAKE_DEFAULT_BUILD_TYPE`, else the first configured).

## Customizing

Everything is set from your project, never by editing px. The root
`CMakeLists.txt` runs in this order: `px_pre_project()`, `project()`, then
`px_post_project()`, which sets the toolchain and checks, runs
`cmake/deps.cmake` (so a variable a `find_package` there needs, such as Qt's
`QT_NO_PRIVATE_MODULE_WARNING`, is set at its top or before
`px_post_project()`; it runs in the root's scope, so its variables, such as
an SDK dir, reach `projects/`), then sets the defaults of your targets. Then:

- The options above: `-D`, or a preset's `cacheVariables`. A project's own
  default: a plain `set(PX_WARNINGS baseline)` before `px_post_project()`.
  A build dir's first configure takes it, and `-D` and `px`'s flags
  (`--warnings strict`) still win. A changed default (yours, or a new px's)
  reaches a build dir that still has the old one; a value set by `-D` or a
  flag stays. One warning lists both on the configure that finds the
  change, with the px versions when px changed:

  ```
  px <old> -> <new>, option defaults changed for this build dir:
    PX_USE_PCH -> 'ON' (its default changed from 'OFF': followed)
    PX_USE_LTO -> 'OFF' (yours, kept: its default is now 'ON': -D PX_USE_LTO=ON follows it)
  ```

  Set after
  `px_post_project()`, it comes too late and is warned at the end of
  configure.
- In the root `CMakeLists.txt`, before `px_post_project()`:
  - `PX_CXX_STANDARD` (default 23);
  - output dirs and `CMAKE_INSTALL_RPATH`: px only sets them when you
    haven't. px's are `<build>/bin` for exes and DLLs
    (`CMAKE_RUNTIME_OUTPUT_DIRECTORY`) and `<build>/lib` for shared and static
    libs (`CMAKE_LIBRARY_OUTPUT_DIRECTORY`, `CMAKE_ARCHIVE_OUTPUT_DIRECTORY`),
    deps' included, so DLLs sit next to exes on Windows. That is also the
    installed layout, so an app that looks next to its exe (for plugins, or
    a launcher) finds there what it finds once installed. The configure log
    shows them (`Output dirs:`). One target elsewhere:
    `set_target_properties(<target> PROPERTIES RUNTIME_OUTPUT_DIRECTORY ...)`.
- `PX_EXTRA_WARNINGS`: flags added after px's warnings on every target made
  after it is set, so they can also turn one off (`-Wno-shadow`). Set it in
  the root, or in one target's `CMakeLists.txt` before its `px_make_*`.
- `CPACK_*` (`CPACK_GENERATOR`, ...): anywhere before `px_setup_export()`.
- After `px_post_project()`, any variable px sets for your targets can be set
  again (`set(CMAKE_CXX_VISIBILITY_PRESET default)`). LTO is the exception:
  px sets it on each target, so use `PX_USE_LTO` or `LTO ON|OFF`.
- After a `px_make_*`, plain `target_*` calls on it through `${PX_TARGET}`,
  which it sets to the real target name: `<project>_<name>` for libs
  (`myproj_util`) and for exes in a nested project, the name otherwise. A
  plain name breaks once the project is a subproject.

## Fewer links while editing

On Linux and macOS, editing a SHARED lib's code links again every exe, test
and lib that uses it. A CMake variable turns that off, in Debug too; in your
personal preset:

```json
{ "name": "ana", "inherits": "debug",
  "cacheVariables": { "CMAKE_LINK_DEPENDS_NO_SHARED": "ON" } }
```

px leaves it off, as it can hide mistakes: a function removed from the lib
while something still uses it fails when that runs, not when it links, and
files your build makes by running one of its own exes aren't made again when
only a lib of that exe changed. Keep it off in CI. Windows links a DLL's users
again only when its import lib changed, with or without it.

## Sharing the cache across worktrees

A compiler cache keys objects on the compiler's command line, which holds
absolute paths: by default, a second worktree or clone of a project misses
every object the first built. Sharing them takes relative paths, which then
show everywhere the compiler writes a path: diagnostics read
`../../projects/app/main.cpp:3:7`, `__FILE__` (so `assert` messages) is
relative to the build dir, and so is debug info. Opt in with ccache's own
config (`ccache.conf`), set once for the dir holding your worktrees:

```ini
base_dir = /home/ana/src
```

and, for debug builds (`-g`), a prefix map per worktree in your personal
preset, so debug info names files relative to the worktree root (start the
debugger there):

```json
{ "name": "ana", "inherits": "debug",
  "cacheVariables": {
    "CMAKE_C_FLAGS": "-fdebug-prefix-map=${sourceDir}=.",
    "CMAKE_CXX_FLAGS": "-fdebug-prefix-map=${sourceDir}=." } }
```

`px build` logs ccache's `base_dir` on its `Compiler cache ->` line. With
sccache, `SCCACHE_BASEDIRS` (every worktree's root, colon-separated) is read
by its server: set it before the server starts. Don't add Clang's
`-fdiagnostics-absolute-paths` on top: a hit replays the warnings stored with
the object, naming the worktree that built it.

## Accents in paths

A project under a path with non-ASCII characters (`C:\Users\José\app`) builds
as any other. On Windows:

- `PX_COMPILER_CACHE=auto` takes no compiler cache, as configure logs: ccache
  can crash on such paths and sccache can miss header edits.
  `-D PX_COMPILER_CACHE=ccache` takes it anyway (4.12 or later).
- With the accent only in your user folder (`C:\Users\José`, the project in
  `D:\app`), `auto` still takes ccache if it runs. ccache keeps its cache and
  config in that folder, and before 4.11 it crashes there on any call: configure
  tries `ccache --version`, and if that fails logs it and builds without it.
  Update ccache to have the cache back.
- With `cl`, Ninja needs the console in UTF-8 to follow headers, else it
  rebuilds everything each time. `px` commands switch it while they run; before
  a plain `cmake --preset` and `cmake --build`, run `chcp 65001` (configure
  warns when it's needed).

## Visual Studio's compiler environment

Ninja on Windows needs what VS's `vcvarsall.bat` sets: `cl`, `link`, `rc`
and `mt` on `PATH`, and `INCLUDE`, `LIB` and `LIBPATH`. A Developer
PowerShell or Command Prompt has it; any other terminal doesn't. So when
configure finds none of it (`INCLUDE` unset), and the compiler is `cl` or
`clang-cl` (`CMAKE_CXX_COMPILER`, `CC`/`CXX`), or none is named and none is
on `PATH`, px:

- finds the newest VS with C++ tools for the host (x64, arm64 or x86) with
  vswhere, and runs its `vcvarsall.bat` once for the build dir;
- gives that environment to the configure (CMake's compiler search and
  checks);
- bakes it into the build: `INCLUDE` as system include dirs, `LIB` and
  `LIBPATH` as `/LIBPATH:` link flags, so `cmake --build` and `px build`
  work from the same plain terminal, and so does an IDE running Ninja.

The `Toolchain` log says so (`Compiler environment -> vcvarsall x64 (...)`).

- A compiler other than `cl`/`clang-cl` named or first on `PATH` (MinGW's
  `g++`, `clang++`) is left alone, as are Visual Studio generators (they
  set this up themselves) and a Developer prompt's environment.
- `clang-cl` itself must be on `PATH` or named by full path: vcvarsall
  doesn't add VS's LLVM.
- After a VS update moves its toolset, configure says so: reconfigure with
  `--fresh`.
- Another target architecture: a Developer prompt for it. `-D PX_MSVC_ENV=OFF`
  turns this off.

## Formatting

```sh
px format           # clang-format over projects/ and tests/
px format --check   # fails on unformatted files (CI)
```

Style lives in `.clang-format`. Its `# clang-format-version: <version>` line
pins the clang-format version, since each release formats slightly
differently. A different version warns, and an older major version fails.
px looks for `clang-format-<pinned major>` first, then `clang-format`, then
the newest `clang-format-<n>` (as Debian and Ubuntu install them).
`CLANG_FORMAT=<path>` picks a specific binary.

## Static analysis

```sh
px build --tidy             # clang-tidy on each own file as it compiles
px build --tidy --strict    # its findings are errors (CI, Clang build)
```

Checks live in `.clang-tidy`: bug-prone patterns, the Clang static analyzer,
performance, and modernizations, minus the noisiest ones. Deps are never
checked, and only headers under `projects/` and `tests/` are
(`HeaderFilterRegex`). Silence one finding with `// NOLINT(<check>)` on its
line. px looks for `clang-tidy-<Clang's major>` first (the compiler's own
parser), then `clang-tidy`, then the newest `clang-tidy-<n>`;
`CLANG_TIDY=<path>` picks a specific binary.

It runs on every compile of an own file, so builds get slower while it is on.

## Coverage

```sh
px coverage      # the tests in .build/coverage/ (Debug), then a summary and an HTML report
```

It shows which lines of the exes and libs (`px_make_exe`, `px_make_lib`) the tests
ran. Each compiler gets its own tool, found at configure:
- Clang, Apple's and clang-cl too: `llvm-cov` and `llvm-profdata` of the
  same version (LLVM's tools; Xcode's through `xcrun`);
- GCC: [gcovr](https://gcovr.com) (`pip install gcovr`; 8.4+ counts a
  template's line once, not once per instance) and the compiler's `gcov`;
- MSVC: [OpenCppCoverage](https://github.com/OpenCppCoverage/OpenCppCoverage)
  (`choco install opencppcoverage`).

The HTML report is `.build/coverage/coverage/html/index.html`. `px coverage`
builds in its own dir, so the preset's build stays as it is; checks apply
there too (`px coverage --asan`). Plain CMake: `-D PX_ENABLE_COVERAGE=ON`
on any build dir of a project with `px_setup_testing()`, then
`cmake --build <dir> --target coverage`. With Clang, an exe no test runs is
missing from the report instead of shown at 0%.
