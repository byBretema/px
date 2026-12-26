# Dependencies

How to use third-party libraries: fetched from git, installed on the system, or
shipped as binaries.

Declare them in `cmake/deps.cmake`:

```cmake
px_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt          # or GITLAB, BITBUCKET, CODEBERG, REPOSITORY <url>
  TAG         11.1.4              # tag, branch or commit
  OPTIONS     FMT_TEST=OFF        # the library's own CMake options
)
```

Then list them in the targets that use them:

```cmake
px_make_exe(app DEPS fmt::fmt)
```

| Where the library comes from | Use |
|---|---|
| A git repository | `px_import_dependency`: this section |
| The system, an installer, vcpkg or Conan | `px_find_dependency`: [System packages](#system-packages) |
| Binaries without source code | `px_import_prebuilt`: [Prebuilt libraries](#prebuilt-libraries) |

## px add

`px add` writes that block for you:

```sh
px add fmtlib/fmt                               # GitHub, the latest release
px add fmtlib/fmt@11.1.4                        # a version, tag, branch or full commit
px add gl:libeigen/eigen@3.4.0                  # gh: GitHub, gl: GitLab, bb: Bitbucket, cb: Codeberg
px add git@git.example.com:team/lib.git@v2.1    # any other git URL
```

It fetches the library, looks up its CMake targets and checks that the project still
configures. If something fails, `cmake/deps.cmake` stays as it was.

A repository can define several libraries. Then `px add` asks which one you want:

```
$ px add libsdl-org/SDL@3.2.0
px: SDL has several libraries. Which one?
  1. SDL3::SDL3
  2. SDL3::SDL3_test
  3. SDL3::Headers
```

`--target SDL3::SDL3` answers beforehand. If you misspell it, px asks about the closest
name. Without a terminal, as in CI, it doesn't ask: it fails and lists the names.

- The latest release is the highest version among the tags. Pre-releases, variants
  (`-docking`) and tags such as `nightly` don't count. If there is none, px asks for
  `@<version>`.
- A library without CMake is added for its headers, from `include/` or the root.
  `--include-dir` changes the directory.
- For `OPTIONS` or other keywords, edit the block afterwards.

Some libraries are fetched, but don't configure as they are: a package they need isn't
installed, or they need an option. px says why and asks whether to leave the block in
`cmake/deps.cmake` anyway, for you to finish. `--keep` leaves it without asking:

```cmake
# TODO: it doesn't configure yet, `px config` says why. curl::curl is a guess: the name of its CMake target.
px_import_dependency(curl::curl
  GITHUB  curl/curl
  TAG     curl-8_11_0
  # OPTIONS  <NAME>=<value>
)
```

The project doesn't configure until you finish that block or remove it with `px remove`.

After adding it, `px add` asks which targets use the library, as `px link` does. Press
Enter with nothing marked to leave that for later.

## px link and px unlink

`px link` chooses which targets use a dependency. It asks for the dependency and then for
the targets: arrows to move, Space to mark, Enter to accept.

```
$ px link
px: Which dependency? (Enter)
> fmt::fmt      used by app
  myproj::util  not used  (this project's)
px: Who uses fmt::fmt? (Space marks, Enter)
  [x] app    executable
> [x] util   shared library
  [ ] tests  each one-file test
```

Unmarking a target removes the dependency from it. `px unlink` asks only about the
targets that use it. With arguments, neither asks:

```sh
px link fmt                     # asks only for the targets
px link fmt app util            # adds it to both
px link Eigen3 app              # Eigen3::Eigen, the only one of Eigen3
px link fmt util --private      # in PRIVATE_DEPS: only its .cpp files use it
px unlink fmt app
px link util app                # one of your own libraries
```

- They edit `DEPS` in the target's `CMakeLists.txt` and leave the rest as it is. In a
  shared or static library, `px link` asks whether it goes in `DEPS` or `PRIVATE_DEPS`
  ([Linking](targets.md#linking)). With arguments, it is `DEPS` without `--private`.
- `tests` is the `px_make_tests()` of `tests/`: its one-file tests share their `DEPS`.
- They check that the project still configures. If it doesn't, the files stay as they were.
- An installed library needs the install rules of what is in its `DEPS`, and many libraries
  turn them off inside another project. `px link` finds the library's option for it
  (`FMT_INSTALL=ON`) and asks before adding it to its `OPTIONS`. Without a terminal, it
  adds it and says so.
- They don't edit a target made inside an `if()`, a loop or a function. They tell you
  which line to change.
- When nobody uses the dependency any more, the menus offer to remove it from
  `cmake/deps.cmake` too. With arguments, px only tells you.
- Without a terminal, as in CI, they don't ask: they fail and list the choices.

## px remove

```sh
px remove fmt
```

The opposite of `px add`: it removes the dependency from `cmake/deps.cmake` and from every
target that uses it, after asking. Without a name, it asks which one. Without a terminal,
it doesn't ask.

If something else names it, such as a `target_link_libraries()` of yours, px changes
nothing and lists those lines. The `#include` lines in your code are yours to remove.

## px update

`px update` looks for newer releases of the dependencies px fetches, and asks which ones to
move to:

```
$ px update
px: 4 up to date
px: Which ones to update? (Space marks, Enter)
> [x] glm::glm  1.0.1  -> 1.0.3
  [ ] fmt::fmt  11.1.4 -> 12.2.1  may break
```

The marked ones keep their major version (and their minor, in 0.x). With names, it doesn't
ask:

```sh
px update fmt           # to the latest release, even if it may break
px update fmt@11.2.0    # to that version, older ones too
px update fmt glm
```

- It changes the `TAG` in `cmake/deps.cmake`, one dependency at a time, and configures. One
  that fails goes back to its version, and the others stay.
- It doesn't build. Run `px build` and `px test` afterwards to see if your code needs
  changes.
- If `TAG` is a branch, it moves to the branch's last commit in `cmake/deps.lock`.
- It leaves alone a `TAG` that is a commit, comes from a variable or is inside an `if()`,
  and says so.
- Without a terminal, as in CI, `px update` changes nothing: it lists the updates and
  fails if there are any.

## Keywords of px_import_dependency

| Keyword | |
|---|---|
| `GITHUB`, `GITLAB`, `BITBUCKET`, `CODEBERG` | `<org>/<repo>`. |
| `REPOSITORY` | Any git URL, instead of the above. |
| `TAG` | A tag, a branch or a commit. |
| `OPTIONS` | The library's CMake options, as `NAME=value`. px warns about one the library never reads. |
| `DEFINES` | Preprocessor definitions for the targets that use it, such as `ASIO_STANDALONE`. |
| `INCLUDE_DIR` | Its include directory, relative to its root (`include`, or `.`). Usually px finds it. |
| `PATCH` | Changes to apply after fetching: [Changing a dependency](#changing-a-dependency). |
| `SUBMODULES` | `OFF`, or the ones to fetch: [Submodules](#submodules). |
| `BUILD_TYPE` | Another build type for this one: [Deps build as your project](#deps-build-as-your-project). |
| `COMPILERS` | Minimum compiler versions, checked before fetching: `GNU=13 Clang=18`. |
| `PACKAGE` | Its `find_package` name, if it isn't the part before `::`. |
| `INSTALL_HEADERS` | px installs its headers, instead of running its install rules. With directories or files after it, only those and what they include: `INSTALL_HEADERS Eigen unsupported`. For header-only libraries. |
| `DUPLICATE_OK` | No warning if several shared libraries have a copy: [One copy per shared lib](targets.md#one-copy-per-shared-lib). |

### When you change the version

px drops the option values the old version left in the build directory, so you get the
new version's defaults, the same as in a clean build directory. It does the same when
you change `OPTIONS`. Options you set yourself, with `-D`, in a preset or in the cache,
stay.

## Naming a dependency

The name you give, `<ns>::<name>`, should match a CMake target of the library. px looks
for `<ns>::<name>`, `<name>`, `<ns>_<name>`, `<package>::<package>` and `<package>`, in
that order. The configure log shows the one it found.

If there is none, configure warns and lists the library's targets. Use one of those as
the name:

```cmake
px_import_dependency(SDL3::SDL3 GITHUB libsdl-org/SDL TAG release-3.2.0)
```

To use two targets of the same repository, import it twice. Put `OPTIONS` and
`BUILD_TYPE` in the first import: it is the one that configures the library, and px
warns if a later one asks for something else.

If px can't find the include directory, configure stops and asks for `INCLUDE_DIR`.
This happens when a library has no CMake target, or its target declares no directory or
several.

## Options

Don't use generator expressions (`$<...>`) for conditions in `OPTIONS`: an `if()` in the
library sees only their text, and configure warns. Compute a variable first:

```cmake
set(c_only OFF)
if(NOT NASM)
  set(c_only ON)
endif()
px_import_dependency(svt::svt ... OPTIONS COMPILE_C_ONLY=${c_only})
```

### Shared or static

Each library uses its own default, which is static for most. To choose, set it for that
library only:

```cmake
OPTIONS BUILD_SHARED_LIBS=ON
```

`-D BUILD_SHARED_LIBS=ON` changes the default of all of them. Don't use a plain
`set(BUILD_SHARED_LIBS ...)`: it hides the `OPTIONS` of every library after it, and
configure warns.

`BUILD_TESTING` works the same way: set it for each library that needs it.

### What a dependency can't change

A library's CMake can't change your targets. If it sets something global, such as
`CMAKE_CXX_FLAGS` in the cache, px undoes it and warns with the library's name.

### Tools a dependency needs

If a library needs a tool to build, such as nasm, look for it before the import. Then
configure stops with a clear message if it is missing:

```cmake
find_program(NASM nasm REQUIRED)
```

### Warnings from dependencies

px hides the compiler warnings and configure messages of your dependencies, but not
their errors. `px build --deps-warnings` shows them.

## Where sources are

Dependencies are fetched once into `.deps/`, and all your build directories use them.
They are fetched again only when you change the URL, the `TAG` or a patch.

You can share a directory between projects with `PX_DEPS_DIR`. It holds one version of
each library, so those projects must use the same `TAG` and patches. If they don't, each
one fetches its own version again over the other's.

To use a header outside the library's include directory, get its path:

```cmake
px_dep_source_dir(foo::foo foo_dir)
target_include_directories(${PX_TARGET} SYSTEM PRIVATE "${foo_dir}/code")
```

## Changing a dependency

You can edit a library's sources in `.deps/<name>-src` to debug it. px doesn't
overwrite your changes: if it needs to fetch the library again, configure stops and
prints the commands to save them as a patch.

To keep the changes, use `PATCH` with one or more files, applied in order after
fetching:

```cmake
px_import_dependency(fmt::fmt
  GITHUB fmtlib/fmt
  TAG    11.1.4
  PATCH  ${CMAKE_CURRENT_LIST_DIR}/patches/fmt.patch
)
```

A patch is a git diff (`.patch`, `.diff`) or a CMake script (`.cmake`). See
[cmake/patches/README.md](../template/cmake/patches/README.md) in your project for how
to write them.

### A library without CMake

Write its `CMakeLists.txt` from a `.cmake` patch:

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

Then add `PATCH ${CMAKE_CURRENT_LIST_DIR}/patches/noise.cmake` to its
`px_import_dependency`.

`PX_DEP_SOURCE_DIR` is where the library is while the script runs. It is a temporary
directory, so use relative paths in the files you write.

## Deps build as your project

Dependencies build with your build type: Debug in a Debug build, Release in a Release
one. You can step into them with the debugger.

To make a Debug build faster, build them in Release. For all of them, use
`-D PX_DEPS_BUILD_TYPE=Release`. For a heavy one:

```cmake
px_import_dependency(protobuf::libprotobuf ... BUILD_TYPE Release)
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

Some libraries come from the system, an SDK installer, vcpkg or Conan. px finds them
instead of fetching them. `px add --system` declares them:

```sh
px add --system ZLIB                         # asks which library, if it has several
px add --system OpenSSL::SSL OpenSSL::Crypto
px add --system Qt6::Widgets@6.5             # 6.5 or newer
```

The name is the one of CMake's `find_package`, with its upper and lower case. px looks for
it with your preset, so it also sees vcpkg's and Conan's. It must be installed already.

Some packages name their library without `::`, and it works the same: `px add --system
glfw3` writes `px_find_dependency(glfw PACKAGE glfw3)`, and the target lists `glfw`.

A package with components lists only those. To also see what else it defines, such as
Qt's private libraries, use `--all`. By its name you can add it directly:

```sh
px add --system Qt6 --all
px add --system Qt6::GuiPrivate              # in component Gui, which px writes
```

It writes a line like these, which you can also write by hand:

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
| The first one | The package's target, `<package>::<name>` or a plain name. Use the same in `DEPS`. |
| `PACKAGE` | Its `find_package` name, if it isn't the part before `::`, or the plain name. |
| `VERSION` | Minimum version. |
| `COMPONENTS` | `find_package` components. |
| `COMPILERS` | Minimum compiler versions, as in `px_import_dependency`. |
| `OPTIONAL` | If it isn't found, go on without the target. Check with `if(TARGET ...)`. |

If the package isn't found, configure stops and shows the versions it saw. If the
package is there but the target isn't, it lists the package's targets. Usually a
component is missing.

The package's variables and functions, such as `qt_add_resources`, are available as
after `find_package`.

px doesn't patch, lock or install these packages. Whoever uses your installed libraries
needs them too: see [Install and package](install.md#dependencies-in-the-package).

For Qt, see also [Qt](targets.md#qt).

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

Then run `px build --preset ana-vcpkg`, and `px_find_dependency()` finds their packages.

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

3. In the preset, set `"toolchainFile": "${sourceDir}/.build/conan/conan_toolchain.cmake"`.
   One based on `debug` and another on `release` can use the same file.
4. With that preset active (`px build --preset ana-conan`), add and link them:

   ```sh
   px add --system fmt
   px add --system OpenSSL::SSL
   px link OpenSSL::SSL app
   ```

- `conan install` prints each package's `find_package` name, which `px add --system` takes.
  Of the targets it prints, `openssl::openssl` is all of OpenSSL, and only Conan has it.
  Prefer `OpenSSL::SSL`, which works with any OpenSSL.
- `conan install` uses Release unless you say otherwise. When a package isn't installed for
  the build type you configure, px says so in a `px: maybe:` line. Without that install, the
  build doesn't find its headers, or finds another copy's and fails to link.
- `generator=Ninja` is what px's presets use. Without it, with Visual Studio's compiler,
  Conan's toolchain file is for another generator and the configure fails.
- `user_presets=` keeps Conan from adding its own presets to `CMakeUserPresets.json`. They
  point at `.build/conan`, so without that directory no preset would load.
- `px clean` deletes `.build/conan` too: run `conan install` again after it.
- A project that uses your installed library needs the packages in its headers too, from
  its own `conan install`.

Get each library from one place: with `px_import_dependency`, or from the package
manager.

## Prebuilt libraries

For libraries that come only as binaries, such as a proprietary SDK:

```cmake
if(WIN32)
  px_import_prebuilt(ndi::ndi DIR sdk/ndi LIB lib/ndi.lib DLL bin/ndi.dll)
else()
  px_import_prebuilt(ndi::ndi DIR sdk/ndi LIB lib/libndi.so)
endif()
```

| Keyword | |
|---|---|
| `DIR` | The library's root, absolute or relative to the project. |
| `INCLUDE_DIR` | Its include directory, relative to `DIR`. Default: `include`. |
| `LIB` | The file to link, relative to `DIR`: `.so`, `.dylib`, `.a` or `.lib`. Leave it out if there are only headers. |
| `DLL` | On Windows, the DLL, relative to `DIR`. Leave it out if the SDK's installer puts it on `PATH`. |
| `DEFINES` | Preprocessor definitions for the targets that use it. |
| `OPTIONAL` | If `DIR` is missing, go on without the target. Check with `if(TARGET ndi::ndi)`. |

- On Windows, the build copies the DLL next to each executable that uses it.
- `px install` and `px package` include the DLL, `.so` or `.dylib`, but not the headers.
  So use these libraries in executables, or in `PRIVATE_DEPS` of a SHARED library, not in
  the `DEPS` of an installed one.
- The DLLs of packages from `px_find_dependency` are copied too, if the package says where
  they are.
- Include the headers as the SDK's documentation does: `#include <sl/Camera.hpp>`, not
  `"Camera.hpp"`.

## Files loaded at run time

Fonts, data, or libraries that the program loads by itself aren't linked, so no build
system knows about them. `px_runtime_files` copies them next to the executables, and
installs them there:

```cmake
px_runtime_files("${OPENSSL_ROOT_DIR}/bin/libssl-3-x64.dll" "${OPENSSL_ROOT_DIR}/bin/libcrypto-3-x64.dll")
px_runtime_files(SampleProject)                                  # a directory: bin/SampleProject/
px_runtime_files(third_party/fonts/ui.ttf DESTINATION fonts)     # bin/fonts/ui.ttf
```

They are copied again when they change. Call it in a target's `CMakeLists.txt`, and
`px run` for that target always has them. In `cmake/deps.cmake`, a full build copies
them.

### Files your build creates

For a file that a build step writes, such as a compiled shader, ask px for the path and
write to it. Do both in the same `CMakeLists.txt`:

```cmake
px_make_exe(app)
px_runtime_files(GENERATED shaders/blit.spv OUTPUT_VARIABLE spv)
add_custom_command(OUTPUT "${spv}" COMMAND glslc "${CMAKE_CURRENT_SOURCE_DIR}/blit.frag" -o "${spv}"
  DEPENDS blit.frag)
```

The app finds it in `shaders/blit.spv` next to the executable, built and installed.

For Qt's own files, use Qt's deploy script: see [Shipping Qt](targets.md#shipping-qt). It
works together with `px_runtime_files`.

## Submodules

px fetches all the git submodules of a dependency. To skip the ones its build doesn't
need, such as tests or docs:

```cmake
px_import_dependency(bar::bar GITHUB org/bar TAG v1
  SUBMODULES third_party/zlib third_party/re2)         # only these
px_import_dependency(foo::foo GITHUB org/foo TAG v2
  SUBMODULES OFF)                                      # none
```

If a submodule is a library you also import, you get two copies of it. Skip the
submodule, if the dependency has an option to use an outside copy.

## Lock file

Configure writes the exact commit of each dependency to `cmake/deps.lock`. Commit this
file. Everyone then builds the same code, even if a tag moves or `TAG` is a branch.

- **To update a branch**, use [`px update`](#px-update).
- **To follow a moved tag**, delete its line and run `px clean --deps`. The next configure
  fetches it again.
- **If you change a URL or a `TAG`**, its line is updated for you.
- **If configure says the lock is stale**, the tag was moved and the server doesn't give
  the old commit any more. Delete the line.

`-D PX_DEPS_LOCK=<file>` uses another file, and `-D PX_DEPS_LOCK=` none.

With [px inside px](subprojects.md#px-inside-px), only the outermost project's lock is
used, and it lists the dependencies of all of them. If the parent is a plain CMake
project, px reads your lock but doesn't change it.

## Mirrors

To fetch from another server, for example in an offline network, map the start of each
URL to a mirror:

```sh
cmake --preset debug -D "PX_DEPS_MIRROR=https://github.com/=https://git.corp/github/;https://gitlab.com/=https://git.corp/gitlab/"
# or for every project on the machine:
export PX_DEPS_MIRROR="https://github.com/=https://git.corp/github/"
```

- The first one that matches is used. `GITHUB org/repo` is
  `https://github.com/org/repo.git`.
- The mirror must have the same tags and commits.
- The lock file keeps the original URLs, so it works with and without the mirror.
- git's own `url.<mirror>.insteadOf` setting works too, for every git command.
- px itself isn't fetched from there. Set
  `-D PX_GIT_REPOSITORY=https://git.corp/github/byBretema/px.git`.
