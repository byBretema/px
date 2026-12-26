# Changelog

px follows [semantic versioning](https://semver.org). While in 0.x, a minor
release may break projects (listed under "Breaking"); a px accepts requests
for its own minor and, from 0.10, the one before it.

## 0.13.8

Added:
- Configure and `px add --system` say when an installed package is there for
  other build types only (Conan's, installed for Release and used in Debug),
  which until now was just a missing header or symbol in the build.

Changed:
- `px add --system OpenSSL` with Conan's packages asks for one of `OpenSSL::SSL`
  and `OpenSSL::Crypto`, as with the system's, instead of adding
  `openssl::openssl`, which only Conan has. By name, `OpenSSL::openssl`, it is still added.
- The Conan 2 steps in `docs/dependencies.md` are complete: the `conanfile.txt`,
  one install per build type, the generator (it failed with Visual Studio's
  compiler), and Conan's own presets, which stopped every
  preset from loading once `.build` was deleted.

Fixed:
- `px add` and `px update` missed the releases tagged `<repo>-<version>` when
  the repository's name has a hyphen (yaml-cpp: 0.8.0 instead of 0.9.0).
- `px add --target` didn't know an alias written with variables
  (`${PROJECT_NAME}::${LIB_NAME}`: `CURL::libcurl`), and `--keep` guessed another
  name for it.
- `px add --system` offered Conan's internal targets instead of the library, for
  a package whose library has no `::` and isn't named as the package.

## 0.13.7

Added:
- `px link` finds the option that turns on a dependency's install rules when an
  installed library needs them, by configuring with it, and asks before adding
  it to its `OPTIONS` (without a terminal, adds it and says so).
- `px add` of a library that is fetched but doesn't configure asks whether to
  leave its block in `cmake/deps.cmake` to finish by hand. `--keep` doesn't ask.
- `px build verify_headers` says, without failing, which `DEPS` of a library no
  public header includes (`PRIVATE_DEPS`?), and which `PRIVATE_DEPS` one does;
  with `maybe:` and the reason when it can't be sure.

Changed:
- `px add` and `px link` name the packages a dependency needs that aren't
  installed.

## 0.13.6

Added:
- `OPTIONS` a dependency never reads are warned, with those of its options that
  look like it (`GLM_INSTALL`: did you mean `GLM_BUILD_INSTALL`?).
- `px_find_dependency` and `px add --system` take packages whose target has no
  `::` (`px add --system glfw3`: `glfw`).
- `px link`, `unlink` and `remove` take the part before `::` too, when one
  dependency has it: `px link CURL app`.

Changed:
- Of a header-only dependency whose headers px installs, the directories its own
  install rules don't name stay out (Eigen's `blas/` and `lapack/`).
  `INSTALL_HEADERS <dir>...` chooses them.
- `px add --system` doesn't offer the libraries with nothing in them on this
  system (`OpenSSL::applink` off Windows). By name, they are added.

Fixed:
- One package per component (`CPACK_DEB_COMPONENT_INSTALL`...) made an empty one
  for each component only a dependency names (fmt's `fmt_core`).
- Two dependencies that bring the same target (a fetched zlib and the system's)
  failed with CMake's error alone: `px` says which one is declared, and where.
- `px link` names the right install option for more libraries (glm).

## 0.13.5

Added:
- An installed library can use libraries of a nested px project in its `DEPS`:
  that project's package is bundled, with the libraries needed
  (`docs/subprojects.md`). CMake stopped, "not in any export set".
- Importing a px project's library needs no `INCLUDE_DIR`.
- `px add --system Qt6::GuiPrivate`: a library that is in a component of another
  name, which px finds and writes. `--all` lists all a package defines, not only
  its components.

Changed:
- `px add --system Qt6` lists its components (`Qt6::Widgets`) instead of its
  internal targets, and suggests one for a misspelt name.

Fixed:
- `px add --system Boost::Thread` found `Boost::thread` but left `COMPONENTS` out.
- `px add --system` suggests the right case of a Conan package.

## 0.13.4

Added:
- `px add --system OpenSSL::SSL` declares an installed CMake package (the
  system's, vcpkg's, Conan's) in `cmake/deps.cmake`, filling in `PACKAGE` and
  `COMPONENTS`; several at once, `Qt6::Widgets@6.5` for a minimum version
  (`docs/dependencies.md` "System packages").
- `INSTALL_HEADERS` takes dirs or files: only those of a dependency's headers
  are installed (`INSTALL_HEADERS Eigen unsupported`).

Fixed:
- Two executables of the same name, in dependencies or in one and the project,
  stopped the build ("multiple rules generate"): the dependency's builds in its
  own dir.
- `px install` failed when a dependency installs files its build generates: they
  are made first.
- The man pages of dependencies (curl has 501) aren't installed, nor made for it.
- A dependency whose package has another name, or that puts its library in two
  export sets, needs no `PACKAGE` or `OPTIONS` to be installed (libpng).
- `DEPS ZLIB`, for `ZLIB::ZLIB`, warns at configure and names it; it only failed
  when linking.
- The package of a library using a dependency with a version such as
  `8.11.0-DEV` couldn't be found.
- A dependency's `CPACK_*` cache settings changed the project's package.
- `px add` offered names CMake doesn't take when the library's `project()` has
  spaces, and missed aliases made in a loop.

- Headers a dependency's headers include are installed whatever their extension
  or dir (Eigen 5's `.inc`).
- `px install` failed with dependencies that install their libraries from a
  function of theirs (abseil).
- `INSTALL_HEADERS` on a compiled library warns: the installed package lacks it.
- Two `px_find_dependency` of one package that find different versions stop,
  instead of using the first one's or the second's by turns.
- After a failed `--fresh`, `px build` works again once the mistake is fixed.
- `px add` knows `absl::strings`, whose target is `absl_strings`.

## 0.13.3

Fixed:
- After a first configure that failed, `px build`, `run` and `test` stopped at
  "loading 'build.ninja'" once the mistake was fixed; they configure again.
- A dependency that changes its own sources when configured (zlib up to 1.3.1)
  couldn't change version: px took it for your edits, and warned at each
  configure. Edits of yours still stop it. A checkout fetched by an earlier px
  needs `px clean --deps` once.
- `ctest` and `px test` ran the tests of dependencies that turn testing on
  themselves (zlib, Eigen).
- `px install` left out public headers without an extension (`Eigen/Dense`),
  without a warning. `demos/` is no longer installed.

## 0.13.2

Added:
- `px update` lists the newer releases of the fetched dependencies and moves
  the chosen ones, each kept only if the project still configures;
  `px update fmt`, `px update fmt@11.2.0` without asking
  (`docs/dependencies.md` "px update"). A branch moves to its last commit.

Changed:
- The header of `cmake/deps.lock` names `px update`: one line changes at the
  next configure.
- An `INCLUDE_DIR` the dependency doesn't have stops configure if the library
  has no CMake target, and warns if it has one.
- `px link <dep> <target>` without `--private` moves it from `PRIVATE_DEPS`
  to `DEPS`; it said there was nothing to change.

Fixed:
- After changing a dependency's version, a build dir kept the old version's
  option defaults, so it could configure where a clean one failed (fmt 12
  turned `FMT_INSTALL` off), or the reverse. The same after taking one of its
  `OPTIONS` away. They are dropped now, except the ones you set. A build dir
  configured with an earlier px keeps them once more: `px clean` it before
  changing a version.
- `px install` failed when a dependency installs a library the project doesn't
  use (zlib's static one, beside the shared). Such targets are built now.
- When an installed library can't be exported because of a dependency without
  install rules, `px link` and `px update` say how to fix it.
- `px link` and `px unlink` see dependencies in quotes and files starting with
  a BOM, and `px unlink` says when a target doesn't use the dependency or a
  variable holds it.
- Closing the terminal (Linux, macOS) or killing px during `px add`, `link`, `remove` or
  `update` puts the files back, as Ctrl+C did.
- `px link` blamed the edit when the project was already broken. `px add` takes
  `github.com/org/repo`, names the repo's other libraries, and for a version
  that isn't there suggests those of the same number.
- Docs: deleting a line of `cmake/deps.lock` doesn't move a branch whose
  sources are already in `.deps/`; `px update` does.

## 0.13.1

Added:
- `px link` chooses which targets use a dependency, or one of the project's
  own libraries, and edits their `DEPS`: it asks for both, or takes them,
  `px link fmt app util` (`--private` for `PRIVATE_DEPS`). `px unlink` is its
  opposite (`docs/dependencies.md` "px link and px unlink"). `px add` asks
  for the targets too, on a terminal.
- `px remove <dependency>` removes one from `cmake/deps.cmake` and from the
  targets using it.

Changed:
- `px add`'s list of libraries is chosen with the arrows, not by number.

## 0.13.0

Breaking:
- px 0.13 takes projects written for 0.12 or 0.13
  (`px_pre_project(PX_VERSION ...)`). A 0.11 project keeps fetching its own
  px (its `PX_GIT_TAG`); to move it to 0.13, `px upgrade` and raise its
  `PX_VERSION`.
- SHARED libs carry the project's version: `libx.so.1.4.2`, loaded as
  `libx.so.1` (`libx.so.0.4` while the major is 0), with `libx.so` linking to
  it; on macOS `libx.1.dylib`. They had no soname version, so an incompatible
  release replaced the old one under programs built for it. Scripts that copy
  the `.so` alone need the versioned file too. DLL names don't change, nor
  anything without `project(VERSION)`. `px_make_lib(<name> SHARED VERSION
  <x.y.z>)` gives a lib its own, `VERSION OFF` none (`docs/targets.md`
  "Version of SHARED libraries").
- Installed files are in the components `Runtime` and `Development`, not
  `Unspecified`: `cmake --install --component Runtime`, a DEB or RPM each
  (`docs/install.md` "Runtime and development files"). A plain install and
  `px package` have everything, as before.
- `PRE_LOG_TAG` is now `PX_PRE_LOG_TAG`.

Added:
- `px add <org>/<repo>[@<version>]` declares a dependency in
  `cmake/deps.cmake`: the latest release by default, and a question when the
  repo has several libraries. `gl:`, `bb:` and `cb:` before it for GitLab,
  Bitbucket and Codeberg, or any git URL (`docs/dependencies.md` "px add").
- `px_import_dependency(... CODEBERG <org>/<repo>)`.
- `px run` without a name runs the project's executable when it has only one.

Fixed:
- The include dirs of a dep that joins them with `$<SEMICOLON>` (googletest)
  are read: "declares no include dir" was wrong.
- A deps dir px creates has a `.gitignore` of its own: `.deps/` could be
  committed by a plain CMake parent, whose `.gitignore` doesn't know it.
- The root `compile_commands.json` follows the preset built last also when only
  some targets are built (`px run`, `px test <name>`, `cmake --build --target`):
  clangd kept the previous preset's flags. `px coverage` leaves it alone.

## 0.12.2

Changed:
- Docs rewritten: a shorter README that starts with a walkthrough, and every
  page of `docs/` (`px docs`) reordered from the common case to the rare ones.
  px itself behaves as in 0.12.1.
- `px docs` lists only pages for people using px: "Developing px" is now
  `CONTRIBUTING.md`, in px's repo.

## 0.12.1

Added:
- Configure warns when an `LTO OFF` target links a lib built with LTO (a
  STATIC one with `LTO ON`, a SHARED one through `INTERNALS_OF`): Clang
  fails its link with wild, mold or bfd, and the error names no fix.

Changed:
- LTO links keep the code of the parts they optimized in the build dir
  (`CMakeFiles/px_lto`), and an edit optimizes only what it changed: the
  same binaries, sooner. Clang, clang-cl and AppleClang (ThinLTO's cache),
  GCC 15 and 16 (`-flto-incremental`).
- Configure is faster where px checks the compiler: hardening flags are tried
  together first, and LTO with the C compiler only if it isn't the C++ one's
  toolchain (Release: on every configure).
- `px` starts sooner, some 20 ms per command.

Fixed:
- A dep's global launchers (`RULE_LAUNCH_COMPILE` and the like: assimp sets
  ccache there) no longer reach every target: they ran ccache against
  `PX_COMPILER_CACHE=none`, and twice with `auto`. One that isn't ccache or
  sccache is undone with a warning.
- `BUILD_TESTING` is per dep, as `BUILD_SHARED_LIBS`: one dep's
  `include(CTest)` or `OPTIONS BUILD_TESTING=...` no longer reaches the deps
  after it. One that relied on an earlier dep's `OFF` needs its own `OPTIONS`.
- More cache entries of a dep's CMake are undone, with the warning: unity
  build, linker type and launcher, cppcheck, cpplint, include-what-you-use,
  AUTOMOC/UIC/RCC, rpath and job pools; and `CACHE INTERNAL` ones.

## 0.12.0

Breaking:
- px 0.12 takes projects written for 0.11 or 0.12
  (`px_pre_project(PX_VERSION ...)`). A 0.10 project keeps fetching its own
  px (its `PX_GIT_TAG`); to move it to 0.12, `px upgrade` and raise its
  `PX_VERSION`.
- `verify_headers` also fails on a quoted `../` include that leaves its
  target's directory, in libs, exes and tests: list the lib in `DEPS` and
  include `"<project>/<lib>/<path>"` (`docs/targets.md` "Checking includes").

Added:
- `px_make_test(<name> INTERNALS_OF <project>::<lib>)`: a SHARED lib's
  unexported code in a test, without compiling or listing its sources again
  (`docs/targets.md` "Testing unexported code").
- `<project>::tests_common`: `tests/common/` for the `DEPS` of tests in
  their own directory, not only `px_make_tests`' ones.
- The template's CI runs `verify_headers`. Existing projects: copy the
  `Headers` step from the template's `ci.yml`.
- `px build --clang`, `--gcc`, `--msvc` (`config`, `run`, `test`, `install`
  and `package` too): the build with that compiler, in its own build dir,
  through a `<preset>-<compiler>` preset written to `CMakeUserPresets.json`
  (`docs/configuration.md` "Choosing the compiler").
- `px build --deps-warnings`: `PX_DEPS_WARNINGS`, as a flag.
- `px_glob(<var> <patterns>... [EXCLUDE ...] [DIRS])`: files px doesn't
  glob itself (QML, shaders), `**` for any depth.
- `INCLUDE_DIR` of `px_import_dependency` is optional: by default the one
  include dir the dep's target declares, shown in the configure log.
- macOS: a `GUI` exe's bundle takes its icon from the `.icns` in the
  target's directory, its `Info.plist` from there too (else CMake's, now
  with the project's version).

Fixed:
- The warning for an import that matches no target of the dep lists its
  `IMPORTED GLOBAL` ones too (function2's, as a subproject), not "none".
- Deps with NASM sources (SVT-AV1) failed to build with
  "more than one input file specified": the `-w` that hides deps' warnings
  reached NASM. It is for C and C++ (and assembly built by the C compiler).
- `verify_headers` leaves out the libs of px projects fetched as deps.
- The `LEGACY_INCLUDES` warning says where a header-only lib is declared
  (was `site-NOTFOUND`).
- Windows: `clang-cl` chosen from a plain terminal is found in Visual Studio.
- Windows: projects under a path with accents build: no compiler cache there by
  default (ccache crashed), `cl` without `/utf-8` (`verify_headers`, plain
  CMake targets) finds libs' headers, `px` finds the build dir and exes, and it
  doesn't rebuild everything each time (`docs/configuration.md` "Accents in
  paths"). Plain `cmake` with `cl` needs `chcp 65001` for that: configure warns.

## 0.11.0

Breaking:
- px 0.11 takes projects written for 0.10 or 0.11
  (`px_pre_project(PX_VERSION ...)`). A 0.9 project keeps fetching its own
  px (its `PX_GIT_TAG`); to move it to 0.11, `px upgrade` and raise its
  `PX_VERSION`.
- px no longer sets ccache's `base_dir` or `-fdebug-prefix-map`: they made
  diagnostics, `__FILE__` and debug info relative to the build dir for
  everyone. Diagnostics and `__FILE__` name absolute paths again, and
  worktrees miss each other's objects unless set up as
  `docs/configuration.md` "Sharing the cache across worktrees" says
  (ccache's own `base_dir`, a prefix map in a personal preset).
- An installed px is used only for the project's own minor:
  `find_package(px <version>...<next minor>)`, so `PX_GIT_TAG` pins it and
  CI and every machine run the same px (a newer one installed is skipped,
  the tagged one fetched). From the template's `cmake/px/` (`px upgrade`).
- The installed package accepts `find_package(<project> <version>)` of the
  same major only (`SameMajorVersion`; was any newer):
  `px_setup_export(COMPATIBILITY <mode>)` picks another.
- A nested px project's option defaults (its `set()` before
  `px_post_project()`) no longer reach the shared cache: the tree's options
  are the parent px project's, and a differing default is logged
  (`Options ->`), not fought over every configure with a warning.
- A dep's git submodules are fetched with it, recursively and shallow, as
  FetchContent does (they weren't: such deps failed in their own CMake).
  A dep with large submodules it doesn't build from takes longer to fetch:
  list the ones it needs.
  `SUBMODULES OFF` or `SUBMODULES <paths>` skips them or picks some; a
  checkout from an earlier px gets them on its next configure.

Added:
- Windows: Ninja with `cl` or `clang-cl` works from any terminal. Without
  VS's compiler environment, configure takes it from `vcvarsall.bat`
  (vswhere) and bakes it into the build dir (`docs/configuration.md`
  "Visual Studio's compiler environment"; `PX_MSVC_ENV=OFF` to opt out).
- A nested px project installs its runtime (SHARED and MODULE libs, and the
  SHARED deps they link) for the parent's install: no headers or package.
- `px build <lib>` and `px test <name>` take the names `px list` shows (`util`
  for `myproj_util`, `geo` for `test_geo`).
- `px docs start`: the README's quick start.
- `px user` writes a build and a test preset with the configure one, so plain
  `cmake --build --preset <name>` and `ctest --preset <name>` work.
- `px init --force` in an existing project adds px's lines to its
  `.gitignore` and px's presets to its `CMakePresets.json`, and with a
  CMakeLists.txt of its own points to `px docs migrating` instead of `px run`.
- With MSVC or clang-cl and a compiler cache, debug info goes in the objects
  (`/Z7`, unless `CMAKE_MSVC_DEBUG_INFORMATION_FORMAT` is set): `/Zi`'s
  shared PDB made every compile uncacheable.

Fixed:
- clang-cl with ccache under Ninja: a header edit rebuilt nothing after a
  cache hit (newer CMake's gcc-style depfile, which ccache doesn't replay
  for clang-cl); px asks for `/showIncludes`, as for cl.
- Editing a dep's PATCH file or `cmake/deps.lock` reconfigures, so a pull
  that changes them builds the new dep sources.
- `_FORTIFY_SOURCE=3` only where the toolchain takes it without a warning,
  else 2: GCC before 12 with glibc 2.34+ (Ubuntu 22.04) warned per file,
  fatal with `--strict`.
- `px init` makes the repo on `main`, the branch the template's CI runs on,
  whatever git's default.
- The template's `.gitignore` ignores `build/`, `env/`, `venv/` and
  `compile_commands.json` at the root only, not a `projects/env/`. Its
  `.clang-tidy` header filter leaves out `.build/` and `.deps/` of a
  checkout under a dir named `projects/`. Existing projects: copy both from
  the template.
- CPack settings a project sets (`CPACK_SOURCE_GENERATOR`,
  `CPACK_PACKAGE_DIRECTORY`, `CPACK_SOURCE_IGNORE_FILES`) are kept; the
  source package leaves out `build/` at the root only.
- `px clean --deps` removes git's read-only files (Windows).
- `px test -j <n>` reaches ctest; `px run app --foo` says the program's args
  go after `--`.
- `add_test()` under `projects/` reaches ctest: testing is on from the end of
  `px_post_project()` (top-level project; deps' tests stay out), so a
  `px_add_legacy` dir keeps its tests. In a `px_make_*` dir it is warned:
  tests go in `tests/`.
- The linker px picks links under a path with a space (wild's `-B` dir in
  the build dir, Clang's `--ld-path=`): the flag is quoted.
- The template's CI caches ccache's cache again (`CCACHE_DIR` in the
  workspace): since ccache keeps its own dir, every run was a cold build.
  Existing projects: add `CCACHE_DIR: ${{ github.workspace }}/.cache/ccache`
  to the build job's `env`.

## 0.10.0

Breaking:
- `px` no longer reads a `.env` file: plain `cmake --preset` never did, so
  the two could load different px dirs or compilers. Put those settings in
  personal presets (below), or in the environment.
- Compiled deps build with the project's build type (Debug deps in a Debug
  build), as with multi-config generators: no `NDEBUG` mismatch, and the
  debugger steps into them. `-D PX_DEPS_BUILD_TYPE=Release` keeps them
  Release; an existing build dir still on the old default follows it, with
  a warning.
- `vendor/` is no longer on every target's include path: it is the target
  `<project>::vendor`, listed by the targets that include it (`DEPS`, or
  `PRIVATE_DEPS` for a lib whose headers don't), as a system include. An
  installed lib with it in `DEPS` stops configure.
- A build with no `CMAKE_BUILD_TYPE` (plain `cmake -B build`) is
  RelWithDebInfo, as the `profile` preset, not Release; as a subproject px
  leaves the parent's build type alone, even an empty one. MSVC and
  clang-cl keep CMake's own Debug there.
- `.mm` and `.m` files in a target's tree are compiled on macOS
  (Objective-C++/C, enabled when present); a macOS-only one that was left
  out before needs `EXCLUDE`. Other OSes still ignore them.
- A target's files are one glob of its directory (it was one per
  extension): adding or removing any file there, an editor's swap file
  too, reruns configure at the next build (nothing recompiles). At 10,000
  files a no-op build checks the tree in about 0.2 s instead of 0.5 s.
  Module units (`.cppm .ixx .ccm .cxxm`) are now picked up: one left out
  before needs `EXCLUDE`.
- `PX_USE_CCACHE` is gone: `PX_COMPILER_CACHE` (below) picks the cache,
  `none` for none; a `PX_USE_CCACHE=OFF` still set means `none`, with a
  warning.
- `PX_USE_MOLD` is gone: `PX_LINKER` (below) picks the linker, `default`
  for the compiler's own.
- ccache's cache is ccache's own (`CCACHE_DIR`, `ccache.conf`), not
  `<project>/.cache/ccache`, and a project's worktrees and clones share it
  (ccache 4.8+): paths under the root are hashed relative to it
  (`base_dir`), and debug info and `__FILE__` name files relative to it
  (`-fdebug-prefix-map`), so debuggers find sources from the worktree
  root. Not with coverage.
- Warnings px raises at the end of configure (`LEGACY_INCLUDES`, options
  set after `px_post_project()`) print as one `px warning:` line, without a
  call stack that only named px's own files. The `LEGACY_INCLUDES` and
  header-only `Q_OBJECT` warnings print in full on a build dir's first
  configure and when their text changes, then as one line.
- A dep's configure prints only its errors; `PX_DEPS_WARNINGS` shows its
  messages and warnings too.
- `px_pre_project()` and `px_post_project()` leave only px's own state in
  the project's scope, named `__px_*`: their temporaries (`__checks`,
  `__kind`, `__dir`, `__build_type`, ...) are gone, and the state later px
  calls read is renamed (`__multi_config` is `__px_multi_config`). Variables
  the project's `cmake/deps.cmake` sets stay. A project that read px's
  internals breaks. ccache and clang-tidy are no longer found into cache
  entries (`__ccache_found`, `__clang_tidy_found`).
- An option whose default changed (a px upgrade, or the project's `set()`
  before `px_post_project()`) is listed in one warning for the build dir,
  naming the px versions when px changed: values still on the old default
  follow the new one, values set by `-D` or a px flag stay. It was a log
  line per followed option and a warning per kept one.

New:
- C++20 modules: module units in a target's tree go in its `CXX_MODULES`
  file set; only targets with modules, or linking a lib that exports them,
  are scanned. An unsupported toolchain, HEADER_ONLY lib, standard below 20
  or module unit at the top of `tests/` stops configure. Installing them
  needs CMake 3.29+ (3.28: a configure warning, and install stops).
- `px_add_legacy(<dir> [INSTALL] [WRITES_SOURCES])`: a dir of plain CMake
  added as it is, to move a project to px a target at a time. Its targets
  get px's toolchain and deps (and `<project>::<name>` aliases), none of its
  warnings, checks or layout; every configure counts them (`Legacy ->`), and
  `px list` and `px migrate-check` give the order to convert them in.
  `INSTALL` puts them in the package (configure stops if an interface
  points into the tree); `WRITES_SOURCES` lets that dir's configure write
  into its sources, warned. Top-level projects only.
- Personal presets: `px user <name>` writes `cmake/presets/users/<name>.json`
  (committed, so your settings follow you to every clone; its presets inherit
  px's) and this machine's `CMakeUserPresets.json` (ignored by git) that
  includes it. The template has the `cmake/presets/users/` dir.
- `px` reads `PX_DIR` and `PX_DEPS_DIR` as the chosen preset's configure sees
  them (its `cacheVariables`, else its `environment`, else the environment),
  so a px checkout set in a preset is the one `px` uses too, without
  delegating to another release.
- `PX_DEPS_MIRROR` (or `$PX_DEPS_MIRROR`): fetch deps from mirrors by URL
  prefix (`https://github.com/=https://git.corp/github/`); the deps dir,
  stamps and `deps.lock` keep the original URLs.
- `px_find_dependency(<package target> [VERSION] [COMPONENTS] ...)` for
  system, vcpkg and Conan packages: linked by its target's name, found in
  the project's scope, compiler floors, and installed libs that link one
  get its `find_dependency()` in their package config (no
  `px_setup_export(PACKAGES)` needed). docs/dependencies.md "System
  packages" also shows the vcpkg and Conan user presets.
- docs/dependencies.md "Deps build as your project": what Release deps
  cost under a Debug build (headers that change with `NDEBUG`, stepping
  into a dep), and what sanitizers miss in deps (TSan and MSan reports).
- ASan on MSVC keeps the STL's container annotations (container overflows
  in own code are reported): deps, and whatever links a lib, build with
  them too, instead of annotations being off for everything.
- Installing or packaging a build with a sanitizer on warns: its libs bring
  the sanitizer runtime and flags to whatever links them.
- `px upgrade` keeps the replaced `cmake/px/` in `cmake/px_<old>.bak/`.
- Errors and warnings px raises at the end of configure, past the project's
  call stack, name the call they are about as `<CMakeLists.txt>:<line>`: a
  `px_runtime_files(GENERATED)` file nothing writes, two MODULE libs
  building one file, a NO_INSTALL lib installed targets need, an installed
  STATIC lib with `LTO ON`, `LEGACY_INCLUDES`.
- A SHARED or MODULE lib hides its static deps' symbols when made, not at
  the end of configure (ELF); only macOS, which needs each archive, waits
  for the links added after `px_make_lib`. `px_runtime_files` after the
  dir's `px_make_*` is attached to its target right away.
- `.inl`, `.ipp`, `.tpp` and `.tcc` files are a lib's headers: forwarded,
  installed and listed in IDEs (a public header including one used to work
  in the build tree only), not built on their own by `verify_headers`.
- The end of configure warns when a static lib (a dep, or an own STATIC
  lib) is copied into two or more SHARED or MODULE libs, each then with its
  own copy of its globals (registries, singletons), naming the lib and where
  it is copied, nested px projects' libs included. `DUPLICATE_OK` on its `px_import_dependency` or
  `px_make_lib` silences it for libs without state to share (fmt). Existing
  projects may see it; it is a configure message, which
  `PX_WARNINGS_AS_ERRORS` (compiler warnings) never fails on.
- px accepts projects written for the minor before its own (0.9 here), as
  `find_package(px)` requests and as `px_pre_project(PX_VERSION)`: a 0.10
  parent loads a nested px project written for 0.9. One written for an
  older px is logged as `Compat ->`.
- One-file tests, as Cargo's `tests/`: `px_make_tests(DEPS ...)` in
  `tests/CMakeLists.txt` makes each source file there a test of its own
  (`test_<stem>`), all linking those deps; `tests/common/` is compiled once
  and linked by each. New projects' `tests/CMakeLists.txt` calls it, and
  `px new <name> --test` writes `tests/test_<name>.cpp` (adding the call
  when missing) instead of a directory; test directories (`px_make_test`)
  still work.
- `px_runtime_files(... DESTINATION <subdir>)`: files and dirs go under
  `bin/<subdir>/`, built and installed, instead of `bin/` itself.
- An OS prefix in `DEPS`/`PRIVATE_DEPS` (`windows:winmm`, `linux:`,
  `macos:`, `unix:`) links a dep on that OS only.
- `.rc` files are globbed into exes, SHARED and MODULE libs on Windows.
- `$<COMPILE_ONLY:ns::t>` and `$<LINK_ONLY:ns::t>` in `DEPS` keep px's
  wrapper of an imported dep (its `INCLUDE_DIR`, `DEFINES`).
- `PX_COMPILER_CACHE` (`auto`, `ccache`, `sccache`, `none`): `auto` takes
  sccache when its remote storage is set in the environment (CI, a team
  cache), else the first of ccache and sccache found.
- `PX_LINKER` (`auto`, `default`, `wild`, `mold`, `lld`): `auto` takes the
  first of wild, mold and lld that links here, LTO objects included when
  the build uses LTO, else the compiler's own.

Changed:
- `px` with no command prints its help (it was an argparse error).
- `px list` reads what the last configure made (`<build>/px_targets.txt`:
  lib kinds, no target a `return()` skipped); before one, the
  CMakeLists.txt text, and says so.

Fixed:
- clang-tidy and clang-format are found by versioned names too
  (`clang-tidy-18`, as Debian and Ubuntu install them, often without the
  plain one): the compiler's major (Clang) or the pinned one first.
- `px` in a project on another px release runs that release's `px` from
  the checkout its first configure fetched into `.deps/px-v<version>`, so it
  works offline; `uvx`, which needs the network for a git tag, only without
  one.
- `px migrate-check`: a source at the same path in both builds (a project
  moved in place) pairs with itself; it was listed as only in the new build.
- A dep's target is only taken from the dep itself: another dep's or the
  project's target of a candidate name (`core` for `box2d::core`) is
  skipped. The import's log line names the target linked, or says
  `(headers only)`, and a dep with CMake but no matching target warns,
  listing its library targets (it used to link nothing, silently).
- A second `px_import_dependency` of an already configured repo (another of
  its targets) warns when its `OPTIONS` or `BUILD_TYPE` differ from the
  first import's, which alone apply; its `OPTIONS` no longer reach the
  cache, where later deps would see them.
- A `.cmake` `PATCH` runs in a scope of its own: a variable it sets (`tmp`)
  can't break the fetch or reach the next script.
- A deps.lock commit on a git server that won't send commits by SHA is
  fetched through its `TAG` (the tag itself, or its history), not refused;
  a tag moved away from it stops configure, naming the stale line.
- macOS: configure failed for a project with a MODULE and a GUI exe ("TARGET
  was not created in this directory"): the copy into the bundle's
  `Contents/PlugIns` is now a build step of its own, built with `all`.
- A dep fetched from a local path with a drive letter (`D:/repo`) or an
  scp-style URL (`git@host:org/repo`) failed on Windows: its sources dir
  name kept the `:`. Such deps fetch again once, into the new name.
- `-D PX_DEPS_DIR=<path>` given without a type no longer counts as the
  project's default for it, which made a nested px project (or the next
  configure) warn that the default had changed.
- `px_post_project()` restores `CMAKE_MESSAGE_LOG_LEVEL` as it was before
  `px_pre_project()`, unset included; it was left at `STATUS`.
- ccache and px's linker no longer override a project's choice: a compiler
  launcher set by the project, the toolchain, `-D` or the environment
  (`CMAKE_<LANG>_COMPILER_LAUNCHER`: sccache, distcc) is kept, per
  language, and so is a linker (`CMAKE_LINKER_TYPE`, `-fuse-ld=` or
  `--ld-path=` in the flags, `LDFLAGS`).
- A project's first configure no longer fetches px from its git repo when
  the installed `px` is that release: `px init` and the first `px` command
  that configures copy the `framework/` the command ships into
  `.deps/px-v<version>`, where plain `cmake --preset` finds it too.

## 0.9.1

From the 0.9.0 field report of the same Qt application.

New:
- `px_setup_export(NO_PACKAGE)`: an app's install, what runs only: no
  headers, no `find_package` package, no STATIC or HEADER_ONLY libs, and of
  the deps only the SHARED ones.
- Exes get the `<project>::<name>` alias libs have: one name for a build
  step's `COMMAND`/`DEPENDS` and generator expressions, nested too.
- `px docs [<topic>]`: the docs ship with px, so they match the installed
  release and read offline (`px docs migrating`).
- A changed default of a `PX_*` option (the project's `set()` before
  `px_post_project()`, or a new px's) reaches a build dir still holding the
  old one, logged; a value set by `-D` or a flag stays, warned once. It no
  longer takes `--fresh`.
- `px migrate-check` leaves out the sources the old build generated (Qt's
  `qrc_*.cpp`, `.rcc/`), and lists files of a common name that match only
  by name (`main.cpp`) apart, instead of pairing them at random. A
  directory whose sources are all on one side is one line
  (`tests/ (13 sources)`).
- Plain `px_runtime_files` are built with their directory's target, as
  `GENERATED` ones (`px build --target app` has them).
- Docs: plain system libs in `DEPS` (`${CMAKE_DL_LIBS}`; the rare `-z,undefs`
  opt-out of `--no-undefined`), an SDK's include root, Qt
  (`qt_add_qml_module` without `SOURCES`, `QT_QML_OUTPUT_DIRECTORY`),
  installed binaries differ from built ones (RPATH), `px_log_*`
  signatures, `verify_headers` ignores the PCH, and in the migration guide:
  a list of the usual code changes, PCH, pinning the old recipe's commit,
  `px crash` for a silent abort.

Fixed:
- A second plain `px_runtime_files()` call stopped configure
  (`__px_runtime_files_0` already exists).

## 0.9.0

From the 0.8.0 field report of the same Qt application.

Breaking:
- `BUILD_SHARED_LIBS` is each dep's own: one dep's `OPTIONS` value, or the
  `ON` its `option()` declares (assimp, SVT-AV1), no longer reaches the
  deps imported after it. A dep that got it from an earlier one now builds
  as its own default: give it `OPTIONS BUILD_SHARED_LIBS=...`.
- A lib that only `NO_INSTALL` targets link (an internal tool's helpers) is
  no longer installed, nor the libs only it links; the configure log lists
  them. `INSTALL` on `px_make_lib` keeps one (a product lib whose only user
  here is a NO_INSTALL benchmark).

New:
- `px_make_lib(<name> MODULE)` (`px new <name> --module`): a plugin loaded at
  run time, which nothing links. Named `<name>`, built next to the exes (or
  in a subdir of their dir) and installed to the same place under `bin/`,
  never exported; its `export.hpp` marks what the loader looks up. On
  macOS, also copied into each `GUI` exe's bundle, `Contents/PlugIns/`.
- `px init --name <name>`: the project's name, in place of its dir's.
- `px new <name> --test`: a test in `tests/test_<name>/`, listed in
  `tests/CMakeLists.txt`.
- `px migrate-check <old compile_commands.json>`: the sources the px build
  compiles against an old build's, paired across moved directories; lists
  stale copies and sources gone.
- `PCH <headers>` on `px_make_*`: precompiled headers, used only with
  `PX_USE_PCH` (`px build --pch`, off by default), with the ccache settings
  that let their compiles hit the cache, and left out under clang-tidy.
- `px_runtime_files` takes directories, copied and installed as a whole.
- `px_runtime_files(GENERATED <path> OUTPUT_VARIABLE <var>)`: a file a build
  step writes, next to the exes, built with its directory's target and
  installed with them; configure stops if no step writes it.
- A plain `set(BUILD_SHARED_LIBS ...)`, which reaches every dep after it and
  hides their `OPTIONS`, is warned.
- `px_make_*` set `PX_TARGET` to the real target name, for `target_*` and
  Qt's commands: an exe's name is prefixed once the project is nested, so a
  plain name broke as a subproject.
- The template's `.gitignore` no longer ignores `*.so`, `*.dll`, `*.exe`,
  ...: px builds only into `.build/`, and the globs hid committed binary
  SDKs. Existing projects: drop those lines from their own.
- An empty cache entry a dep creates (assimp's `CMAKE_DEBUG_POSTFIX ""`) is
  removed without a warning.
- Docs: Qt (`qt_standard_project_setup()`, QML modules on px targets),
  `cmake/deps.cmake`'s scope, tests of a lib's unexported code, what is
  installed (`docs/install.md`), and in the migration guide: install,
  `px migrate-check`, the warnings that stay until the code is fixed.

Fixed:
- macOS `GUI` exes installed as bundles find px's shared libs: their RPATH
  starts from `Contents/MacOS/`.
- Multi-config generators (Ninja Multi-Config, Visual Studio, Xcode): runtime
  files, and a module built in a subdir of the exes' dir, land next to the
  exes in `bin/<config>/`, not in `bin/`.

## 0.8.0

From the 0.7.0 field report of the same Qt application.

Breaking:
- `NO_LTO` is now `LTO OFF`. `LTO ON` gives a STATIC lib LTO (off by
  default); an installed one stops configure, since its archive would link
  only with the same compiler.

New:
- A shared `px_import_prebuilt` library's DLL is copied next to each exe and
  shared lib linking it on Windows (any SHARED imported target with a DLL
  location: `$<TARGET_RUNTIME_DLLS>`), and `px install` installs its runtime
  file, `.so` version symlinks included.
- `px_runtime_files(<files>...)`: files loaded at run time (Qt's OpenSSL,
  plugins, data) copied next to the exes at build and installed with them.
- `LEGACY_INCLUDES **`: every directory holding one of the lib's headers.
- `px build` / `px test` with a configure preset that has no build or test
  preset of its name (a `CMakeUserPresets.json` entry per Qt or compiler)
  use its build dir.
- The configure log shows the output dirs, and whether px set them.
- Docs: [Migrating a project](docs/migrating.md).
- Deps compile without warnings (`-w`, `/w`), so the build log shows only
  the project's; `PX_DEPS_WARNINGS=ON` shows them.

Fixed:
- A project's plain `set()` of a `PX_*` option before `px_post_project()`
  (`set(PX_WARNINGS baseline)`) is its default: it no longer hides `-D` and
  `px build`'s flags (`--warnings strict`), which went silently unused.
  One set after `px_post_project()`, too late, is warned.
- Deps no longer pick their own LTO: px sets `CMAKE_INTERPROCEDURAL_OPTIMIZATION`
  `OFF` for them (and for targets other code makes in your dirs), so a dep
  turning LTO on only when it's undefined (SVT-AV1) doesn't, and STATIC deps
  aren't LTO archives. Own targets still set it per target.
- A `CMakeLists.txt` under an `EXCLUDE`d directory of a target no longer
  stops configure as a nested target.

## 0.7.0

From the follow-up field report of the same Qt application.

Breaking:
- LTO is set on or off on each target `px_make_*` makes, no longer through
  the `CMAKE_INTERPROCEDURAL_OPTIMIZATION_*` directory variables: targets
  made by others (Qt's `BIG_RESOURCES` objects, which LTO broke even with
  `NO_LTO` on the exe) get none, and setting those variables after
  `px_post_project()` no longer turns LTO off (configure warns): use
  `PX_USE_LTO` / `px build --no-lto`, or `NO_LTO`.
- `px init --force` (or answering yes) in a dir that isn't empty keeps the
  dir's own files where the template has one of the same name, and lists
  them, instead of replacing them (a project's `.gitignore`). `cmake/px/`
  is px's: replaced, unless it's from a newer px.

New:
- `NO_INSTALL` on `px_make_exe`/`px_make_lib`: built, but out of
  `px install` / `px package` (internal tools). An installed target needing
  one stops configure.
- `px build -k` (`--keep-going`, Ninja and Makefiles; also on `run`,
  `test`, `install`, `package`); args after `--` go to the build tool for
  `px build` (other generators' keep-going flag), to ctest for `px test`
  (`--output-junit`).
- `PX_DEP_SOURCE_DIR` in `.cmake` `PATCH` scripts: the dep's checkout,
  whatever its fetch name.
- The configure log lists each lib's file (`myproj::util ->
  libmyproj_util.so`), says which visibility shared libs build with (with
  two or more: a static local of a hidden inline function is one per lib),
  and warns once for all `LEGACY_INCLUDES` libs instead of once each.
- A header-only lib with `Q_OBJECT`/`Q_GADGET`/`Q_NAMESPACE` headers warns:
  AUTOMOC never runs on it.
- A generator expression in a dep's `OPTIONS` warns: its CMake gets it
  unevaluated, wrong in an `if()`.

Fixed:
- The root `compile_commands.json` no longer lists deps' sources (clangd
  indexed them all), a dep that is itself a px project included.
- `px_import_dependency` names the argument it misses.
- A SHARED or STATIC lib without headers no longer fails configure.

## 0.6.0

From a field report of migrating a large Qt application to px.

Breaking:
- On Linux, a SHARED lib calling a symbol nothing it links exports (hidden
  in another lib, a missing `DEPS` entry) now fails its own link, naming
  the symbol, instead of the first program loading it (`--no-undefined`,
  not with sanitizers or coverage: their runtimes come with the exe).
  macOS and Windows already failed there. Code without export macros:
  `set(CMAKE_CXX_VISIBILITY_PRESET default)` after `px_post_project()`.
- A dep's CMake can't change the project's targets any more: cache entries
  it changes are restored after it (libwebm's `CACHE FORCE` of
  `CMAKE_CXX_FLAGS` gave every target `-std=c++11`), new `CMAKE_*` ones own
  targets would read (`CMAKE_CXX_STANDARD`, `CMAKE_DEBUG_POSTFIX`, ...)
  removed, with a warning naming the dep. Its own targets build without
  them too.
- `px init` makes a `-` in the dir's name a `_` in the project's
  (`poet-using-px`: `project(poet_using_px)`, targets `poet_using_px_*`).

New:
- `EXCLUDE <globs>` on `px_make_*`: files left out of the target (another
  platform's sources, code kept but not built); a dir leaves out its tree.
- `px_import_prebuilt(<ns>::<name> DIR <dir> [LIB <file>] [DLL <file>]
  [OPTIONAL] ...)`: a target for a binary-only library. Not installed, and
  its DLL isn't copied next to exes yet.
- `LEGACY_INCLUDES [<subdirs>]` on `px_make_lib`, for code being migrated:
  its headers also as `"<lib>/<path>"` and `"<path>"`, still only for
  targets linking it; configure warns until it's dropped.
- `PATCH` takes several files, applied in order (a diff, then a script).
- `px_dep_source_dir(<ns>::<target> <var>)`: a dep's checkout, for its
  internal headers, without knowing px's naming of `.deps/`.
- `GUI` on `px_make_exe`: a Windows GUI-subsystem exe keeping `main()`,
  a macOS `.app` bundle (`px run` and `px install` handle it).
- `NO_LTO` on `px_make_*`, and `px build --no-lto` (`PX_USE_LTO`).
- `PX_GENERATED_DIR`: where generated headers go; every own target
  includes it.
- `PX_WARNINGS` (`px build --warnings baseline|strict`): `baseline` keeps
  only `-Wall -Wextra -Wpedantic` (`/W4`), for code being brought up to
  px's set.

Fixed:
- A lib's headers are among its sources, as an exe's already were: Qt's
  AUTOMOC sees them, IDEs list them.
- A header-only dep linking nothing, used by an installed lib's headers,
  no longer fails generate when its own install rules are off ("not in
  any export set"): px installs its headers itself, as with
  `INSTALL_HEADERS`, and carries its compile requirements.
- `px_setup_export()` in a project of exes only (an app) makes install
  rules (`px install`, `px package`) but no `find_package` package.
- Output dirs: a project setting only `CMAKE_RUNTIME_OUTPUT_DIRECTORY` got
  no library and archive dirs from px; each is now set unless set already.

## 0.5.2

- `px self update` installs the latest GitHub Release, which CI publishes
  only once every job passed, instead of the highest tag (pushed before
  CI runs). A repo outside GitHub still gets its highest tag; a version
  given by name installs that tag.

## 0.5.1

- **New** `px set-remote <url>`: sets the project repo's `origin` (added, or
  its URL replaced); refused when the project is inside another repo.
- An unknown command names the closest one (`px initi`: did you mean
  `px init`?) instead of listing them all.

## 0.5.0

`px`, a command installed once (`install.sh` / `install.ps1`, through uv),
replaces the template's `justfile`: the same commands on every platform,
with flags (`px build --release --asan`). px's parts of the template move
to `cmake/px/`, which `px upgrade` replaces with the installed px's, so px
upgrades bring their presets and loader fixes along. To move a 0.4 project (one
time; later, `px upgrade` does it):
1. install `px` (README);
2. copy the 0.5.0 template's `cmake/px/` into `cmake/`, and delete
   `cmake/px.cmake`;
3. in `CMakeLists.txt`, `include(cmake/px.cmake)` becomes
   `include(cmake/px/px.cmake)`;
4. replace `CMakePresets.json` with the template's, then add back presets of
   your own below its `include`;
5. delete `justfile` (or keep recipes of your own in it).

- **New** `px`: `init [<name>]` (was `new.sh` / `new.ps1`), `new <name>
  [--lib|--static|--header]` (was `add_exe` / `add_lib`), `list`, `config`,
  `build`, `run <name> [-- <args>]`, `test`, `coverage`, `install`,
  `package`, `clean [--deps|--all]`, `format [--check]`, `crash <name>
  [--debug|--dumps on|off]`, `upgrade`, `self update`. Checks are flags (`--asan`,
  `--no-asan`; was `asan=true`), presets too (`--release`, `--profile`,
  `--preset <name>`; was `preset=`), and `-j` takes a count or a percent
  (was `cores_percent`). `px -h` and `px <command> -h` list them. In a
  project on another px release (another major, or minor in 0.x) it runs
  that release's through `uvx`.
- **New** `px upgrade`: replaces `cmake/px/` with the installed px's
  release; prints the CHANGELOG sections in between and lists your template
  files the release has otherwise. `px self update [<version>]` installs
  the latest px release first, or the given one.
- `px init` and `px upgrade` copy the template shipped inside `px`: no
  download. The release's `new.cmake`, `new.sh` and `new.ps1` are gone:
  `install.sh` / `install.ps1` install `px`, then `px init` makes projects.
  Without `px`, copy `template/` and rename `myproj` in its
  `CMakeLists.txt`.
- A new lib's header is clang-formatted (`namespace <name> {}`), so
  `px format --check` passes on it.

## 0.4.0

Template `justfile` review before 1.0; copy the new `justfile` into your
project:
- **Renamed** the check `stl_checks` to `stl_assertions`, after its option
  `PX_ENABLE_STL_ASSERTIONS`.
- **Renamed** `cpu_usage` to `cores_percent`: the share of cores used as
  build jobs (default 80).
- `just --list` describes every recipe in one line.
- **Changed** `new.sh` / `new.ps1` arguments: options instead of CMake `-D`
  flags: `[<name>] [-f|--force] [-t|--tag <version>] [--repo <url>]`
  (`| sh -s -- foo --tag 0.3.0`; the `v` is optional). A name makes the
  project in `<name>/`; without one, the current dir as before.

## 0.3.0

API review before 1.0. To upgrade, rename in your sources, `cmake/deps.cmake`, the root
`CMakeLists.txt`, and in your configure commands, presets and CI:
- **Renamed** `SUBDIR` of `px_import_dependency` to `INCLUDE_DIR`: it is the
  dep's include dir, not a dir for `add_subdirectory`.
- **Renamed** `DEPS` of `px_setup_export` to `PACKAGES`: it takes
  `find_package` names, not targets as `DEPS` does in `px_make_*`.
- **Renamed** `PX_FORCE_ERRORS` to `PX_WARNINGS_AS_ERRORS` (`just
  strict=true` is unchanged). The old name is ignored: CMake lists it as an
  unused variable.
- **Stricter calls**: an unknown argument to `px_make_*`,
  `px_import_dependency`, `px_setup_export` or `px_pre_project` stops
  configure, naming it. `px_make_*` took extra arguments as source files, so
  a mistyped keyword failed later as a missing file; extra sources are gone
  (a target is its directory). `px_import_dependency` takes one source:
  `REPOSITORY`, `GITHUB`, `GITLAB` or `BITBUCKET`.
- **Prefixed lib headers**: a lib's headers are included as
  `"<project>/<lib>/<path>"` (`"myproj/util/geo/vec.hpp"`), in the build as
  when installed, so same-named headers of two libs or projects no longer
  shadow each other. The directory layout doesn't change: px forwards the
  paths to your files. Update includes of other libs' headers; relative
  includes inside a lib keep working. Installed consumers put `include/` on
  their path (it was `include/<project>/<lib>/`).
- **Renamed** the export macro `<LIB>_API` to `<PROJECT>_<LIB>_API` and its
  header `<lib>_export.hpp` to `<project>/<lib>/export.hpp`: a lib name used
  by two projects no longer clashes. A lib can't have its own `export.hpp` at
  its root.
- **Renamed** the target `all_verify_interface_header_sets` to
  `verify_headers`.
- `just list` shows executables (what `just run` takes) apart from
  libraries. Projects made from the template get it by copying
  `justfile`.

## 0.2.0

- **Stability**: [Project](docs/project.md#stability) lists what px keeps
  working across releases of a major from 1.0 on; anything else is
  internal.
- **Declared px version**: `px_pre_project(PX_VERSION x.y)` names the px a
  project was written for, and is required. px refuses a project written
  for a newer px; later releases will gate behaviour changes on it, so a
  project keeps the behaviour it was written for until it raises it. To
  upgrade, add `PX_VERSION 0.2` to the call.
- **Lock file format**: `cmake/deps.lock` gains a `format 1` line, written
  at the next configure. A px refuses a lock of a newer format instead of
  misreading it.
- **Renamed**: the API starts with `px_`, so it can't clash with another
  project's functions: `px_pre_project`, `px_post_project`, `px_make_exe`,
  `px_make_lib`, `px_make_test`, `px_setup_testing`, `px_setup_export`,
  `px_import_dependency` and `px_log_*`. To upgrade, add `px_` to these calls
  in `CMakeLists.txt`, `cmake/deps.cmake` and each `projects/` and `tests/`
  dir.
- **Renamed**: internal functions start with `__px_`, so they can't clash
  with a parent project's. That includes `setup_warnings`,
  `setup_sanitizers`, `setup_hardening`, `setup_coverage` (`make_*` calls
  them), `newest`, `log_level_to_notice` and `log_level_restore`, which had
  public-looking names.

## 0.1.7

- **Coverage**: `just coverage` runs the tests in its own Debug build dir
  (`.build/coverage/`) and reports which lines of the exes and libs they
  ran: a summary and an HTML report. Each compiler gets its own tool:
  llvm-cov for Clang (also Apple's and clang-cl), gcovr for GCC,
  OpenCppCoverage for MSVC. Plain CMake: `PX_ENABLE_COVERAGE` and the
  `coverage` target.
- **Fix**: on macOS (AppleClang, arm64), warnings as errors failed every
  build on `-fstack-clash-protection`, which Clang ignores there: hardening
  flags are now probed as errors.

## 0.1.6

- **clang-tidy**: `just tidy=true build` (`PX_USE_CLANG_TIDY`) runs it on
  own targets while building, with the template's new `.clang-tidy`; with
  `strict=true` its findings are errors; `CLANG_TIDY` (env) picks the
  binary. The template's CI runs it in the Clang build.
- The template's `just` loads a `.env` next to the justfile, if any
  (`PX_DIR`, `CC`, ...); git ignores it.
- The template's CI uses `actions/checkout@v7` and `actions/cache@v6`
  (Node 24; GitHub deprecated Node 20).

## 0.1.5

- **Hardening**, on by default for own targets: stack protector, stack
  clash protection, CET / branch protection, relro/now, `_FORTIFY_SOURCE=3`
  in optimized builds, and standard library assertions in Debug. A memory
  bug now aborts with a message instead of corrupting memory. Off with
  `just hardening=false` (`PX_ENABLE_HARDENING`); STL assertions in every
  config with `just stl_checks=true` (`PX_ENABLE_STL_ASSERTIONS`).
- **Sanitizers on Windows**: clang-cl gets UBSan, and its sanitizer runtime
  is linked (CMake links clang-cl without the driver, so ASan builds failed
  to link). Clang ASan builds use the release CRT for the whole tree, since
  it rejects the debug one. ASan turns incremental linking off, adds debug
  info in every config, turns the STL's container annotations off (they
  must match the deps', built without ASan) and copies its runtime DLL next
  to each exe. clang-cl gets no `/Zc:preprocessor` (it rejects it), and its
  runtime is also found in LLVM's Windows installer layout.
- **Fix**: on Windows, a Debug project failed to link compiled C++ deps
  (LNK2038): deps build as Release with the release CRT. They now keep the
  project's CRT (debug CRT in Debug), still optimized. Deps below
  `cmake_minimum_required(3.15)` get it too.
- **Crashes**: `just crash <exe>` shows the OS's record of its last crash
  (coredumpctl, WER, macOS reports), `just crash_debug <exe>` opens it in a
  debugger, and `just crash_dumps <exe>` keeps WER full dumps on Windows.
- **CI for new projects**: the template ships a GitHub Actions workflow
  (`.github/workflows/ci.yml`): Debug with ASan, UBSan and warnings as
  errors on GCC and Clang, tests, and the format check.
- **Workflow presets**: `cmake --workflow --preset <preset>` configures,
  builds and tests in one command, without just.

## 0.1.4

- **Checks instead of preset variants**: presets are now only `debug`,
  `profile` and `release`. Sanitizers and warnings as errors are options on
  top of any of them: `just asan=true ubsan=true strict=true build`, or
  `-D PX_ENABLE_ASAN=ON` etc. with plain CMake. They stay in the build dir
  until set again, and the configure log shows them. The `*-asan`,
  `*-sanitizers`, `*-strict`, ... presets are gone, and every preset builds
  into `.build/<preset>/`.
- **Sanitizers**: TSan, MSan (Clang) and LSan (`PX_ENABLE_TSAN`,
  `PX_ENABLE_MSAN`, `PX_ENABLE_LSAN`; `just tsan=true` ...). Combinations
  the compilers reject fail at configure.
- **Renamed** `PX_FORCE_ERROR` to `PX_FORCE_ERRORS`; the old name is
  ignored.
- **Presets** have a display name and a description for IDEs.
- The template's `.gitignore` ignores `CMakeUserPresets.json`.
- **px's tests**: 4 builds per compiler instead of about 14, each
  combining several checks and named after them (`libs_release_lto_asan`,
  `libs_multi_config`, `nested_px_tsan_lock`, `template_example_project`).
  The new-project test now also builds. Dropped: the plain CMake parent and
  the Debug install. CI lowers ASLR entropy so TSan can start.

## 0.1.3

- **Fix**: `just` (the project list) failed in a project without tests.
- **Fix**: `just test` / `ctest --preset` failed in a project without tests;
  the test presets no longer set `noTestsAction` to `error`.

## 0.1.2

- **New project**: `curl -fsSL https://github.com/byBretema/px/releases/latest/download/new.sh | sh`
  (or `irm …/new.ps1 | iex` on Windows) turns the current dir into a git repo
  made from the latest release's template, named after the dir. They check
  for CMake and git, ask before using a dir that isn't empty, and run
  `new.cmake` (`NAME`, `FORCE`, `PX_GIT_TAG`).
- **Releases**: a green `v*` tag becomes a GitHub Release, with its
  CHANGELOG section and `new.cmake`, `new.sh`, `new.ps1` pinned to it.

## 0.1.1

- **Lock file**: configure writes `cmake/deps.lock`, the commit each dep's
  URL and `TAG` resolved to, and fetches that commit while they match
  (`PX_DEPS_LOCK`). Deps are re-fetched once, as their stamps now also hold
  the commit.
- **Fix**: the "save your local changes as a patch" hint pointed into px's
  own dir; it now names the project's `cmake/patches/<ns>.patch`.
- **Sanitizers**: support is probed at configure, so a toolchain without the
  sanitizer runtimes (MinGW GCC, for one) fails there with a clear message.
- **mold**: used for ELF targets only; skipped for Windows (MinGW included)
  and macOS.

## 0.1.0

First release.

- **Layout**: `framework/` (px itself), `template/` (the skeleton a project
  starts from), `tests/` (fixtures CI builds px in).
- **Loading px**: the template's `cmake/px.cmake` uses `PX_DIR`, else an
  installed px, else fetches `PX_GIT_TAG` (default `v0.1.0`) once into the
  deps dir. A px project nested in another reuses the parent's px and checks
  its version.
- **Targets**: one per `projects/<name>/` dir, sources globbed.
  `make_exe`, `make_lib(SHARED|STATIC|HEADER_ONLY)`, `make_test`, each linking
  only its own `DEPS` (libs also `PRIVATE_DEPS`). Libs are
  `<project>::<name>`; compiled libs export what `<NAME>_API` marks.
- **Dependencies**: `import_dependency()` in `cmake/deps.cmake`: shallow git
  fetch of a tag or commit, optional patch, `OPTIONS`, `DEFINES`, per-dep
  build type and compiler floors. Sources are shared across build dirs and
  re-fetched only when URL, tag or patch change; local edits block a re-fetch.
- **Defaults**: C++23 (`PX_CXX_STANDARD`), strict warnings for own targets
  only (`PX_EXTRA_WARNINGS`), hidden visibility, PIC, LTO in Release and
  RelWithDebInfo (not for STATIC libs), ccache, mold,
  `compile_commands.json` at the project root.
- **Presets**: `debug`, `profile`, `release`, each with `-asan`, `-ubsan`,
  `-sanitizers` and `-strict` (warnings as errors) variants.
- **Install and package**: `setup_export()` installs targets with a
  `find_package` config, plus only the deps installed targets need, through
  the deps' own install rules. CPack archives; relocatable RPATH.
- **As a subproject**: under any CMake project or another px project, with
  shared deps and prefixed exe names.
- **Tooling**: `just` recipes over plain CMake (build, test, run, install,
  package, format, add_exe, add_lib); clang-format with a pinned version.
- **Generators**: Ninja (presets), Ninja Multi-Config and Unix Makefiles.
