# Dependencies

How to use third-party libraries: fetched from git, installed on the system, or
shipped as binaries.

Declare them in `cmake/biga/deps.cmake`:

```cmake
biga_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt          # or GITLAB, BITBUCKET, CODEBERG, REPOSITORY <url>
  TAG         11.1.4              # tag, branch or commit
  OPTIONS     FMT_TEST=OFF        # the library's own CMake options
)
```

Then list them in the targets that use them:

```cmake
biga_make_exe(app DEPS fmt::fmt)
```

| Where the library comes from | Use |
|---|---|
| A git repository | `biga_import_dependency`: this section |
| The system, an installer, vcpkg or Conan | `biga_find_dependency`: [System packages](#system-packages) |
| Binaries without source code | `biga_import_prebuilt`: [Prebuilt libraries](#prebuilt-libraries) |

## biga add

`biga add` writes that block for you:

```sh
biga add fmtlib/fmt                               # GitHub, the latest release
biga add fmtlib/fmt@11.1.4                        # a version, tag, branch or full commit
biga add gl:libeigen/eigen@3.4.0                  # gh: GitHub, gl: GitLab, bb: Bitbucket, cb: Codeberg
biga add git@git.example.com:team/lib.git@v2.1    # any other git URL
```

It fetches the library, looks up its CMake targets and checks that the project still
configures. If something fails, `cmake/biga/deps.cmake` stays as it was.

A repository can define several libraries. Then `biga add` asks which one you want:

```
$ biga add libsdl-org/SDL@3.2.0
biga: SDL has several libraries. Which one?
  1. SDL3::SDL3
  2. SDL3::SDL3_test
  3. SDL3::Headers
```

`--target SDL3::SDL3` answers beforehand. If you misspell it, biga asks about the closest
name. Without a terminal, as in CI, it doesn't ask: it fails and lists the names.

- The latest release is the highest version among the tags. Pre-releases, variants
  (`-docking`) and tags such as `nightly` don't count. If there is none, biga asks for
  `@<version>`.
- A library without CMake is added for its headers, from `include/` or the root.
  `--include-dir` changes the directory.
- `--dev` is for a library that only your tests, examples or benchmarks use:
  [Only for tests](#only-for-tests).
- For `OPTIONS` or other keywords, edit the block afterwards.

Some libraries are fetched, but don't configure as they are: a package they need isn't
installed, or they need an option. biga says why and asks whether to leave the block in
`cmake/biga/deps.cmake` anyway, for you to finish. `--keep` leaves it without asking:

```cmake
# TODO: it doesn't configure yet, `biga config` says why. curl::curl is a guess: the name of its CMake target.
biga_import_dependency(curl::curl
  GITHUB  curl/curl
  TAG     curl-8_11_0
  # OPTIONS  <NAME>=<value>
)
```

The project doesn't configure until you finish that block or remove it with `biga remove`.

After adding it, `biga add` asks which targets use the library, as `biga link` does. Press
Enter with nothing marked to leave that for later.

## biga link and biga unlink

`biga link` chooses which targets use a dependency. It asks for the dependency and then
for the targets: arrows to move, Space to mark, Enter to accept.

```
$ biga link
biga: Which dependency? (Enter)
> fmt::fmt      used by app
  myproj::util  not used  (this project's)
biga: Who uses fmt::fmt? (Space marks, Enter)
  [x] app    executable
> [x] util   shared library
  [ ] tests  each one-file test
```

Unmarking a target removes the dependency from it. `biga unlink` asks only about the
targets that use it. With arguments, neither asks:

```sh
biga link fmt                     # asks only for the targets
biga link fmt app util            # adds it to both
biga link Eigen3 app              # Eigen3::Eigen, the only one of Eigen3
biga link fmt util --private      # in PRIVATE_DEPS: only its .cpp files use it
biga unlink fmt app
biga link util app                # one of your own libraries
```

- They edit `DEPS` in the target's `CMakeLists.txt` and leave the rest as it is. In a
  shared or static library, `biga link` asks whether it goes in `DEPS` or `PRIVATE_DEPS`
  ([Linking](targets.md#linking)). With arguments, it is `DEPS` without `--private`.
- `tests` is the `biga_make_tests()` of `tests/`: its one-file tests share their `DEPS`.
- They check that the project still configures. If it doesn't, the files stay as they
  were.
- An installed library needs the install rules of what is in its `DEPS`, and many
  libraries turn them off inside another project. `biga link` adds the library's option
  for it (`FMT_INSTALL=ON`) to its `OPTIONS` and says so. If it has to try several to find
  it, it asks before.
- They don't edit a target made inside an `if()`, a loop or a function. They tell you
  which line to change.
- When nobody uses the dependency any more, the menus offer to remove it from
  `cmake/biga/deps.cmake` too. With arguments, biga only tells you.
- Without a terminal, as in CI, they don't ask: they fail and list the choices.

## biga remove

```sh
biga remove fmt
```

The opposite of `biga add`: it removes the dependency from `cmake/biga/deps.cmake` and from
every target that uses it, after asking. Without a name, it asks which one. Without a
terminal, it doesn't ask.

If something else names it, such as a `target_link_libraries()` of yours, biga changes
nothing and lists those lines. The `#include` lines in your code are yours to remove.

## biga update

`biga update` looks for newer releases of the dependencies biga fetches, and asks which
ones to move to:

```
$ biga update
biga: 4 up to date
biga: Which ones to update? (Space marks, Enter)
> [x] glm::glm  1.0.1  -> 1.0.3
  [ ] fmt::fmt  11.1.4 -> 12.2.1  may break
```

The marked ones keep their major version (and their minor, in 0.x). With names, it doesn't
ask:

```sh
biga update fmt           # to the latest release, even if it may break
biga update fmt@11.2.0    # to that version, older ones too
biga update fmt glm
```

- It changes the `TAG` in `cmake/biga/deps.cmake`, one dependency at a time, and configures.
  One that fails goes back to its version, and the others stay.
- It doesn't build your code, only the dependencies that are
  [built once per machine](#build-dependencies-once), if you turned that on. Run
  `biga build` and `biga test` afterwards to see if your code needs changes.
- If `TAG` is a branch, it moves to the branch's last commit in `cmake/biga/deps.lock`.
- It leaves alone a `TAG` that is a commit, comes from a variable or is inside an `if()`,
  and says so.
- Without a terminal, as in CI, `biga update` changes nothing: it lists the updates and
  fails if there are any.

## biga tree

`biga tree` shows which targets use which dependencies, and in what version:

```
$ biga tree
viewer
├─ images (shared)
│  └─ libpng::png v1.6.59  PRIVATE_DEPS
│     └─ ZLIB::ZLIB 1.3  system
└─ spdlog::spdlog v1.17.0
   └─ fmt::fmt 12.2.1
```

`--who` turns it around, to see where a dependency comes from or whether you can remove
it:

```
$ biga tree --who fmt
fmt::fmt 12.2.1
└─ spdlog::spdlog v1.17.0
   └─ viewer
```

- `biga tree images` shows only what that target uses. `--who` also takes your own
  libraries.
- `system` comes from your system, vcpkg or Conan. `prebuilt` is a
  [prebuilt library](#prebuilt-libraries).
- `fetched by <dependency>, not in deps.lock` is a library that a dependency downloads by
  itself. Its version isn't locked. To lock it, import it before that dependency. If an
  installed library uses that dependency, add the import to the library's `DEPS` too:
  otherwise it isn't installed.
- `--json` gives scripts the same, tests included: each target and dependency has an
  `id`, and `uses` lists the ones it uses. `declared` is whether your `cmake/biga/deps.cmake`
  has it. `biga list --json` gives the targets and the presets alone.
- What was already drawn says `(above)`. Tests appear only with `--who`, or when you name
  one.

## Two versions of one dependency

A project uses one version of each dependency: the one imported first. When another
dependency wants a different one, configure says so:

```
biga warning: maybe: spdlog::spdlog asks for fmt::fmt 12.0.0, but 11.1.4 is used, imported by app.
To use that one: biga update fmt::fmt@12.0.0. Who uses it: biga tree --who fmt::fmt
```

It is only a warning, for a newer version or another major one. `maybe` means that biga
read it in the dependency's CMake files and can't tell if that part runs.

**One copy.** If a dependency downloads a library that you import too, it gets yours
instead of failing with `cannot create target`. This works for `FetchContent` and CPM.
Your import must come first in `cmake/biga/deps.cmake`: configure tells you if it doesn't.

With CPM, or if the dependency calls `FetchContent_Populate` and `add_subdirectory`, it
gets your library's targets but not its source files. If it needs those too, turn this off
with `-D BIGA_DEPS_ONE_COPY=OFF`, and keep only one of the two.

Two rare cases still fail when several dependencies download the library and the first of
them does it only if its targets are missing. Move that one after the others in
`cmake/biga/deps.cmake`:

- `Content <name> already populated`: a later one calls `FetchContent_Populate` without
  checking `<name>_POPULATED`.
- A missing header or file that the library's build generates: a later one reads it from
  the library's build directory.

**A copy inside another library.** Some carry one in their own sources: spdlog has its own
fmt. With another version of fmt in the same program, it may not link
(`undefined symbol: ... fmt::v11`) or fail at run time, so configure warns:

```
biga warning: maybe: spdlog::spdlog uses its own copy of fmt::fmt (include/spdlog/fmt/bundled),
not your 11.2.0, and they differ: [...] It may use yours with one of these in its OPTIONS:
SPDLOG_FMT_EXTERNAL, SPDLOG_FMT_EXTERNAL_HO, and import fmt::fmt before it
```

`maybe`, because the copy may be there and not used. biga compares the headers of the
libraries it fetches, not of those of your system. The fix is the library's option, with
yours imported first:

```cmake
biga_import_dependency(spdlog::spdlog ... OPTIONS SPDLOG_FMT_EXTERNAL=ON)
```

## A dependency that searches the system

Some libraries don't download what they need: they search for it with `find_package`. That
finds the system's copy, not the one you import, and your program gets two:

```
biga warning: Vorbis::vorbis uses the system's Ogg 1.3.5 (/usr/lib/x86_64-linux-gnu/libogg.so), not
your Ogg::ogg v1.3.6: a program with both has two copies of it, which may not link or fail at run
time. It searches for it in CMakeLists.txt:65. [...]
```

If the system has none, the library is built without it, or its configure stops with
`Could NOT find ...`. Before that, configure shows this line:

```
-- If Vorbis::vorbis searches for Ogg (find_package, CMakeLists.txt:65), it gets the system's or none,
not your Ogg::ogg
```

It doesn't warn if only a program or a test of the library uses what it found, not the library.

biga only warns, because each library needs its own answer. Go to the line that it names,
see what the library does with the result, and choose one of these three. In all of them,
your import comes first in `cmake/biga/deps.cmake`.

**1. An option of the library.** Some have one to use a target that is already there, or to
turn off the part that you don't need. It is the simplest one if it exists:

```cmake
biga_import_dependency(spdlog::spdlog ... OPTIONS SPDLOG_FMT_EXTERNAL=ON)
biga_import_dependency(freetype::freetype ... OPTIONS FT_DISABLE_HARFBUZZ=ON)
```

**2. A patch** that replaces the search with your target. Vorbis has this line, and links
`${OGG_LIBRARIES}`:

```cmake
find_package(Ogg REQUIRED)
```

`cmake/biga/patches/vorbis.cmake`:

```cmake
set(file "${BIGA_DEP_SOURCE_DIR}/CMakeLists.txt")
file(READ "${file}" text)
string(REPLACE "find_package(Ogg REQUIRED)" "set(OGG_LIBRARIES Ogg::ogg)" text "${text}")
file(WRITE "${file}" "${text}")
```

```cmake
biga_import_dependency(Ogg::ogg GITHUB xiph/ogg TAG v1.3.6)
biga_import_dependency(Vorbis::vorbis GITHUB xiph/vorbis TAG v1.3.7
  PATCH ${CMAKE_CURRENT_LIST_DIR}/patches/vorbis.cmake)
```

The name to `set` is the one that the library links or includes: look for it after its
`find_package`. If it links a target, such as `Ogg::ogg`, remove the `find_package` line and
set nothing.

**3. The system's copy for both.** If you don't need your own version, don't import it:

```cmake
biga_find_dependency(MbedTLS::mbedtls)
```

If you give it yours with a `Find<name>.cmake` of your project, in `CMAKE_MODULE_PATH`,
configure doesn't show the line above, and warns only if the library still gets the system's.

With `BIGA_DEPS_CACHE`, a library built in the cache isn't checked.

## Keywords of biga_import_dependency

| Keyword | |
|---|---|
| `GITHUB`, `GITLAB`, `BITBUCKET`, `CODEBERG` | `<org>/<repo>`. |
| `REPOSITORY` | Any git URL, instead of the above. |
| `TAG` | A tag, a branch or a commit. |
| `OPTIONS` | The library's CMake options, as `NAME=value`. biga warns about one the library never reads. Dependencies use the compiler's default C++ standard, C++14 in Visual Studio: for one that needs a newer one, `CMAKE_CXX_STANDARD=23`. `biga add` tries it by itself. |
| `DEFINES` | Preprocessor definitions for the targets that use it, such as `ASIO_STANDALONE`. |
| `SOURCE_SUBDIR` | The directory of its `CMakeLists.txt`, if it isn't at the root of the repository: `SOURCE_SUBDIR expat`. `biga add` finds it. |
| `INCLUDE_DIR` | Its include directory, relative to its root (`include`, or `.`). Usually biga finds it. |
| `PATCH` | Changes to apply after fetching: [Changing a dependency](#changing-a-dependency). |
| `SUBMODULES` | `OFF`, or the ones to fetch: [Submodules](#submodules). |
| `BUILD_TYPE` | Another build type for this one: [Deps build as your project](#deps-build-as-your-project). |
| `COMPILERS` | Minimum compiler versions, checked before fetching: `GNU=13 Clang=18`. |
| `PACKAGE` | Its `find_package` name, if it isn't the part before `::`. |
| `COMPONENTS` | The components that your project's package asks it for, if `find_package` needs them named: [Dependencies in the package](install.md#a-dependency-that-needs-its-components-named). |
| `INSTALL_HEADERS` | biga installs its headers, instead of running its install rules. With directories or files after it, only those and what they include: `INSTALL_HEADERS Eigen unsupported`. For header-only libraries. |
| `DEV` | Only your `tests/`, `examples/` and `benchmarks/` use it: [Only for tests](#only-for-tests). |
| `CACHE` | `OFF`: built in your project, not [once per machine](#build-dependencies-once). |
| `DUPLICATE_OK` | No warning if several shared libraries have a copy of it, whoever links it: [One copy per shared lib](targets.md#one-copy-per-shared-lib). |

### Only for tests

`biga add catchorg/Catch2 --dev` adds a library that only your tests, examples or benchmarks use:

```cmake
biga_import_dependency(Catch2::Catch2WithMain
  GITHUB  catchorg/Catch2
  TAG     v3.8.0
  DEV
)
```

When your project is [inside another one](subprojects.md), which doesn't build your
tests, it isn't fetched. If a target in `targets/` uses it, configure stops, because
that other project does build it. `biga_find_dependency` takes `DEV` too, and
`biga add --system` takes `--dev`.

### When you change the version

biga drops the option values the old version left in the build directory, so you get the
new version's defaults, the same as in a clean build directory. It does the same when
you change `OPTIONS`. Options you set yourself, with `-D`, in a preset or in the cache,
stay.

## Naming a dependency

The name you give, `<ns>::<name>`, should match a CMake target of the library. biga looks
for `<ns>::<name>`, `<name>`, `<ns>_<name>`, `<package>::<package>` and `<package>`, in
that order. The configure log shows the one it found.

If there is none, configure warns and lists the library's targets. Use one of those as
the name:

```cmake
biga_import_dependency(SDL3::SDL3 GITHUB libsdl-org/SDL TAG release-3.2.0)
```

To use several targets of the same repository, write them all:

```cmake
biga_import_dependency(SFML::Graphics SFML::Audio GITHUB SFML/SFML TAG 3.0.2)
```

The rest of the line is for all of them. `biga_find_dependency` takes several too, for a
package of the system.

If one of them needs something of its own, such as `INCLUDE_DIR`, import the repository
again. **The first import is the one that counts.** A later one only needs where the library
comes from: it takes the rest (`TAG`, `SOURCE_SUBDIR`, `SUBMODULES`, `PATCH`, `OPTIONS`, `BUILD_TYPE`) from
the first.
If it says something else, biga warns and keeps what the first one says.

If biga can't find the include directory, configure stops and asks for `INCLUDE_DIR`. This
happens when a library has no CMake target, or its target declares no directory, as enet
(`INCLUDE_DIR include`). `biga add` finds many of them and writes it; for the rest, `biga add
--include-dir <dir>`. If the target declares several, you get them all. It only asks which one
if biga has to install the headers itself (`INSTALL_HEADERS`, or a library without install
rules).

It also happens when the library puts its directory inside a condition, as secp256k1 does:

```cmake
# in the library's CMakeLists.txt
target_include_directories(secp256k1 INTERFACE
  $<BUILD_INTERFACE:$<$<NOT:$<BOOL:${PROJECT_IS_TOP_LEVEL}>>:${PROJECT_SOURCE_DIR}/include>>)
```

biga doesn't work out conditions. Say which directory it is, from the root of the repository:

```cmake
biga_import_dependency(secp256k1::secp256k1
  GITHUB bitcoin-core/secp256k1 TAG v0.7.0 INCLUDE_DIR include)
```

To find it, look at how its examples include the header. `#include <secp256k1.h>` and a file
`include/secp256k1.h` mean `INCLUDE_DIR include`.

## Options

Don't use generator expressions (`$<...>`) for conditions in `OPTIONS`: an `if()` in the
library sees only their text, and configure warns. Compute a variable first:

```cmake
set(c_only OFF)
if(NOT NASM)
  set(c_only ON)
endif()
biga_import_dependency(svt::svt ... OPTIONS COMPILE_C_ONLY=${c_only})
```

### Shared or static

Each library uses its own default, which is static for most. To choose, set it for that
library only:

```cmake
OPTIONS BUILD_SHARED_LIBS=ON
```

To choose for all of them, in the root `CMakeLists.txt`:

```cmake
set(BIGA_DEPS_SHARED OFF)   # before biga_post_project()
```

It is an [option](configuration.md#customizing), so `-D BIGA_DEPS_SHARED=ON` changes it for
one build. What decides, from the first to the last:

1. `BUILD_SHARED_LIBS` in the library's `OPTIONS`.
2. `BIGA_DEPS_SHARED`.
3. `-D BUILD_SHARED_LIBS=...`. Many projects use it to choose what they build themselves. With
   `BIGA_DEPS_SHARED` set it doesn't change your dependencies, and configure says so.
4. The library's own default.

Don't use a plain `set(BUILD_SHARED_LIBS ...)`: it hides the `OPTIONS` of every library after
it, and configure warns.

`BUILD_TESTING` works the same way: set it for each library that needs it.

### What a dependency can't change

A library's CMake can't change your targets. If it sets something global, such as
`CMAKE_CXX_FLAGS` in the cache, biga undoes it and warns with the library's name.

### Tools a dependency needs

If a library needs a tool to build, such as nasm, look for it before the import. Then
configure stops with a clear message if it is missing:

```cmake
find_program(NASM nasm REQUIRED)
```

### Warnings from dependencies

biga hides the compiler warnings and configure messages of your dependencies, but not
their errors. `biga build --deps-warnings` shows them. CMake's own warnings about their files,
such as an old `cmake_minimum_required`, still show.

## Where sources are

Dependencies are fetched once into `.deps/`, and all your build directories use them. They
are fetched again only when you change the URL, the `TAG` or a patch. Those
[built once per machine](#build-dependencies-once) are in `~/.biga/cache/src/` instead.

You can share a directory between projects with `BIGA_DEPS_DIR`. It holds one version of
each library, so those projects must use the same `TAG` and patches. If they don't, each
one fetches its own version again over the other's.

To use a header outside the library's include directory, get its path:

```cmake
biga_dep_source_dir(foo::foo foo_dir)
target_include_directories(${BIGA_TARGET} SYSTEM PRIVATE "${foo_dir}/code")
```

## Build dependencies once

biga can build each dependency once per machine, for every project, git worktree and build
directory that needs the same one. It's off by default: each build directory builds its
own. To turn it on:

```sh
biga build --deps-cache          # in this build directory, until --no-deps-cache
export BIGA_DEPS_CACHE=ON        # in every new one
```

For everyone who builds a project, put `set(BIGA_DEPS_CACHE ON)` before
`biga_post_project()` in its `CMakeLists.txt`.

The first configure that needs a dependency builds it, which can take minutes, and the
rest take no time. Two configures at once don't build it twice: the second waits.

They are in `~/.biga/cache`, or in `BIGA_DEPS_CACHE_DIR`: the sources in `src/` and the
built ones in `pkg/`. The headers are read-only, as all your projects use them.

Without network, configure works if the sources are already there or in `.deps/`. A `TAG`
that isn't in `cmake/biga/deps.lock` is then the commit it was last time.

Nothing deletes old ones by itself. `biga clean --deps-cache` lists those that no project
has used in 90 days, or in `--days <n>`, for you to unmark the ones to keep, and deletes
the rest. `-y` deletes them all without asking. A configure counts as a use, and so does a
build that links something of yours. If a project still needs one, its next build makes it
again; until then, its programs that use a shared library from there don't start. You can
also delete the whole directory at any time.

**What makes another build**: the version, patches, `OPTIONS`, build type, compiler and
its flags, the toolchain file, and the dependencies it uses. Also what it reads of your
project (variables, cache entries, `include_directories()`), of the environment
(`CXXFLAGS`, `CMAKE_PREFIX_PATH`, the programs it finds in `PATH`) and of files (a
`Find*.cmake` or an `-include` of yours). Builds don't replace each other, so two projects
can use two versions. If a system library that it found changes, that makes another too.
An optional one that you install later doesn't, until you delete the dependency with `biga
clean --deps-cache --days 0`. With a multi-config generator (Visual Studio, Xcode, Ninja
Multi-Config), one for each of `CMAKE_CONFIGURATION_TYPES`, at configure: leave there only
those you use.

**Which dependencies**: those that install a CMake package. biga turns their install
options on by itself. The rest build in your project: those that install no package, or
not the library you import, those that download other libraries or use one that builds in
your project, biga projects, and those with `INSTALL_HEADERS`. So do those that use a
target of your project, and all of them after a `link_libraries()` or with a dependency
provider (`cmake-conan`). Configure and `biga tree` say which and why:

```
-- Cached -> spdlog::spdlog  (/home/me/.biga/cache/pkg/spdlog-a159b70c1fdb697a)
-- From fetch -> foo::foo  (built here, not in the cache: it installs no CMake package)
```

If one of your installed libraries needs an install option that only biga turned on,
configure warns with it (`OPTIONS FMT_INSTALL=ON`). Add it, or the project won't configure
where the cache is off. `biga link` adds it by itself.

What is different from a dependency that builds in your project:

- **All that it installs is built**, not only what you link: a big library like abseil
  takes longer the first time.
- **It needs no `INCLUDE_DIR`**, so configure doesn't ask for one. Without the cache it
  may.
- **You get only what it installs**: a header that its CMake doesn't install isn't there.
- **`OPTIONS` build another one**: when `biga link` adds an install option, the next
  configure builds that dependency again.
- **It knows only its place in the cache**: a library that compiles in its install
  directory, to find its data files, looks for them there. For one that you install or
  package, use `CACHE OFF`.
- **Its own CMake can't be changed from yours**: `target_compile_options()` on its target
  fails, and its directories (`foo_BINARY_DIR`) don't exist. Use `CACHE OFF` for that.

One that doesn't build apart from your project builds in it, with a warning that has the
error. To save the time of trying, or to edit a library, take it out:

```cmake
biga_import_dependency(fmt::fmt GITHUB fmtlib/fmt TAG 12.0.0 CACHE OFF)
```

Its sources are then in `.deps/`, for you to change, and you save the changes as a
[patch](#changing-a-dependency). When you remove `CACHE OFF`, configure warns about
changes in `.deps/` that aren't in a patch, as they aren't used, until you delete them:
`git checkout .` in that directory. The debugger steps into cached ones too, without
`CACHE OFF`. A dependency that uses one with `CACHE OFF` builds in your project as well.

## Changing a dependency

You can edit a library's sources in `.deps/<org>_<repo>-src` to debug it. If it's [built
once per machine](#build-dependencies-once), first add `CACHE OFF` to its import. biga
doesn't overwrite your changes: if it needs to fetch the library again, configure stops
and prints the commands to save them as a patch.

Once the changes are in the dependency's `PATCH`, biga stops protecting them there.

To keep the changes, use `PATCH` with one or more files, applied in order after
fetching:

```cmake
biga_import_dependency(fmt::fmt
  GITHUB fmtlib/fmt
  TAG    11.1.4
  PATCH  ${CMAKE_CURRENT_LIST_DIR}/patches/fmt.patch
)
```

A patch is a git diff (`.patch`, `.diff`) or a CMake script (`.cmake`). See
[cmake/biga/patches/README.md](../template/cmake/biga/patches/README.md) in your project for how
to write them.

### A library without CMake

Write its `CMakeLists.txt` from a `.cmake` patch:

```cmake
# cmake/biga/patches/noise.cmake
file(WRITE "${BIGA_DEP_SOURCE_DIR}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.28)
project(noise CXX)
add_library(noise STATIC src/noise.cpp src/noise_avx2.cpp)
set_source_files_properties(src/noise_avx2.cpp PROPERTIES COMPILE_OPTIONS -mavx2)
target_include_directories(noise PUBLIC include)
add_library(noise::noise ALIAS noise)
]=])
# Headers included as "noise/noise.h":
file(COPY "${BIGA_DEP_SOURCE_DIR}/src/noise.h" DESTINATION "${BIGA_DEP_SOURCE_DIR}/include/noise")
```

Then add `PATCH ${CMAKE_CURRENT_LIST_DIR}/patches/noise.cmake` to its
`biga_import_dependency`.

`BIGA_DEP_SOURCE_DIR` is where the library is while the script runs. It is a temporary
directory, so use relative paths in the files you write.

### Libraries made of loose objects

Some libraries are an `add_library(<name> OBJECT ...)`: compiled files (`.o`, `.obj`) that are never put
together in a library file. Import them as any other. Configure says so:

```
-- From fetch -> pl::libpl  (target libpl)  (loose objects, in each target with it in its DEPS)
```

As in plain CMake, the objects go inside each target that has it in its `DEPS` or
`PRIVATE_DEPS`, and not in the ones that link that target. If a SHARED library of yours has it,
don't list it again in what links that library: each would have a copy, with its own global variables.

Many libraries with an `OBJECT` target also have a normal one, such as Capstone's
`capstone_static`. Use that one if you can: only the parts you use go in your program.

## Deps build as your project

Dependencies build with your build type: Debug in a Debug build, Release in a Release
one. You can step into them with the debugger.

To make a Debug build faster, build them in Release. For all of them, use
`-D BIGA_DEPS_BUILD_TYPE=Release`. For a heavy one:

```cmake
biga_import_dependency(protobuf::libprotobuf ... BUILD_TYPE Release)
```

This has a cost:

- **It can break your program.** Some headers change with `NDEBUG`, for example a class
  with an extra member in Debug. Your code then sees one version and the library
  another, and no tool reports it. You get crashes or wrong values. Keep those
  libraries on your build type.
- **You can't step into them.** `RelWithDebInfo` is fast too, and keeps debug info.

On Windows, a Release dependency in a Debug project still uses the debug runtime, so
that they can link.

### Sanitizers and dependencies

Dependencies always build without sanitizers:

- ASan and UBSan miss bugs inside them.
- TSan can report races that don't exist, because it doesn't see their locks. Silence
  those with a file: `TSAN_OPTIONS=suppressions=<file>`.
- MSan reports memory they initialize as uninitialized.

## System packages

Some libraries come from the system, an SDK installer, vcpkg or Conan. biga finds them
instead of fetching them. `biga add --system` declares them:

```sh
biga add --system ZLIB                         # asks which library, if it has several
biga add --system OpenSSL::SSL OpenSSL::Crypto
biga add --system Qt6::Widgets@6.5             # 6.5 or newer
```

The name is the one of CMake's `find_package`, with its upper and lower case. biga looks
for it with your preset, so it also sees vcpkg's and Conan's. It must be installed
already.

Some packages name their library without `::`, and it works the same: `biga add --system
glfw3` writes `biga_find_dependency(glfw PACKAGE glfw3)`, and the target lists `glfw`.

When biga isn't sure which library you want, it asks, with all the package's own
libraries. Those that add nothing on your system, such as `OpenSSL::applink` outside
Windows, come last. Those of the packages it uses are listed with `--all`, as are the
internal ones of a package with components, such as Qt's. You can add any of them by its
name:

```sh
biga add --system Qt6 --all
biga add --system Qt6::GuiPrivate              # in component Gui, which biga writes
biga add --system VulkanHeaders --target Vulkan::Headers   # named unlike its package
```

It writes a line like these, which you can also write by hand:

```cmake
# cmake/biga/deps.cmake
biga_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)
biga_find_dependency(Qt6::Network VERSION 6.5 COMPONENTS Network)
biga_find_dependency(OpenSSL::SSL)
biga_find_dependency(Threads::Threads)
```

```cmake
biga_make_exe(app DEPS Qt6::Widgets Qt6::Network OpenSSL::SSL)
```

| Argument | |
|---|---|
| The first one | The package's target, `<package>::<name>` or a plain name. Use the same in `DEPS`. |
| `PACKAGE` | Its `find_package` name, if it isn't the part before `::`, or the plain name. |
| `VERSION` | Minimum version. |
| `COMPONENTS` | `find_package` components. |
| `COMPILERS` | Minimum compiler versions, as in `biga_import_dependency`. |
| `DEV` | Only your `tests/`, `examples/` and `benchmarks/` use it: [Only for tests](#only-for-tests). |
| `OPTIONAL` | If it isn't found, go on without it: [Optional packages](#optional-packages). |

A `Find<package>.cmake` of your own works too, if it makes a target. Add its directory to `CMAKE_MODULE_PATH` in
`cmake/biga/deps.cmake`. It must set `<package>_FOUND`, as `find_package_handle_standard_args`
does.

If the package isn't found, configure stops and shows the versions it saw. If the
package is there but the target isn't, it lists the package's targets. Usually a
component is missing.

The package's variables and functions, such as `qt_add_resources`, are available as
after `find_package`.

biga doesn't patch, lock or install these packages. Whoever uses your installed libraries
needs them too: see [Install and package](install.md#dependencies-in-the-package).

For Qt, see also [Qt](targets.md#qt).

### Optional packages

Write it in `DEPS` or `PRIVATE_DEPS` by its name, as any other. Where it isn't installed, biga leaves
it out, and the configure log says from which targets:

```cmake
# cmake/biga/deps.cmake
biga_find_dependency(Wayland::Client OPTIONAL)
```

```cmake
# targets/window/CMakeLists.txt
biga_make_lib(window SHARED PRIVATE_DEPS Wayland::Client)
if(TARGET Wayland::Client)
  target_compile_definitions(${BIGA_TARGET} PRIVATE HAVE_WAYLAND)
endif()
```

- Your code must build without it. `if(TARGET ...)` tells you if it is there, to define a macro as above or
  to `EXCLUDE` files.
- A name that isn't declared `OPTIONAL` still stops configure, so a typo doesn't go unseen.
- If the declaration is inside `if(LINUX)`, write `linux:Wayland::Client`, as on the other systems biga
  doesn't know about it.

### Libraries without a CMake package

Many system libraries come without one. `biga add --system` adds them too:

```
$ biga add --system LibUSB
biga: LibUSB has no CMake target: found by its file, usb-1.0, and its header, libusb-1.0/libusb.h
Added LibUSB::LibUSB to cmake/biga/deps.cmake (found 1.0.27)
```

It asks this machine's `pkg-config` for the file and the directory, and looks in your code for
the header you include. If it can't tell, it asks you both. The line that it writes doesn't
use `pkg-config`, so it works on any system:

```cmake
biga_find_dependency(LibUSB::LibUSB LIBRARY usb-1.0 HEADER libusb.h INCLUDE_DIR libusb-1.0)
```

| Argument | |
|---|---|
| The first one | The name you want for it in `DEPS`, `<name>::<name>`. |
| `LIBRARY` | The name of its file, without `lib` and the extension: `usb-1.0` for `libusb-1.0.so`. If it changes between systems or versions, write all of them: `botan-3 botan-2`. The first that is there is used. |
| `HEADER` | What your `#include` says. |
| `INCLUDE_DIR` | Only if that doesn't start in `include/` itself: the directory in it. It can be several, too. |

- `COMPILERS`, `DEV` and `OPTIONAL` work as above. `VERSION` doesn't: a file doesn't tell its
  version.
- It is one file. For a library with several, write a `Find<package>.cmake` that makes a target.
- To look in another place, add it to `CMAKE_PREFIX_PATH` in a
  [personal preset](configuration.md#personal-presets).
- On Windows, its DLL isn't copied next to your program.
- If your installed library has it in `DEPS`, your package looks for it in the same way.

### vcpkg and Conan

Both work through a toolchain file. Set it in a preset: in `CMakePresets.json` if
everyone uses it, or in your [personal presets](configuration.md#personal-presets):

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

Then run `biga build --preset ana-vcpkg`, and `biga_find_dependency()` finds their
packages.

#### Conan 2

1. List the packages in `conanfile.txt`, in the project's root, with these two generators:

   ```ini
   [requires]
   fmt/[>=11]
   openssl/[>=3]

   [generators]
   CMakeDeps
   CMakeToolchain
   ```

2. Install them, once per build type you use. The first time on a machine, run
   `conan profile detect` before:

   ```sh
   conan install . --output-folder=.build/conan --build=missing -s build_type=Debug -c tools.cmake.cmaketoolchain:generator=Ninja -c tools.cmake.cmaketoolchain:user_presets=
   conan install . --output-folder=.build/conan --build=missing -s build_type=Release -c tools.cmake.cmaketoolchain:generator=Ninja -c tools.cmake.cmaketoolchain:user_presets=
   ```

3. In the preset, set `"toolchainFile":
   "${sourceDir}/.build/conan/conan_toolchain.cmake"`. One based on `debug` and another on
   `release` can use the same file. Don't call the preset `conan`: its build directory
   would be Conan's, `.build/conan`.
4. With that preset active (`biga build --preset ana-conan`), add and link them:

   ```sh
   biga add --system fmt
   biga add --system OpenSSL::SSL
   biga link OpenSSL::SSL app
   ```

- `conan install` prints each package's `find_package` name, which `biga add --system`
  takes. Of the targets it prints, `openssl::openssl` is all of OpenSSL, and only Conan
  has it. Prefer `OpenSSL::SSL`, which works with any OpenSSL.
- `conan install` uses Release unless you say otherwise. When a package isn't installed
  for the build type you configure, biga says so in a `biga: maybe:` line. Without that
  install, the build doesn't find its headers, or finds another copy's and fails to link.
- `generator=Ninja` is what biga's presets use. Without it, with Visual Studio's compiler,
  Conan's toolchain file is for another generator and the configure fails.
- `user_presets=` keeps Conan from adding its own presets to `CMakeUserPresets.json`. They
  point at `.build/conan`, so without that directory no preset would load.
- `biga clean` deletes `.build/conan` too: run `conan install` again after it.
- A project that uses your installed library needs, from its own `conan install`, the
  packages in its headers too. If the library is STATIC, it needs all of them.

Get each library from one place: with `biga_import_dependency`, or from the package
manager.

## Prebuilt libraries

For libraries that come only as binaries, such as a proprietary SDK:

```cmake
if(WIN32)
  biga_import_prebuilt(ndi::ndi DIR sdk/ndi LIB lib/ndi.lib DLL bin/ndi.dll)
else()
  biga_import_prebuilt(ndi::ndi DIR sdk/ndi LIB lib/libndi.so)
endif()
```

| Keyword | |
|---|---|
| `DIR` | The library's root, absolute or relative to the project. |
| `INCLUDE_DIR` | Its include directory, relative to `DIR`. Default: `include`. |
| `LIB` | The file to link, relative to `DIR`: `.so`, `.dylib`, `.a` or `.lib`. Leave it out if there are only headers. |
| `DLL` | On Windows, the DLL, relative to `DIR`. Leave it out if the SDK's installer puts it on `PATH`. |
| `DEFINES` | Preprocessor definitions for the targets that use it. |
| `OPTIONAL` | If `DIR` is missing, go on without it, as with [optional packages](#optional-packages). |

- On Windows, the build copies the DLL next to each executable that uses it.
- `biga install` and `biga package` include the DLL, `.so` or `.dylib`, but not the
  headers. So use these libraries in executables, or in `PRIVATE_DEPS` of a SHARED
  library, not in the `DEPS` of an installed one.
- The DLLs of packages from `biga_find_dependency` are copied too, if the package says
  where they are.
- Include the headers as the SDK's documentation does: `#include <sl/Camera.hpp>`, not
  `"Camera.hpp"`.

## Files loaded at run time

Fonts, data, or libraries that the program loads by itself aren't linked, so no build
system knows about them. `biga_runtime_files` copies them next to the executables, and
installs them there:

```cmake
biga_runtime_files("${OPENSSL_ROOT_DIR}/bin/libssl-3-x64.dll" "${OPENSSL_ROOT_DIR}/bin/libcrypto-3-x64.dll")
biga_runtime_files(SampleProject)                                  # a directory: bin/SampleProject/
biga_runtime_files(third_party/fonts/ui.ttf DESTINATION fonts)     # bin/fonts/ui.ttf
```

They are copied again when they change. Call it in a target's `CMakeLists.txt`, and
`biga run` for that target always has them. In `cmake/biga/deps.cmake`, a full build copies
them.

They are installed if the target of that `CMakeLists.txt` is. Those of a test, or of a
target with `NO_INSTALL`, stay in the build: a test's data and keys never go in your package.

### Files your build creates

For a file that a build step writes, such as a compiled shader, ask biga for the path and
write to it. Do both in the same `CMakeLists.txt`:

```cmake
biga_make_exe(app)
biga_runtime_files(GENERATED shaders/blit.spv OUTPUT_VARIABLE spv)
add_custom_command(OUTPUT "${spv}" COMMAND glslc "${CMAKE_CURRENT_SOURCE_DIR}/blit.frag" -o "${spv}"
  DEPENDS blit.frag)
```

The app finds it in `shaders/blit.spv` next to the executable, built and installed.

For Qt's own files, use Qt's deploy script: see [Shipping Qt](targets.md#shipping-qt). It
works together with `biga_runtime_files`.

## Submodules

biga fetches all the git submodules of a dependency. To skip the ones its build doesn't
need, such as tests or docs:

```cmake
biga_import_dependency(bar::bar GITHUB org/bar TAG v1
  SUBMODULES third_party/zlib third_party/re2)         # only these
biga_import_dependency(foo::foo GITHUB org/foo TAG v2
  SUBMODULES OFF)                                      # none
```

If a submodule is a library you also import, you get two copies of it. Skip the
submodule, if the dependency has an option to use an outside copy.

## Lock file

Configure writes the exact commit of each dependency to `cmake/biga/deps.lock`. Commit this
file. Everyone then builds the same code, even if a tag moves or `TAG` is a branch.

- **To update a branch**, use [`biga update`](#biga-update).
- **To follow a moved tag**, delete its line and run `biga clean --deps`. The next
  configure fetches it again.
- **If you change a URL or a `TAG`**, its line is updated for you.
- **A dependency inside `if(WIN32)`** keeps its line when you configure on another system.
  That works for imports written in a `.cmake` file of the project's `cmake/` or `cmake/biga/` directory.
- **If configure says the lock is stale**, the tag was moved and the server doesn't give
  the old commit any more. Delete the line.

In CI, `biga build --locked` (`-D BIGA_DEPS_LOCKED=ON`) checks that you committed it: if
a dependency isn't there, configure stops instead of adding it. Lines for other
dependencies, such as those of another system, are fine. Like the other checks, it stays
on in that build directory until `--no-locked`.

`-D BIGA_DEPS_LOCK=<file>` uses another file, and `-D BIGA_DEPS_LOCK=` none.

With [biga inside biga](subprojects.md#biga-inside-biga), only the outermost project's
lock is used, and it lists the dependencies of all of them. If the parent is a plain CMake
project, biga reads your lock but doesn't change it.

## Without network

If the sources are here, in `.deps/` or [built once per machine](#build-dependencies-once),
configure works without network.

`biga build --offline` (`-D BIGA_DEPS_OFFLINE=ON`) never tries it: if the sources of a
dependency aren't here, configure stops and names it. It still uses
[mirrors](#mirrors) that are directories of your machine. What a dependency downloads
by itself is up to it: with git, while it configures, it fails; in other ways, or while it
builds, it still can. Like the other checks, it stays on in that build directory until
`--no-offline`.

### biga vendor

```sh
biga vendor                  # or: cmake --preset debug -D BIGA_VENDOR=ON
git add cmake/biga/vendor
```

It copies the sources of your dependencies into `cmake/biga/vendor/`. Once you commit them,
the project builds from a clone without network, even if a library's repository is gone.

- They are the original files, byte by byte. Only `.gitignore` and `.gitattributes` get
  `.vendored` added to their names, so that your git doesn't apply them.
- Your patches stay in `cmake/biga/patches/`, and are applied when configure takes the sources
  from there.
- Don't edit them: configure stops if they aren't what `biga vendor` wrote, and running it
  again mends them. For changes, use a [patch](#changing-a-dependency).
- `biga add`, `biga update` and `biga remove` keep it up to date: commit what they change
  there. After changing `cmake/biga/deps.cmake` by hand, run `biga vendor` again. Until then,
  configure fetches what is new, and warns.
- To stop using it, delete `cmake/biga/vendor/`.
- It has the dependencies of the system you run it on. Run it on each one if they differ:
  it keeps the rest.
- What a dependency downloads by itself isn't there. `biga vendor` names what it gets with
  CMake's `FetchContent`.
- biga itself isn't there either. The first configure needs the `biga` command of the
  project's release, or [another way to load it](project.md#which-biga-a-project-loads).

## Mirrors

To fetch from another server, for example in an offline network, map the start of each
URL to a mirror:

```sh
cmake --preset debug -D "BIGA_DEPS_MIRROR=https://github.com/=https://git.corp/github/;https://gitlab.com/=https://git.corp/gitlab/"
# or for every project on the machine:
export BIGA_DEPS_MIRROR="https://github.com/=https://git.corp/github/"
```

- The first one that matches is used. `GITHUB org/repo` is
  `https://github.com/org/repo.git`.
- The mirror must have the same tags and commits.
- The lock file keeps the original URLs, so it works with and without the mirror.
- git's own `url.<mirror>.insteadOf` setting works too, for every git command.
- biga itself isn't fetched from there. Set
  `-D BIGA_GIT_REPOSITORY=https://git.corp/github/byBretema/biga.git`.
