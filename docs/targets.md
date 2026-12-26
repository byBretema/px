# Targets

How to make executables, libraries, plugins and tests, and say what they use.

Each directory under `projects/` is one target. `px new` creates it:

```sh
px new app              # an executable
px new util --lib       # a shared library (--static, --header and --module: other kinds)
px new util --test      # a test, tests/test_util.cpp
```

Its `CMakeLists.txt` is usually one line. Every source file in the directory is
compiled, so there are no file lists to keep up to date:

```cmake
px_make_exe(app DEPS myproj::util fmt::fmt)
px_make_lib(util STATIC DEPS glm::glm PRIVATE_DEPS fmt::fmt)
px_make_lib(net SHARED PRIVATE_DEPS asio::asio)
px_make_lib(math HEADER_ONLY DEPS glm::glm)
px_make_lib(encoder MODULE DEPS svt::svt)
px_make_test(test_util DEPS myproj::util)
```

If you create a directory by hand, add it to `projects/CMakeLists.txt`:
`add_subdirectory(<name>)`.

## Kinds of library

| Kind | |
|---|---|
| `SHARED` | A `.so`, `.dylib` or `.dll`. |
| `STATIC` | An archive, linked into what uses it. |
| `HEADER_ONLY` | Only headers, nothing to compile. |
| `MODULE` | A plugin, loaded at run time: see [Plugins](#plugins). |

## Keywords

| Keyword | For | |
|---|---|---|
| `DEPS` | all | What the target uses: [Linking](#linking). |
| `PRIVATE_DEPS` | `SHARED`, `STATIC` | What only the `.cpp` files use: [Linking](#linking). |
| `EXCLUDE` | all | Files or directories to leave out: [Which files are compiled](#which-files-are-compiled). |
| `LTO ON` or `LTO OFF` | compiled targets | Link-time optimization of this target: [LTO](#lto). |
| `PCH` | compiled targets | Precompiled headers: [Precompiled headers](#precompiled-headers). |
| `GUI` | executables | A desktop app: [Desktop apps](#desktop-apps). |
| `NO_INSTALL` | executables, libraries | Built, but not installed: [What is installed](install.md#what-is-installed). |
| `INSTALL` | libraries | Installed even if only `NO_INSTALL` targets use it. |
| `VERSION <x.y.z>`, `VERSION OFF` | `SHARED` | Its own version, or none: [Version of SHARED libraries](#version-of-shared-libraries). |
| `DUPLICATE_OK` | `STATIC` | No warning about its copies: [One copy per shared lib](#one-copy-per-shared-lib). |
| `LEGACY_INCLUDES` | libraries | Old include paths keep working: [Old include paths](#old-include-paths). |
| `INTERNALS_OF` | `px_make_test` | A library's unexported code: [Testing unexported code](#testing-unexported-code). |

## Linking

A target sees only what it lists. Nothing reaches it by accident.
[`px link`](dependencies.md#px-link-and-px-unlink) edits these lists for you.

- `DEPS` is what the target uses. On a library, put here what its public headers
  use, because the library's users get it too.
- `PRIVATE_DEPS` is what only the library's `.cpp` files use. Its users don't see
  it. For a SHARED library, it isn't in the installed package either.

Link your own targets as `<project>::<name>` (`myproj::util`), not as `util`.
That name also works wherever CMake takes a target, such as the `COMMAND` of a
custom command or `$<TARGET_FILE:myproj::app>`.

### System libraries

Libraries without a CMake target go in by name. A prefix links one on that system
only:

```cmake
px_make_lib(audio SHARED PRIVATE_DEPS windows:winmm macos:"-framework Cocoa" linux:${CMAKE_DL_LIBS})
```

The prefixes are `windows:`, `linux:`, `macos:` and `unix:` (anything but
Windows). `linux:${CMAKE_DL_LIBS}` is what code using `dlopen` needs on older
Linux systems.

For packages with CMake support, such as Qt or OpenSSL, see
[System packages](dependencies.md#system-packages).

### Only headers, or only linking

`$<COMPILE_ONLY:fmt::fmt>` gives a target the headers and definitions of a
dependency without linking it. `$<LINK_ONLY:fmt::fmt>` does the opposite. A plugin
that uses its host's interface needs the first one.

### Changing a target further

After a `px_make_*` call, `${PX_TARGET}` is the target's real name. Use it for
plain CMake calls:

```cmake
px_make_exe(app)
target_compile_definitions(${PX_TARGET} PRIVATE APP_NAME="demo")
```

Don't write the name by hand. A library's is `<project>_<name>`, and an
executable's changes when the project is inside another one.

### A shared library with missing symbols

A SHARED library that uses a symbol it doesn't link fails its own link, not the
program's. Usually a library is missing in its `DEPS` or `PRIVATE_DEPS`.

If it is on purpose (an `LD_PRELOAD` hook, a callback the app defines), allow it on
Linux with:

```cmake
target_link_options(${PX_TARGET} PRIVATE LINKER:-z,undefs)
```

## Including a library's headers

Include a library's headers as `<project>/<library>/<path in its directory>`:

```cpp
#include "myproj/util/geo/vec.hpp"   // projects/util/geo/vec.hpp
```

The path is the same once installed. You don't create the `myproj/util/`
directories: px makes these paths work. Two libraries can both have a `types.hpp`
without conflict.

Inside the library, relative includes (`"vec.hpp"`) and includes from its own
directory (`"geo/vec.hpp"`) work too.

## Exporting symbols

A SHARED library exports only what you mark with its macro,
`<PROJECT>_<NAME>_API`. px generates the header that defines it:

```cpp
#include "myproj/util/export.hpp"

MYPROJ_UTIL_API int add(int a, int b);
```

`px new <name> --lib` writes the include for you. In a STATIC library the macro is
empty, so changing the kind needs no code change.

An `undefined reference` to one of your own functions usually means it isn't
marked.

### Code without export macros

Code written only for Linux often has no such macros. Set this after
`px_post_project()` to export everything:

```cmake
set(CMAKE_CXX_VISIBILITY_PRESET default)
set(CMAKE_VISIBILITY_INLINES_HIDDEN OFF)
```

Windows DLLs still export only what is marked.

### Singletons in headers

A static variable inside an inline function has one copy in each SHARED library
that calls it:

```cpp
static T& instance() { static T t; return t; }   // a different T in each library
```

For a single object, define the function in one library's `.cpp` and mark it with
the macro.

## One copy per shared lib

When two or more SHARED or MODULE libraries link the same static library, each gets
its own copy of it, globals included. A registry, a singleton or a logger's
settings are then different objects in each one. Configure warns, with the name of
the library and where it is copied.

- If it has state to share, make it SHARED. For your own library, use
  `px_make_lib(<name> SHARED)`. For a dependency, use
  `OPTIONS BUILD_SHARED_LIBS=ON`.
- If it has none (fmt, for example), mark it `DUPLICATE_OK` in its `px_make_lib` or
  `px_import_dependency`.

The other side of this: a SHARED library keeps the symbols of the static libraries
it links to itself, so they can't conflict with another copy in the program.

## Which files are compiled

| Files | Extensions |
|---|---|
| Sources | `.cpp .cc .cxx .c` |
| Headers | `.hpp .hh .hxx .h` |
| Inline code that headers include | `.inl .ipp .tpp .tcc` |
| C++20 modules | `.cppm .ixx .ccm .cxxm`: see [C++20 modules](#c20-modules) |
| Objective-C++ and Objective-C, on macOS only | `.mm .m` |
| Windows resources, on Windows only | `.rc` (icon, version info) |

Adding or removing a file reconfigures at the next build.

`EXCLUDE` leaves out files, headers too. It takes patterns relative to the target's
directory. A directory leaves out everything in it:

```cmake
set(other_os win32)
if(WIN32)
  set(other_os posix)
endif()
px_make_lib(osc STATIC EXCLUDE ip/${other_os} *_test.cpp)
```

A second `CMakeLists.txt` inside a target's directory is an error, unless its
directory is excluded.

### Globbing other files

`px_glob` lists files that px doesn't pick up itself, for the commands that take
them:

```cmake
px_make_exe(app GUI DEPS Qt6::Quick)
px_glob(qml *.qml qml/**/*.qml EXCLUDE qml/drafts)
qt_add_qml_module(${PX_TARGET} URI MyProj.App QML_FILES ${qml})
```

- Patterns and results are relative to the current directory.
- `*` and `?` stay inside one directory. `**` goes through all of them.
- `EXCLUDE` takes the same patterns, or a directory.
- `DIRS` lists directories instead of files.
- px warns if a pattern matches nothing. New files reconfigure at the next build.

## Tests

Each source file directly in `tests/` is a test. It passes if it exits with 0.
`px new geo --test` writes `tests/test_geo.cpp`.

```sh
px test          # all of them
px test geo      # one
```

`tests/CMakeLists.txt` lists what they all link:

```cmake
px_make_tests(DEPS myproj::util myproj::geo)
```

Every test links all of them, and loads the shared ones when it starts. If one library is
slow to load or changes how tests behave, give its tests their own directory (below).

`geo.cpp` and `test_geo.cpp` both make a test named `test_geo`.

**Shared code** goes in `tests/common/`. It is compiled once, linked by each test,
and included as `"common/<file>"`.

**A test with its own files or dependencies** gets a directory,
`tests/test_<name>/`. Give it a `CMakeLists.txt` and add it to
`tests/CMakeLists.txt` with `add_subdirectory(test_<name>)`:

```cmake
px_make_test(test_net DEPS myproj::net myproj::tests_common)
```

`myproj::tests_common` is what `tests/common/` holds. If several directories call
`px_make_tests`, it is the first one's.

Tests go in `tests/`. An `add_test()` in a directory under `projects/` runs too, but
configure warns. The tests of your dependencies never run.

## Testing unexported code

Test a library through its public API by default. It is what its users call, and
those tests survive a refactor. For code that is hard to reach that way, there are
two options.

**Split the library.** A test can't link what a SHARED library doesn't export, but a
STATIC one has no such limit. Put the code there, and link it from both:

```cmake
px_make_lib(util_core STATIC)                                  # projects/util_core/
px_make_lib(util SHARED PRIVATE_DEPS myproj::util_core)        # projects/util/
px_make_test(test_util_core DEPS myproj::util_core)            # tests/test_util_core/
```

A test that links both libraries has two copies of the core's static variables, so
link only one of them.

**Use `INTERNALS_OF`** when you can't split it. The test gets all the library's
code, already compiled, instead of linking the library:

```cmake
px_make_test(test_util INTERNALS_OF myproj::util)
```

The test includes the library's headers as usual (`"myproj/util/detail.hpp"`) and
can call anything in them. Two limits:

- It works only with your project's SHARED libraries.
- The test can't also link the library, directly or through another one. Configure
  stops if it does.

Keep it as an exception. Such a test passes even when a public function lacks its
export macro, so keep another test with the library in `DEPS`.

## Checking includes

```sh
px build verify_headers
```

It isn't part of a normal build. The template's CI runs it. It fails on:

- A public header that doesn't compile on its own. It is missing an include.
- A `../` include that leaves the target's directory, such as
  `"../util/detail.hpp"` in `projects/app/`. It skips `DEPS`, so nothing gets
  linked. List the library and include `"myproj/util/detail.hpp"`. In tests, share
  files through `tests/common/`.

It also says, without failing, when a dependency of a shared or static library is in the
wrong list:

- In `DEPS`, but no public header includes it. If only the `.cpp` files use it,
  `px link fmt util --private` moves it to `PRIVATE_DEPS`. Users of your library then
  don't need it.
- In `PRIVATE_DEPS`, but a public header includes it. That header doesn't compile for
  users of your library: `px link fmt util` moves it to `DEPS`.

When px can't be sure, the line starts with `maybe:` and gives the reason: a header
includes a macro, imports a module, or includes the library inside an `#if`. It is said
once, not at every run, so you can ignore it if it's fine.

A `../` that stays inside the target is fine, and so is a commented-out include. One
under `#if 0` still counts.

## What every target gets

| | How to change it |
|---|---|
| C++23 | `set(PX_CXX_STANDARD 20)` before `px_post_project()` |
| Strict warnings | `px build --warnings baseline`, or [`PX_EXTRA_WARNINGS`](configuration.md#customizing) |
| Hardening against memory bugs | `px build --no-hardening`: [Hardening](configuration.md#hardening) |
| LTO in release and profile builds, except in STATIC libraries | `px build --no-lto`, or `LTO OFF` |
| Hidden symbols | [Exporting symbols](#exporting-symbols) |
| Position-independent code | |

Sanitizers, warnings as errors and clang-tidy are off until you ask for them: see
[Configuration](configuration.md#presets-and-checks).

These settings are for your targets only. Dependencies share the compiler cache, the
linker, position-independent code and the output directories, and nothing else.
Users of your installed libraries only get the C++ standard.

## Plugins

A `MODULE` is a library the app loads at run time, with `dlopen` or Qt's
`QPluginLoader`. No target links it.

```cmake
px_make_lib(encoder MODULE DEPS svt::svt)
```

```cpp
#include "myproj/encoder/export.hpp"

extern "C" MYPROJ_ENCODER_API int encoder_init();
```

- Its file has no project prefix (`libencoder.so`, `encoder.dll`), so you can load
  it by name. Two plugins with the same name stop configure.
- It is built next to the executables and installed in `bin/`.
- It takes `DEPS`, not `PRIVATE_DEPS`.
- It can use symbols of the program that loads it.

To put it in a subdirectory, both built and installed:

```cmake
set_target_properties(${PX_TARGET} PROPERTIES
  LIBRARY_OUTPUT_DIRECTORY ${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/plugins)
```

On macOS, each `GUI` app's bundle also gets a copy, in `Contents/PlugIns/` with the
same subdirectory. The app must look there: `<exe dir>/../PlugIns/plugins`. Qt does
it for you. px doesn't sign bundles, so sign the installed one.

### File names of other libraries

Other libraries are named `lib<project>_<name>` (`libmyproj_util.so`). If something
loads one by name, rename it:

```cmake
set_target_properties(${PX_TARGET} PROPERTIES OUTPUT_NAME util)
```

### Version of SHARED libraries

With `project(myproj VERSION 1.4.2)`, a SHARED library is built as
`libmyproj_util.so.1.4.2`, with `libmyproj_util.so.1` and `libmyproj_util.so`
linking to it (`libmyproj_util.1.dylib` on macOS; a DLL's name doesn't change).
Programs load `libmyproj_util.so.1`, so version 2 can be installed next to it and is
never loaded in its place.

While the major is 0, a new minor counts as incompatible too: `libmyproj_util.so.0.4`.
Raise the version when you break the ABI.

A library can have its own version, or none:

```cmake
px_make_lib(util SHARED VERSION 5.0.1)   # libmyproj_util.so.5
px_make_lib(util SHARED VERSION OFF)     # just libmyproj_util.so
```

## Desktop apps

```cmake
px_make_exe(app GUI DEPS Qt6::Widgets)
```

- **Windows**: no console window opens. `main()` is still the entry point, and what
  it prints goes nowhere.
- **macOS**: the app is an `.app` bundle. `px run` and `px install` handle it.
- **Linux**: nothing changes.

### Icon

| System | |
|---|---|
| Windows | A `.rc` file in the target's directory that names the `.ico`: `1 ICON "app.ico"`. |
| macOS | An `.icns` file in the target's directory. If there are several, the app's is `<name>.icns`, or the one in `MACOSX_BUNDLE_ICON_FILE`, set before `px_make_exe`. |
| Linux | A `.desktop` file and an image in `share/icons/`. px doesn't install them: add `install(FILES ...)` rules. |

The icon of a running window is set by your toolkit, for example with
`QGuiApplication::setWindowIcon`.

### Info.plist on macOS

CMake writes the bundle's `Info.plist`, with the executable's name and the
project's version. Set the identifier yourself, because signing needs it:

```cmake
set_target_properties(${PX_TARGET} PROPERTIES MACOSX_BUNDLE_GUI_IDENTIFIER com.acme.app)
```

For keys CMake doesn't have, such as `NSCameraUsageDescription`, put your own
`Info.plist` in the target's directory. It can use CMake's variables, such as
`${MACOSX_BUNDLE_ICON_FILE}`.

## LTO

Link-time optimization is on in release and profile builds, for every target
except STATIC libraries. `LTO OFF` turns it off for one target, and
`px build --no-lto` for all of them.

You can turn it on for a STATIC library that isn't installed:

```cmake
px_make_lib(mathcore STATIC NO_INSTALL LTO ON)
```

This helps when many small functions are called across files. It also makes every
link slower, because each executable and test optimizes the library again.

- An installed STATIC library can't have it: its archive would only link with the
  same compiler. Configure stops.
- Targets that link it shouldn't be `LTO OFF`. With Clang, their link fails with
  most linkers. Configure warns. The same goes for an `LTO OFF` test with
  `INTERNALS_OF`.
- Don't set `CMAKE_INTERPROCEDURAL_OPTIMIZATION`: px targets ignore it, and
  configure warns.

With Clang and GCC 15 or 16, the build directory keeps what each link optimized, so
the next one only redoes what changed. This doesn't work under a path with spaces.

## Precompiled headers

```cmake
px_make_exe(app PCH pch.hpp <vector>)
```

They are used only with `px build --pch` or `PX_USE_PCH`. By default they are off:
ccache already makes most rebuilds fast, and a build without them shows that each
file includes what it uses. They help in builds from scratch, such as CI.

Users of a library don't get its precompiled headers. `verify_headers` and
clang-tidy never use them.

## Generated headers

Write them to `${PX_GENERATED_DIR}`. Every target includes that directory:

```cmake
configure_file(version.hpp.in "${PX_GENERATED_DIR}/myproj/version.hpp")
```

```cpp
#include "myproj/version.hpp"
```

You can't write into the source tree after `px_post_project()`: CMake stops. If
installed headers include a generated one, install it yourself.

## Code copied into vendor/

Third-party code you copy into `vendor/` is the target `<project>::vendor`. List it
where you use it:

```cmake
px_make_lib(util SHARED PRIVATE_DEPS myproj::vendor)
```

Its headers give no warnings. They aren't installed either, so an installed library
must have it in `PRIVATE_DEPS`. Configure stops otherwise.

## Old include paths

`LEGACY_INCLUDES` helps while you move existing code to px. A library's headers can
then also be included as `"util/<path>"` and `"<path>"`:

```cmake
px_make_lib(util STATIC LEGACY_INCLUDES)              # from its directory
px_make_lib(util STATIC LEGACY_INCLUDES detail geo)   # also from these subdirectories
px_make_lib(util STATIC LEGACY_INCLUDES **)           # from every one with a header
```

Another library's header with the same name can hide one of these, so configure
warns until you remove the keyword. It works only in the build, not for users of
the installed library.

## C++20 modules

Module files (`.cppm .ixx .ccm .cxxm`) in a target's directory are compiled into it.
Implementation units (`module myproj.math;`) go in normal `.cpp` files.

```cpp
// projects/mathm/math.cppm
module;
#include "myproj/mathm/export.hpp"
export module myproj.math;
export import :ops;   // the partition in ops.cppm
export MYPROJ_MATHM_API int add(int a, int b);
```

You need:

- C++20 or later (`PX_CXX_STANDARD`).
- Clang 16+ with `clang-scan-deps`, GCC 14+ or MSVC 19.34+. clang-cl needs a newer
  CMake than 3.28. Apple's Clang doesn't work yet.
- Ninja 1.11+ or Visual Studio 17.4+.

Configure stops and says why if something is missing.

Good to know:

- A HEADER_ONLY library can't have modules.
- Name modules after the target, `<project>.<name>`, so they are unique.
- Modules for tests go in `tests/common/`, not directly in `tests/`.
- clang-tidy skips targets that use modules.
- `import std;` isn't set up.

**Installing** a library that exports modules needs CMake 3.29+, and so does using
it. Its users compile the modules again, so they need the same C++ standard and
`set(CMAKE_CXX_EXTENSIONS OFF)`.

## Qt

Find Qt in `cmake/deps.cmake`, one line per module:

```cmake
px_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)
```

Then call `qt_standard_project_setup()` after `px_post_project()` in the root
`CMakeLists.txt`. It turns on `AUTOMOC` and `AUTOUIC`.

### Q_OBJECT in a library's headers

Put classes with `Q_OBJECT` in a SHARED library. A HEADER_ONLY one doesn't run moc,
so the class has no meta-object, and configure warns. A STATIC one would be copied
into each shared library that links it, and signals and `qobject_cast` fail between
copies.

If a header-only library must stay so for now, one consumer can list its headers:
`target_sources(${PX_TARGET} PRIVATE ...)`. This is safe only while a single
target does it. Configure still warns.

### QML, resources and shaders

px compiles only C and C++. List the other files, or find them with
[`px_glob`](#globbing-other-files), and pass them to Qt's commands after
`px_make_*`:

```cmake
px_make_lib(ui SHARED DEPS Qt6::Quick)
qt_add_qml_module(${PX_TARGET} URI MyProj.Ui QML_FILES Main.qml)
```

- Don't pass `SOURCES`: the target already has its C++ files.
- A library's real name is `<project>_<name>`, so its QML plugin target is
  `<project>_<name>plugin`.
- For Qt Creator and other tools to find your QML modules, give them one root, after
  `qt_standard_project_setup()`:
  `set(QT_QML_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml)`.
- px doesn't install Qt's QML plugin targets. A library the app links doesn't need
  its plugin. For others, use `qt_generate_deploy_qml_app_script()`.

### Shipping Qt

On Windows, the build copies the Qt DLLs you link next to each executable, so you
can remove your own copy step. Plugins and QML modules aren't linked, so they aren't
copied. Qt's `qt_generate_deploy_app_script()` installs all of it.
