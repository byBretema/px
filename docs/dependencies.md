# Dependencies

Dependencies are git repositories, declared once in `cmake/deps.cmake`:

```cmake
px_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt          # or GITLAB, BITBUCKET, REPOSITORY <url>
  TAG         11.1.4              # tag, branch or commit
  OPTIONS     FMT_TEST=OFF        # the dep's own CMake switches
)
```

`OPTIONS` are cache entries the dep's own configure reads: a generator
expression (`$<...>`) reaches it unevaluated, which works where the dep
passes the value to `target_*` calls, not in its `if()`s (configure warns).
For a condition, compute a plain variable first (`if(NOT NASM) set(c_only ON)
endif()`, then `OPTIONS COMPILE_C_ONLY=${c_only}`).

Then any target can list `fmt::fmt` in its `DEPS`. px links the dep's own
target behind that name: the first of `<ns>::<name>`, `<name>`,
`<ns>_<name>`, `<package>::<package>`, `<package>` that the dep itself
defines (another dep's or your own `core` never counts for `box2d::core`).
The configure log names it when it differs (`(target utf8cpp)` for utfcpp),
or says `(headers only)` when there's none. A dep with CMake but none of
those targets is warned, listing its library targets: name the import
after the one to link (`px_import_dependency(SDL3::SDL3-static ...)`).

Other keywords:

| Keyword | Use |
|---|---|
| `INCLUDE_DIR` | Its include dir, relative to the repo root (`include`, `.`). By default the one its target declares, which the configure log shows (`(include dir include)`). Needed when the dep has no target (no CMake), or its target declares none or several: configure stops and lists them. |
| `DEFINES` | Preprocessor definitions for targets using the dep (config macros of header-only libs, e.g. `ASIO_STANDALONE`). |
| `PATCH` | `.patch` files or CMake scripts applied after fetching, in order. See [cmake/patches/README.md](../template/cmake/patches/README.md). |
| `SUBMODULES` | `OFF`, or the submodule paths to fetch (`SUBMODULES third_party/zlib`). By default every submodule is fetched, recursively, as FetchContent does; see [Submodules](#submodules). |
| `BUILD_TYPE` | Build this dep in another configuration (deps build as your project by default, or as `PX_DEPS_BUILD_TYPE`; see [Deps build as your project](#deps-build-as-your-project)). |
| `COMPILERS` | Minimum compiler versions, e.g. `GNU=13 Clang=18`; checked before fetching. |
| `PACKAGE` | The dep's `find_package` name, when it isn't the namespace (utfcpp's is `utf8cpp`). |
| `INSTALL_HEADERS` | px installs the dep's headers instead of running its install rules. Automatic for a header-only target that links nothing. |
| `DUPLICATE_OK` | A static dep with no state to share (fmt): no warning when two or more SHARED or MODULE libs each get a copy ([targets.md](targets.md#one-copy-per-shared-lib)). |

How sources are handled:

- Sources are fetched once into `.deps/` and shared by every build directory.
  They are fetched again only when the URL, `TAG` or patch changes.
- So one deps dir holds one version of each dep. Projects sharing a deps dir
  (`PX_DEPS_DIR`) must agree on each shared dep's URL, `TAG` and patch: if
  they differ, each configure re-fetches it over the other's. Give such
  projects separate deps dirs.
- A repo is configured once, by its first import. Importing it again for
  another of its targets (`absl::base` after `absl::strings`, or the same dep
  in a nested px project) links that target, but its `OPTIONS` and
  `BUILD_TYPE` can't apply any more: configure warns when they differ from
  the first import's. Give them all to the first one.
- Editing a dep in `.deps/<id>-src` to debug it is fine. If a re-fetch would
  throw your edits away, configure stops and prints the commands to save them
  as a patch.
- `px_dep_source_dir(<ns>::<target> <var>)` gives the dep's (patched)
  checkout, for headers outside its `INCLUDE_DIR`:
  `target_include_directories(<target> SYSTEM PRIVATE "${<var>}/code")`.
- A dep builds without compiler warnings, and its configure prints only its
  errors: they're its own, not yours to fix (`-isystem` hides them only in
  its headers your code includes). `px build --deps-warnings` (`-D PX_DEPS_WARNINGS=ON`) shows both, to
  debug a dep or see what it left out (SVT-AV1 without nasm builds without
  its assembly, and says so only there).
- A dep's CMake can't change your targets: cache entries it sets that would
  reach them (a `CACHE FORCE` of `CMAKE_CXX_FLAGS`, a `CMAKE_CXX_STANDARD`)
  are undone, and the configure log warns, naming the dep. `BUILD_TESTING`
  is each dep's own too: set it in the `OPTIONS` of each that needs it.
  So are global launchers (assimp runs ccache for the whole build), without
  a warning for ccache and sccache: `PX_COMPILER_CACHE` decides.
- Shared or static is each dep's own default (`BUILD_SHARED_LIBS`; most
  build static, some declare it `ON`: assimp, SVT-AV1). Say it in its
  `OPTIONS` (`BUILD_SHARED_LIBS=OFF`) when it matters: that dep only, as
  px removes what one dep left in the cache before the next, so import
  order changes nothing. A plain `set(BUILD_SHARED_LIBS ...)` (no `CACHE`)
  would still reach every later dep and hide their `OPTIONS`: configure
  warns. `-D BUILD_SHARED_LIBS=...` sets it for every dep without its own.
- System libraries that can't be fetched (Qt, Boost):
  `px_find_dependency()` in `cmake/deps.cmake`, then link their targets in
  `DEPS` ([System packages](#system-packages)).
- A tool a dep's build needs (an assembler such as nasm): check it before
  the import, so configure stops with its name rather than the build deep
  inside the dep: `find_program(NASM nasm REQUIRED)`.

A dep without CMake, or with headers where your code doesn't look for them:
a `.cmake` `PATCH` writes what's missing into its checkout
(`PX_DEP_SOURCE_DIR`, a temporary dir: don't write it into the files, which
use paths relative to the dep), once, right after the fetch:

```cmake
# cmake/patches/noise.cmake
file(WRITE "${PX_DEP_SOURCE_DIR}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.28)
project(noise CXX)
add_library(noise STATIC src/noise.cpp src/noise_avx2.cpp)
set_source_files_properties(src/noise_avx2.cpp PROPERTIES COMPILE_OPTIONS -mavx2)
target_include_directories(noise PUBLIC include)
add_library(noise::noise ALIAS noise)
]=])
# Headers included as "noise/noise.h":
file(COPY "${PX_DEP_SOURCE_DIR}/src/noise.h" DESTINATION "${PX_DEP_SOURCE_DIR}/include/noise")
```

Then `PATCH ${CMAKE_CURRENT_LIST_DIR}/patches/noise.cmake`
on its `px_import_dependency`.

## Deps build as your project

Compiled deps build with your build type: Debug deps in a Debug build,
Release in Release, each config's with a multi-config generator. So a dep
header that changes with `NDEBUG` compiles the same way in your code and in
the dep, and the debugger steps into a dep's source (under `.deps/`,
`px_dep_source_dir()` names the dir). Header-only deps compile inside your
targets, so they always did.

Release deps under a Debug project make tests faster and build dirs
smaller: `-D PX_DEPS_BUILD_TYPE=Release` for every dep, or `BUILD_TYPE
Release` on one import (a heavy one: Eigen, protobuf). What that costs:

- **Headers that change with `NDEBUG`.** A dep header whose class layout or
  inline code depends on `NDEBUG` (a debug-only member, a check compiled
  only in Debug) is compiled one way in your Debug code and the other way
  in the dep's Release objects. That is an ODR violation no tool reports:
  crashes or wrong values far from the cause. Keep such a dep on your build
  type.
- **Stepping into a dep.** A Release dep has no debug info: the debugger
  shows no source for it. `RelWithDebInfo` keeps it fast and gives it
  symbols.
- On Windows, MSVC can't link objects of two C runtimes: a Release dep of a
  Debug project keeps the project's debug runtime, so the two link.

Whatever their build type, deps build without sanitizers: ASan and UBSan
miss bugs in a dep's own code. TSan misses the synchronisation a dep does
(its mutexes, its atomics), so it can report races in your code that
aren't there; silence those with a suppressions file
(`TSAN_OPTIONS=suppressions=<file>`). MSan needs every library
instrumented, so it reports memory a dep initialises as uninitialised.

## System packages

A package the machine provides (the OS's, an SDK installer's, vcpkg's or
Conan's) is found, not fetched:

```cmake
# cmake/deps.cmake
px_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)
px_find_dependency(Qt6::Network VERSION 6.5 COMPONENTS Network)
px_find_dependency(OpenSSL::SSL)
px_find_dependency(Threads::Threads)
```

```cmake
px_make_exe(app DEPS Qt6::Widgets Qt6::Network OpenSSL::SSL)
```

| Argument | |
|---|---|
| first | The package's own target, linked by that name in `DEPS`. |
| `PACKAGE` | Its `find_package` name, when it isn't the target's namespace. |
| `VERSION` | Minimum version. |
| `COMPONENTS` | `find_package` components (Qt's `Widgets`). |
| `COMPILERS` | Minimum compiler versions, as for `px_import_dependency`. |
| `OPTIONAL` | Not found: skipped, no target (`if(TARGET ...)`). |

- `find_package` runs in your project's scope, so the package's variables
  and functions (`qt_add_resources`, `Boost_VERSION`) are there as after a
  plain `find_package`.
- Not found, configure stops naming the request and the versions it saw;
  found without the target, it lists the package's targets (a missing
  component, usually).
- An installed lib whose interface links one (`DEPS`, or a static lib's
  `PRIVATE_DEPS`) gets a `find_dependency()` for it in its package config,
  one per package, with the highest `VERSION` and every component asked
  for: consumers find it again.
- Its headers are system includes (no warnings from them).
- Unlike fetched deps: no `PATCH`, no lock, built with its own flags (no
  sanitizers, no `OPTIONS`/`BUILD_TYPE`), and installs don't bundle it:
  whoever uses your package installs it too.

### vcpkg and Conan

Both feed `find_package` through a toolchain file. Set it in a preset that
inherits px's: the project's `CMakePresets.json` when everyone uses it, else
your [personal presets](configuration.md#personal-presets):

```json
{
  "version": 8,
  "include": ["../../../CMakePresets.json"],
  "configurePresets": [
    {
      "name": "ana-vcpkg",
      "inherits": "debug",
      "toolchainFile": "$env{VCPKG_ROOT}/scripts/buildsystems/vcpkg.cmake"
    }
  ]
}
```

Conan 2: `conan install . --output-folder=.build/conan --build=missing`, then
`"toolchainFile": "${sourceDir}/.build/conan/conan_toolchain.cmake"`.
`px build --preset ana-vcpkg`, and `px_find_dependency()` finds their
packages. A package that's also a px dep stays one or the other: fetched
with `px_import_dependency`, or found.

## Prebuilt libraries

Libraries shipped as binaries (proprietary SDKs) can't be fetched and built.
`px_import_prebuilt` makes a target of one, for `DEPS`:

```cmake
if(WIN32)
  px_import_prebuilt(ndi::ndi DIR sdk/ndi LIB lib/ndi.lib DLL bin/ndi.dll)
else()
  px_import_prebuilt(ndi::ndi DIR sdk/ndi LIB lib/libndi.so)
endif()
```

| Keyword | Use |
|---|---|
| `DIR` | The library's root, relative to the project or absolute. |
| `INCLUDE_DIR` | Its include dir, relative to `DIR` (default `include`): one, the root its docs include from. |
| `LIB` | The library file, relative to `DIR`: `.so`/`.dylib` shared, `.a`/`.lib` static, the import `.lib` with `DLL`. None: headers only. An import `.lib` whose DLL the SDK's own installer puts on `PATH`: `LIB` only, and px neither copies nor installs a DLL. |
| `DLL` | Windows: the DLL, relative to `DIR`. |
| `DEFINES` | Preprocessor definitions for targets using it. |
| `OPTIONAL` | A missing `DIR` is skipped: no target, so guard its users with `if(TARGET ndi::ndi)`. |

A shared one's DLL is copied next to each exe and shared lib linking it on
Windows, at build. With `px install` / `px package` its runtime file goes
with them (`bin/` the DLL, `lib/` a `.so` or `.dylib` with its version
symlinks), but not its headers or link file: keep it out of installed
libraries' `DEPS` (use it from exes, or a SHARED lib's `PRIVATE_DEPS`).
The same copy covers `find_package` targets that know their DLL.

Include an SDK's headers as its docs do, from its include root:
`#include <sl/Camera.hpp>`, not `"Camera.hpp"` with `include/sl/` added
to the include path. Such a flat include is the project's, and fixing it
is a one-word change; the SDK's own relative includes work either way.

Files loaded at run time aren't linked, so no build system sees them (Qt's
OpenSSL, which QtNetwork loads itself, plugins, data). `px_runtime_files`
copies them into the exes' dir (`bin/`) at build, again when they change,
with the directory's target (`px run app` has them; `all` where the
directory has none, as `cmake/deps.cmake`), and installs them there:

```cmake
px_runtime_files("${OPENSSL_ROOT_DIR}/bin/libssl-3-x64.dll" "${OPENSSL_ROOT_DIR}/bin/libcrypto-3-x64.dll")
```

A directory goes as a whole (`px_runtime_files(SampleProject)`: `bin/SampleProject/`);
a file added to it is picked up by the next build. `DESTINATION <subdir>`
puts them under `bin/<subdir>/` instead, in the build and install trees
(`px_runtime_files(third_party/fonts/ui.ttf DESTINATION fonts)`:
`bin/fonts/ui.ttf`; a directory as `bin/<subdir>/<dir>/`). A file a build step
writes is no source px can copy: `GENERATED <path> OUTPUT_VARIABLE <var>`
gives the path the step writes, puts the file at `<path>` in the exes' dir
(`bin/<config>/` with a multi-config generator), builds it with the directory's target
(`px run app` has it; `all` where the directory has none), and installs it to
`bin/<path>`. The step that writes it is yours, in the same `CMakeLists.txt`
(configure stops without it):

```cmake
px_make_exe(app)
px_runtime_files(GENERATED shaders/blit.spv OUTPUT_VARIABLE spv)
add_custom_command(OUTPUT "${spv}" COMMAND glslc "${CMAKE_CURRENT_SOURCE_DIR}/blit.frag" -o "${spv}"
  DEPENDS blit.frag)
```

Qt's own DLLs, plugins and QML modules are deployed by Qt's
`qt_generate_deploy_app_script()` (runs `windeployqt` / `macdeployqt` at
install). It works alongside `px_runtime_files`: Qt's deploy for Qt,
`px_runtime_files` for what Qt's deploy doesn't know.

## Submodules

A dep with git submodules gets them all with its fetch, recursively and
shallow (FetchContent's default, minus the history). Those a dep's build
doesn't need (tests, benchmarks, docs, a big vendored copy) can be skipped:

```cmake
px_import_dependency(bar::bar GITHUB org/bar TAG v1
  SUBMODULES third_party/zlib third_party/re2)         # only these
px_import_dependency(foo::foo GITHUB org/foo TAG v2
  SUBMODULES OFF)                                      # none
```

- The configure log counts them on the dep's line (`(submodules: 3)`,
  `(submodules: off)`).
- The dep's commit pins its submodules', so the lock covers them and
  mirrors apply to their URLs too.
- A `PATCH` may edit files inside a submodule; local edits there block a
  re-fetch like any other, and the printed commands save them too.
- A submodule that vendors a library you also import is a second copy of
  it in the build: skip that submodule, if the dep's CMake has an option to
  use an outside copy (set it in `OPTIONS`).

## Mirrors

Where deps can't come from their hosts (an offline network, a company git
server that mirrors GitHub, CI that must not depend on github.com), map URL
prefixes to mirrors:

```sh
cmake --preset debug -D "PX_DEPS_MIRROR=https://github.com/=https://git.corp/github/;https://gitlab.com/=https://git.corp/gitlab/"
# or for every project on the machine or CI runner:
export PX_DEPS_MIRROR="https://github.com/=https://git.corp/github/"
```

- A dep whose URL starts with a prefix is fetched from that mirror (the
  first that matches; `GITHUB org/repo` is `https://github.com/org/repo.git`).
  The configure log says so on its fetch line.
- The dep keeps its own URL everywhere else: its checkout in `.deps/`, its
  stamp and its `deps.lock` line. Turning a mirror on or off fetches nothing
  again, and a lock written with one works without it.
- The mirror must hold the same tags and commits.
- Only px's fetches use it. px itself, when a project fetches it, comes from
  `PX_GIT_REPOSITORY` (`-D PX_GIT_REPOSITORY=https://git.corp/github/byBretema/px.git`).
  git's own `url.<mirror>.insteadOf` setting also works, for every git
  command on the machine.

## Lock file

Configure writes `cmake/deps.lock`: the commit each dep's URL and `TAG`
resolved to. Commit it. While a dep's URL and `TAG` match its line, every
checkout fetches that commit, so a moved tag or a branch `TAG` doesn't change
the build.

```
format 1
fmt::fmt https://github.com/fmtlib/fmt.git@11.1.4 123913715afeb8a437e6388b4473fcc4753e1c9a
```

`format` is the file's layout: a px refuses a lock of a newer format than it
reads, instead of misreading it.

- Changing a dep's URL or `TAG` resolves it again and rewrites its line;
  removed deps drop out.
- To take a branch's or moved tag's new commit, delete its line (or the file).
- Some git servers won't send a commit by its SHA, only branches and tags
  (`uploadpack.allowReachableSHA1InWant` off, older protocols). px then
  fetches the `TAG` and uses it when it still is the locked commit, else the
  tag's history, which must hold that commit. A tag moved to a history
  without it stops configure: the lock is stale, delete its line.
- Nested px projects share deps, so only the outermost px project's lock is
  used, and it lists the nested projects' deps too. Under a plain CMake
  parent it is read but never written.
- `-D PX_DEPS_LOCK=<file>` uses another file; `-D PX_DEPS_LOCK=` none.
- Patches aren't in the lock: they are files in the repo already.
