# Targets

Each directory under `projects/` is one target. Its `CMakeLists.txt` is one
line, and every source file in the directory tree is compiled: there are no
file lists to keep up to date. A second `CMakeLists.txt` inside a target
directory is an error, unless `EXCLUDE` leaves its directory out. When moving
code from hand-kept source lists, files they left out are compiled now,
unless left out with `EXCLUDE`: see [Migrating a project](migrating.md).

```cmake
px_make_exe(app DEPS myproj::util fmt::fmt)
px_make_lib(util STATIC DEPS glm::glm PRIVATE_DEPS fmt::fmt)
px_make_lib(net SHARED PRIVATE_DEPS asio::asio)
px_make_lib(math HEADER_ONLY DEPS glm::glm)
px_make_lib(encoder MODULE DEPS svt::svt)
px_make_test(test_util DEPS myproj::util)
```

- `DEPS`: what the target uses. On a library, these are the deps its public
  headers use; consumers of the library get them too.
- `PRIVATE_DEPS` (compiled libs only): deps used only in the library's `.cpp`
  files. Consumers don't see them, and a SHARED lib's private deps don't ship
  in its installed package.
- A target sees only what it lists: no dep reaches a target by accident.
- System libraries without a target go in by name. An OS prefix links one
  on that OS only: `PRIVATE_DEPS windows:winmm windows:dxgi macos:"-framework Cocoa"`
  (`windows:`, `linux:`, `macos:`, `unix:` = not Windows). For
  `dlopen`/`dladdr` list `linux:${CMAKE_DL_LIBS}`: glibc before 2.34 needs
  it, and it's empty on macOS and Windows.
- `$<COMPILE_ONLY:fmt::fmt>` (its headers and defines, no linking: a plugin
  using its host's interface, a PCH including a dep) and
  `$<LINK_ONLY:fmt::fmt>` work in `DEPS`/`PRIVATE_DEPS` with an imported
  dep's `INCLUDE_DIR` and `DEFINES` kept. A SHARED lib missing one fails its own link
  (`--no-undefined`, Linux; Windows and macOS do the same by default), not
  the exe's. Rare: a SHARED lib meant to use symbols it doesn't link (an
  `LD_PRELOAD` hook, a callback the app defines) adds
  `target_link_options(${PX_TARGET} PRIVATE LINKER:-z,undefs)` after its
  `px_make_lib`. A plugin is a `MODULE`, which needs none.
- Link your own libraries as `<project>::<name>` (`myproj::util`), never by
  plain name. The same name works for exes and libs anywhere CMake takes a
  target, nested too: a build step's `COMMAND` and `DEPENDS`, generator
  expressions (`$<TARGET_FILE_DIR:myproj::engine>`). `${PX_TARGET}` is the
  real name, in the target's own `CMakeLists.txt`.
- A compiled library exports only what is marked with `<PROJECT>_<NAME>_API`,
  from the generated `<project>/<name>/export.hpp`
  (`MYPROJ_UTIL_API int add(int, int);`). Symbols are
  hidden by default, and an unmarked function of a SHARED lib can't be linked
  by its users: a SHARED lib calling one fails its own link (`undefined
  reference`), not the first program loading it. In a STATIC lib the macro is
  empty, so switching the type needs no code change. `px new <name> --lib`
  writes the include for you. Code without export macros (common in code
  written for Linux only) can make symbols visible again after
  `px_post_project()`: `set(CMAKE_CXX_VISIBILITY_PRESET default)` and
  `set(CMAKE_VISIBILITY_INLINES_HIDDEN OFF)`. Windows DLLs still export only
  what is marked.
- Hidden inline functions change behaviour too, not only the symbol table:
  each SHARED lib calling one gets its own copy of its static locals, so a
  singleton defined in a header (`static T& instance() { static T t; return
  t; }`) is a different object in each lib. Define such a function in one
  lib's `.cpp` and mark it with the export macro (portable, Windows too), or
  turn `CMAKE_VISIBILITY_INLINES_HIDDEN` off for code whose classes already
  carry export macros. With two or more SHARED libs, the configure log says
  which visibility they build with.
- <a id="one-copy-per-shared-lib"></a>A static lib (a dep, which builds
  static by default, or your own STATIC lib) linked into two or more SHARED
  or MODULE libs is copied into each, with its globals hidden there: a
  registry, a singleton or a logger's sinks is a different object in each.
  The end of configure warns, naming the lib and where it is copied, also
  across nested px projects (they share deps). Make it
  SHARED for one copy (a dep: `OPTIONS BUILD_SHARED_LIBS=ON`, whose runtime
  file then installs with your libs and, on Windows, is copied next to the
  exes; your own: `px_make_lib(<name> SHARED)`), or mark it `DUPLICATE_OK`
  on its `px_import_dependency` or `px_make_lib` when it has no state to
  share (fmt).
- A library's headers are included as `<project>/<name>/<path in its
  directory>`: `projects/util/geo/vec.hpp` is `#include "myproj/util/geo/vec.hpp"`,
  and is installed as `include/myproj/util/geo/vec.hpp`. The prefix is unique
  across projects, so two libraries' `types.hpp` never shadow each other. px
  forwards these paths to your files (one-line stubs in the build dir), so the
  directory needs no `myproj/util/` levels, and a target can include only the
  libraries it links. Inside a library, relative includes (`"vec.hpp"`) and
  ones from its own root (`"geo/vec.hpp"`) work too: its directory is on
  its private include path. The [`verify_headers`](#checking-includes)
  target checks both.
- Files px picks up: sources `.cpp .cc .cxx .c`; headers `.hpp .hh .hxx .h`
  and `.inl .ipp .tpp .tcc` (inline and template definitions a header
  includes: forwarded and installed like the others, but `verify_headers`
  doesn't build them on their own).
- On macOS, `.mm` and `.m` files (Objective-C++, Objective-C) are compiled
  too, and px enables those languages when `projects/` or `tests/` holds
  any; other OSes ignore them, so the same tree configures everywhere.
  `EXCLUDE` keeps one out of a target on macOS too.
- On Windows, `.rc` files in an exe's, SHARED or MODULE lib's directory
  (icon, version info) are compiled into it; other OSes ignore them.
- A target's file list is one glob of its directory, checked at each build:
  adding or removing any file there (an editor's swap file too) reruns
  configure, which recompiles nothing.
- C++20 module units (`.cppm .ixx .ccm .cxxm`) are found as the other
  sources are; see [C++20 modules](#c20-modules).
- `EXCLUDE <globs>` leaves files out, headers too: globs relative to the
  target directory (`*_mac.cpp`, `win32/*.cpp`), and a directory leaves out
  its whole tree. For another platform's sources:

  ```cmake
  set(other_os win32)
  if(WIN32)
    set(other_os posix)
  endif()
  px_make_lib(osc STATIC EXCLUDE ip/${other_os})
  ```
- A target's headers are among its sources too, so Qt's AUTOMOC sees them
  and IDEs list them. AUTOMOC never runs on a HEADER_ONLY lib (an
  `INTERFACE` library), so a `Q_OBJECT` class there gets no metaobject
  (configure warns): make the lib SHARED, so the moc output lives in one
  lib. A STATIC one would copy it into every shared lib linking it, and
  signals and `qobject_cast` compare those copies. Listing the headers in
  a consumer's sources (`target_sources(${PX_TARGET} PRIVATE ...)`) makes
  moc run there, with the same hazard: safe only while a single lib or exe
  lists them, and configure still warns.
- `LEGACY_INCLUDES [<subdirs>... | **]` (libs), for existing code with other
  include styles: the lib and the targets linking it can also include its
  headers as `"util/<path>"` and `"<path>"`, also relative to each listed
  subdir, or with `**` to every directory holding one of its headers. Only
  in the build, and still only for targets linking it, but other libs'
  headers of the same name can shadow them: configure warns, naming the
  libs that use it, until their includes are moved to
  `"myproj/util/<path>"`.
- A library's file is `lib<project>_<name>` (`libmyproj_util.so`), unique
  across projects; the configure log lists each lib's file. Code loading it
  by name (plugins) can rename it:
  `set_target_properties(${PX_TARGET} PROPERTIES OUTPUT_NAME util)`.
- `MODULE` (a plugin): a library the app loads at run time (`dlopen`,
  `QPluginLoader`), which nothing links. Its file is `<name>`
  (`libencoder.so`, `encoder.dll`), without the project prefix, since
  loaders look it up by name; two of one name in a tree stop configure. It
  builds next to the exes and installs to `bin/`; built into a subdir of
  the exes' dir (`set_target_properties(${PX_TARGET} PROPERTIES
  LIBRARY_OUTPUT_DIRECTORY ${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/plugins)`), it
  installs to the same subdir of `bin/`. On macOS each `GUI` exe's `.app`
  bundle gets a copy too, in `Contents/PlugIns/` at the same subdir, where
  bundles keep plugins and Qt looks for them: the loader looks in
  `<exe dir>/plugins`, or `<exe dir>/../PlugIns/plugins` from a bundle
  (Qt's plugin path covers both). These copies are px's, for Apple's tools:
  `codesign` and notarization expect plugins there, so if Apple moves that
  place, px moves the copies. px doesn't sign: that stays a step on the
  installed bundle. With a multi-config generator a module's subdir follows
  the config, as the exes do (`bin/Debug/plugins`). Never in the package for
  `find_package`. `DEPS` only (nothing consumes it); its
  `"<project>/<name>/export.hpp"` marks what the loader looks up
  (`extern "C" MYPROJ_ENCODER_API int encoder_init();`). It may use symbols
  of the exe loading it, so it links without `--no-undefined`. `px new
  <name> --module`.
- `GUI` (exes): a desktop app's exe. On Windows no console window opens
  (`main()` stays the entry point; stdout goes nowhere), on macOS it is an
  `.app` bundle (`px run` finds its binary, `px install` puts it in
  `bin/`, the project's `MODULE`s inside it); Linux is unaffected.
- An app's icon, from files in its directory:
  - Windows: a `.rc` file naming the `.ico` (`1 ICON "app.ico"`), compiled
    into any exe;
  - macOS (`GUI`): its `.icns`, copied into the bundle. With several, the
    app's is `<name>.icns` (or the one `MACOSX_BUNDLE_ICON_FILE` names, set
    before `px_make_exe`) and the others go along (document types);
  - Linux: an ELF exe holds no icon. The desktop takes it from a `.desktop`
    file and an image in `share/icons/`, which px doesn't install: add
    `install(FILES ...)` rules for them.

  The icon of a running window is the toolkit's (`QGuiApplication::setWindowIcon`).
- The macOS bundle's `Info.plist` is CMake's, with the exe's name and the
  project's version. Its other values are target properties
  (`set_target_properties(${PX_TARGET} PROPERTIES MACOSX_BUNDLE_GUI_IDENTIFIER
  com.acme.app)`: set that one, signing needs it). An `Info.plist` in the
  target's directory replaces it, for keys CMake's lacks
  (`NSCameraUsageDescription`); `${MACOSX_BUNDLE_ICON_FILE}` and the like
  are filled in there too.
- `LTO ON|OFF` (compiled targets): this target's LTO in Release and
  profile. By default exes and SHARED libs have it, STATIC libs don't: an
  LTO archive holds compiler IR and links only with the same compiler.
  `LTO ON` on a STATIC lib that never leaves the build (`NO_INSTALL`, or a
  project without `px_setup_export`) optimizes its code into each exe; an
  installed one stops configure. It pays off for many tiny functions called
  across files, and slows every link: each exe and test optimizes the lib
  again. Targets linking it can't be `LTO OFF`: Clang fails their link
  (with wild, mold or bfd) and GCC gives them LTO anyway, so configure
  warns; the same for an `LTO OFF` test with `INTERNALS_OF` a lib that has
  LTO. `PX_USE_LTO=OFF` (`px build --no-lto`)
  turns it off everywhere, `LTO ON` included. px sets LTO on each target
  it makes, so targets made by others (Qt's `BIG_RESOURCES` objects, which
  rcc patches after compiling them) never get it: px sets
  `CMAKE_INTERPROCEDURAL_OPTIMIZATION` to `OFF` for them and for deps, and
  configure warns if the project turns it on. A link keeps the code of the
  parts it optimized in `<build>/CMakeFiles/px_lto` (Clang, clang-cl,
  AppleClang, GCC 15 and 16; not under a path with spaces), so the next one
  optimizes only what changed; the binary is the same as without it.
- `PCH <headers>` (compiled targets): headers precompiled for the target's
  sources, relative to its dir or `<system>` (`PCH pch.hpp <vector>`), never
  reaching its consumers. Only with `PX_USE_PCH` (`px build --pch`), off by
  default: a PCH speeds up cold builds (CI), while ccache already covers
  warm ones, and building without it proves each file includes what it
  uses. ccache is told to cache PCH compiles (`sloppiness`, and Clang's
  `-fno-pch-timestamp`); under clang-tidy the PCH is left out, as it can't
  read GCC's. `verify_headers` compiles each header without the PCH even
  with `PX_USE_PCH` on, so a header leaning on it fails there: that's the
  check doing its job.
- `NO_INSTALL` (exes, libs): built, but left out of `px install` and
  `px package` (internal tools, a licence generator). An installed target
  needing it (linking a NO_INSTALL SHARED lib, or one in its interface)
  stops configure. A lib only NO_INSTALL targets link is left out as well
  (the configure log names it); `INSTALL` (libs) keeps it:
  [What is installed](install.md#what-is-installed).
- Generated headers go in `${PX_GENERATED_DIR}` (the source tree is
  read-only after `px_post_project()`), which every target includes:
  `configure_file(version.hpp.in "${PX_GENERATED_DIR}/myproj/version.hpp")`,
  then `#include "myproj/version.hpp"`. Install them yourself if installed
  headers include them.
- Code copied into `vendor/` is the target `<project>::vendor`: a target
  that includes it lists it (`DEPS myproj::vendor`; a lib whose own headers
  don't include it: `PRIVATE_DEPS`). Its dir is a system include, so px's
  warnings skip it. Its headers aren't installed, so an installed lib
  keeps it in `PRIVATE_DEPS` (configure stops otherwise).
- A SHARED lib's unexported code is out of a test's reach: see
  [Testing unexported code](#testing-unexported-code).
- New directories must be added to `projects/CMakeLists.txt`
  (`add_subdirectory(<name>)`); `px new` does it for
  you.
- Tests, as Cargo's `tests/`: each source file directly in `tests/` is a
  test of its own, `test_<stem>` (`geo.cpp` is `test_geo`; a stem starting
  with `test_` stays as it is), all linking the deps `px_make_tests` lists
  once in `tests/CMakeLists.txt`:

  ```cmake
  px_make_tests(DEPS myproj::util myproj::geo)
  ```

  `tests/common/` holds what they share: its sources are compiled once and
  linked by each test, its headers included as `"common/<file>"`. A test in
  a directory of its own gets them with `DEPS myproj::tests_common` (the
  first `px_make_tests`' `common/`, if several directories call it). Each
  test links every lib listed, used or not; a static lib adds only the code a
  test calls, a SHARED one is loaded at its start. A test needing other deps
  or its own files gets a directory, `tests/test_<name>/` with `px_make_test`,
  listed in `tests/CMakeLists.txt` (`add_subdirectory(test_<name>)`).
  `px new <name> --test` writes a one-file test, `tests/test_<name>.cpp`
  (adding `px_make_tests()` to `tests/CMakeLists.txt` when it's missing).
  An `add_test()` in a `projects/` target's dir still reaches ctest, with a
  warning: tests go in `tests/`. Deps' tests never do.

What every target gets without asking:

- the project's C++ standard (23 by default; `set(PX_CXX_STANDARD 20)` before
  `px_post_project()` changes it);
- strict warnings (`-Wall -Wextra -Wconversion ...`, `/W4` on MSVC), errors
  with `--strict` (`PX_WARNINGS_AS_ERRORS`); `--warnings baseline` keeps only
  `-Wall -Wextra -Wpedantic` for code not written for them yet;
- sanitizers with `--asan`, `--tsan`, ... (`PX_ENABLE_*SAN`), see
  [Configuration](configuration.md);
- hardening (stack protector, `_FORTIFY_SOURCE`, STL assertions in Debug,
  ...), off with `--no-hardening` (`PX_ENABLE_HARDENING`);
- hidden symbol visibility, PIC, and LTO in Release and RelWithDebInfo
  (not for STATIC libs: LTO objects in an installed archive only link with
  the same compiler's LTO);
- a SHARED lib keeps the symbols of static deps it links (such as fmt) to
  itself, so they can't clash with a consumer's own copy.

None of this leaks to dependencies (except ccache, the linker, PIC and output dirs)
or to the consumers of your installed libraries (except the C++ standard).

## Checking includes

```sh
px build verify_headers
```

It isn't part of a plain build; the template's CI runs it, and a finding
fails the job. It fails on:

- a lib's public header that doesn't compile on its own;
- in libs, exes and tests, a quoted include with a `..` that leaves its
  target's directory (`"../util/detail.hpp"` in `projects/app/`). It skips
  `DEPS`: nothing is linked, and moving either directory breaks it. List the
  lib and write `"myproj/util/detail.hpp"`: every header of a lib is
  reachable that way. `..` within the target is fine, and so is a commented out include
  (one under `#if 0` counts). Tests share files through
  `tests/common/` (`"common/<file>"`, `DEPS myproj::tests_common`).

## Testing unexported code

Test a lib through its public API (`DEPS`) by default: it's what consumers
use, and such tests survive a refactor. The options below are for code that is
hard to reach that way.

A test can't link what a SHARED lib doesn't mark with its API macro. Put
that code in a STATIC lib of its own, which the SHARED one and the test link:

```cmake
px_make_lib(util_core STATIC)                                  # projects/util_core/
px_make_lib(util SHARED PRIVATE_DEPS myproj::util_core)        # projects/util/
px_make_test(test_util_core DEPS myproj::util_core)            # tests/test_util_core/
```

A test linking both has two copies of the core's statics: test the core
through one or the other.

Where the lib can't be split, `INTERNALS_OF` puts all of its code in the
test, already compiled, in place of the lib:

```cmake
px_make_test(test_util INTERNALS_OF myproj::util)
```

The test includes the lib's headers as usual (`"myproj/util/detail.hpp"`),
calls anything in them, and gets what the lib links. It is for the project's
SHARED libs, and there is one copy of the lib's statics: configure stops if
the test's `DEPS`, or another lib in `INTERNALS_OF`, link the lib too.
The lib's private definitions and include dirs reach the test, so its types
have the same layout there.

Keep it an exception: the test doesn't link the real shared lib, so it passes
even when a public function lacks its API macro. Keep a separate test with the
lib in its `DEPS`, and if you need `INTERNALS_OF` often, split the lib.

## Globbing other files

`px_glob(<var> <patterns>... [EXCLUDE <patterns>...] [DIRS])` lists files px
doesn't pick up itself, for the commands that take them:

```cmake
px_make_exe(app GUI DEPS Qt6::Quick)
px_glob(qml *.qml qml/**/*.qml EXCLUDE qml/drafts)
qt_add_qml_module(${PX_TARGET} URI MyProj.App QML_FILES ${qml})
```

- Patterns are relative to the current directory, and so are the results.
  `*` and `?` stay within one directory; `**` spans them (`qml/**/*.qml`:
  `qml/` and every directory under it).
- `EXCLUDE` takes the same patterns; a directory leaves out its whole tree.
- `DIRS` lists directories instead of files.
- Adding or removing a matching file reconfigures at the next build. A
  pattern matching nothing is warned.

## C++20 modules

Module units (`.cppm .ixx .ccm .cxxm`) in a target's tree are compiled into
it, as its `CXX_MODULES` file set; its plain `.cpp` files can hold module
implementation units (`module myproj.math;`).

```cpp
// projects/mathm/math.cppm
module;
#include "myproj/mathm/export.hpp"
export module myproj.math;
export import :ops;   // the partition in ops.cppm
export MYPROJ_MATHM_API int add(int a, int b);
```

- They need C++20 or later (`PX_CXX_STANDARD`), and a toolchain CMake can
  scan: Clang 16+ with `clang-scan-deps`, GCC 14+ or MSVC 19.34+ (clang-cl with
  newer CMakes, not AppleClang yet), with Ninja 1.11+ or Visual Studio. Configure stops
  when a target holds module units, or links a lib that exports them, and
  the toolchain can't build them, saying why.
- Only those targets are scanned (the log's `C++20 modules ->` line); the
  others build as before. clang-tidy skips them: it can't read module files.
- Libs: STATIC, SHARED or MODULE (whose units stay private), not
  HEADER_ONLY. A SHARED lib's exported names carry its API macro, from
  `export.hpp` included in the global module fragment (`module;` above).
  Name modules after the target (`<project>.<name>`), unique as the header
  paths are.
- One-file tests: module units go in `tests/common/`, the lib each test
  links; at the top of `tests/` they stop configure.
- Installing a lib that exports modules needs CMake 3.29+ (3.28's install
  rules for them can't be imported): with 3.28 building works, the configure
  log warns and installing stops. Consumers need CMake 3.29+ too, and build
  the lib's modules again with their own flags, which must match the lib's
  language options: the same C++ standard, and
  `set(CMAKE_CXX_EXTENSIONS OFF)` as px's own targets.
- `import std;` is not set up.

## Qt

- `px_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)` (one per
  module) goes in `cmake/deps.cmake`, and
  `qt_standard_project_setup()` after `px_post_project()`. px has set the
  output dirs and install RPATH by then, so Qt keeps them (it only adds
  `$ORIGIN` to the RPATH); it turns on `AUTOMOC` and `AUTOUIC`.
- On Windows the Qt DLLs a target links (`Qt6Core.dll`) are copied next to
  each exe and shared lib at build, as for every shared dep: a `POST_BUILD`
  copy of them goes. Plugins and QML modules Qt loads at run time aren't
  linked: `windeployqt` or Qt's deploy script ships them.
- Qt's own commands take the real target, after its `px_make_*`:
  `qt_add_qml_module(${PX_TARGET} URI MyProj.Util QML_FILES Main.qml)`. A
  lib's is `<project>_<name>`, so its QML plugin target is
  `<project>_<name>plugin` and its type info `<project>_<name>.qmltypes`.
- px globs C and C++ files only: QML files, resources
  (`qt_add_resources`) and shaders (`qt6_add_shaders`) are listed, or
  globbed with [`px_glob`](#globbing-other-files). The
  target's C++ sources are already in it: `qt_add_qml_module` needs no
  `SOURCES`, and its type registration reads every `QML_ELEMENT` of the
  target.
- A QML module's `qmldir` goes to the target's build dir
  (`<build>/projects/<name>/`), which matches its URI only while the
  directory has the URI's name. For tooling (`QT_QML_IMPORT_PATH`, Qt
  Creator) set one root, `set(QT_QML_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml)`
  after `qt_standard_project_setup()`. The QML plugin target is Qt's, not
  px's, so px doesn't install it: a lib linked by the app with its `qmldir`
  embedded needs none, otherwise deploy it with
  `qt_generate_deploy_qml_app_script()`.
- Deploying Qt itself: `qt_generate_deploy_app_script()`, see
  [Dependencies](dependencies.md).
