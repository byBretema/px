# Changelog

biga follows [semantic versioning](https://semver.org). While in 0.x, a minor
release may break projects (listed under "Breaking"); a biga accepts requests
for its own minor and, from 0.10, the one before it.

## 0.20.0

From moving POCO, DuckDB, Bitcoin Core, Folly and OBS Studio to biga (`reviews/poco.md`, `reviews/duckdb.md`,
`reviews/bitcoin.md`, `reviews/folly.md`, `reviews/obs.md`).

Breaking:
- A project's targets are in `targets/`, not `projects/`: it holds executables and libraries, not
  projects. Configure stops until you rename it. To move a project:
  1. `git mv projects targets`, and `add_subdirectory(targets)` in `CMakeLists.txt`.
  2. In `.clang-tidy`, `projects` is `targets` in `HeaderFilterRegex`. Look for `projects/` in your
     CI, scripts and `cmake/biga/doxygen.cmake` too.
  3. `biga upgrade`, and `biga_pre_project(BIGA_VERSION 0.20)` once it builds.

  Includes don't change: they never had `projects/` in them.
- `find_package(<project> COMPONENTS a b)` searches only for the dependencies of `a`, `b` and the
  libraries they use, not for all the project's. If a program names some libraries and links another
  one, add it to its `COMPONENTS`: CMake may now say that a target of a dependency is missing.
- Two libraries in one directory stop configure, as every file would be in both. Before, they built but
  didn't install. Give each its own directory.
- `.S` and `.s` files in a target's directory are compiled if `project()` has `ASM` in its `LANGUAGES`.
  If you add yours with `target_sources`, nothing changes. `EXCLUDE` those of other processors.
- `CMAKE_CXX_EXTENSIONS` set before `biga_post_project()` counts for your targets. Before, biga
  turned it off. Dependencies don't get it.
- A `SHARED` library hides its C functions too, as it did with C++. If one that others use isn't marked,
  linking says `undefined reference`: mark it with the library's macro, or `EXPORTS ALL`.

Added:
- `SOURCE_SUBDIR` in `biga_import_dependency`: a dependency whose `CMakeLists.txt` isn't at the root
  of its repository, such as expat, lz4 and zstd. `biga add` finds it and writes it.
- Benchmarks: `biga new <name> --benchmark` makes `benchmarks/<name>.cpp`, and `biga_make_benchmarks` a
  program of each file there, as `biga_make_examples` does. `biga list`, `biga link` and `biga run` know
  them, and `biga run` warns about one in a debug build.
- `biga migrate-check` also says which definitions (`-D`) are only in the old build or in the new one,
  which C++ standard each one uses, and which options for the processor (`-mavx2`).
- A warning about assembly files that aren't compiled, with what to do.
- When an installed library needs a dependency that doesn't install itself, a warning says which one, why,
  and the option that may turn it on. `biga link` tries that option first.
- When `biga build verify_headers` fails, it says where to list a header of another system.
- `biga migrate-check` looks inside the files of a unity build, which are now in the docs too.
- The docs say how to make a plugin whose code a program can also have inside, and how to let who
  builds a library choose static or shared.
- Docs: packages for DEB, RPM and Windows, a `pkg-config` file with another name, running a dependency's
  tests, and what to check outside CMake when migrating.
- A `.qrc` in a target's directory is compiled, like a `.cpp`, if the project finds Qt. One that lists a
  file that isn't there is left out, with a warning.
- The configure log says which generated headers an `INCLUDE_PREFIX .` library installs.
- `DEPS` and `PRIVATE_DEPS` take a dependency declared `OPTIONAL` by its name: if it isn't there, they leave it
  out and the configure log says from which targets. Before, it needed `$<TARGET_NAME_IF_EXISTS:...>`, which still works.

Changed:
- `--warnings baseline` has no `-Wpedantic` for C, where GNU's extensions are on.
- In the build directory, a program or library also looks for shared libraries in its own directory, as when
  installed: one opened by its name (`dlopen`) is found.
- `verify_headers` says "maybe", and doesn't fail, for one of `PRIVATE_HEADERS` included inside an `#if`.
- `biga init` in a directory with files says what it adds and changes before it asks. It edits only its
  lines of `CMakePresets.json`, and doesn't format the rest again.
- "is NO_INSTALL, but installed targets need it" says through which libraries.
- A dependency whose headers are all generated in its build directory, such as pcre2, needs no
  `INCLUDE_DIR`.
- `VERSION` in a `STATIC` library does nothing, instead of stopping configure.
- `biga init` in a directory with C or C++ code doesn't add `.clang-format`, as `biga fmt` would
  reformat it all. It says so. Nor does it add its CI to a project that has its own workflows.
- The warning about static libraries copied into several shared ones has a line for each, and cuts long
  lists: `--log-level=VERBOSE` has them whole.
- Configuring a project with many targets and dependencies is faster: Folly, with 285 tests, went from
  157 seconds to 8.
- `verify_headers` doesn't compile headers whose name ends in `-inl.h` on their own.
- `biga_add_legacy` with a directory outside the project says what to use instead.
- `EXPORTS` in a `MODULE` library: the error says that it isn't needed.
- `biga migrate-check` works with the old build of another clone of the project: files with the same name
  are paired by their content.

Fixed:
- `biga migrate-check` said that the C or C++ standard changed when one build didn't write it because it is
  the compiler's default.
- A generated header was taken for any library's: `verify_headers` could say to link one that has nothing to do
  with it, and the log said that several libraries install it.
- An installed `STATIC` library can have `$<COMPILE_ONLY:x>` in `PRIVATE_DEPS` when `x` isn't installed:
  nobody needs it.
- A hardening flag that the project sets wins over biga's. Before, biga's `-fstack-protector-strong`
  undid an `add_compile_options(-fstack-protector-all)`, without a word.
- "uses the system's ZLIB" for a dependency whose library doesn't use it: only one of its programs
  does, or it links yours.
- "there's no such target" for `windows:x::x` in `DEPS` on another system.
- `biga install` failed with "file INSTALL cannot find" when a dependency installs a program through a
  CMake function or macro of its own, as expat does with `xmlwf`. Also when a macro puts the library's
  name together, as in libevent, and when a `foreach` has an empty item, as in gflags.
- A dependency's installed programs and shared libraries find the shared libraries installed with them.
  Before, on Linux and macOS, a program of yours using a shared library that uses another one didn't
  start from the install, unless the dependency's CMake took care of it.

## 0.19.0

From moving five known projects, spdlog, SFML, Drogon, KeePassXC and ImHex, to biga (`reviews/`).

Breaking:
- Everything of biga's in a project is in `cmake/biga/`, as `cmake/deps.cmake` is a name that
  projects already use. biga doesn't look in the old places: until you move the files, `biga` says
  "not in a biga project", `biga upgrade` too. Don't run `biga init` there. To move a project:
  1. In `cmake/`, move `deps.cmake`, `deps.lock`, `doxygen.cmake`, `patches/` and `vendor/` into
     `cmake/biga/`, and `presets/users/` to `cmake/biga/user_presets/`. Delete `cmake/presets/`.
  2. Replace `cmake/biga/biga.cmake` and `cmake/biga/presets.json` with the `cmake/biga/internal/`
     of a new project: `biga init tmp`, in another directory, makes one. Take also its `README.md` of
     `patches/` and `user_presets/`.
  3. Write the new paths in `CMakeLists.txt` (`include(cmake/biga/internal/biga.cmake)`),
     `CMakePresets.json` (`cmake/biga/internal/presets.json`), and `CMakeUserPresets.json` if you
     have one.
  4. In `deps.cmake`, `CMAKE_CURRENT_LIST_DIR` is now `cmake/biga/`: check the paths that use it,
     such as `CMAKE_MODULE_PATH`.
  5. Once it builds, write `biga_pre_project(BIGA_VERSION 0.19)`.
- `biga user` is `biga user-preset`.
- `biga upgrade` and `biga init` replace only `cmake/biga/internal/`.
- `BIGA_CXX_STANDARD` is the standard your targets compile with, not the oldest one: with 17,
  a compiler whose default is newer now uses C++17. A dependency that needs a newer one still
  raises it.
- A library with its own `Export.hpp`, in any case, stops configure, as `export.hpp` did:
  Windows and macOS take one for the other. `EXPORTS OWN` allows it.
- `biga_find_dependency` stops when the package's find module makes the target but says that it
  found nothing. With `OPTIONAL` it warns: check `<package>_FOUND`.
- `biga_runtime_files` installs the files only if their target is installed. A test's data, and its
  private keys, went in the package.
- A `MODULE` with a symbol that nothing it links has doesn't build. If it is of the program that
  loads it, add `UNDEFINED_OK`.
- A `SHARED` library that you build in a subdirectory of `bin/`, such as `bin/plugins/`, is installed
  there, as a `MODULE` was. The others are still installed in `lib/`.
- `find_package(<project>)` runs every `.cmake` file that the project installs next to its package,
  for its CMake functions. Install in a subdirectory a script that is for `cmake -P`.
- What dependencies put in `share/doc/` isn't installed, except licenses.
- Generated headers in `BIGA_GENERATED_DIR` under a library's include path (`<project>/<library>/`)
  are installed with it. Name the private ones in `PRIVATE_HEADERS`.

Added:
- `ONLY_WINDOWS`, `ONLY_LINUX`, `ONLY_BSD`, `ONLY_MACOS` and `ONLY_UNIX`: the files of a target that
  only that system compiles. In `DEPS`, `bsd:` is new.
- Several targets of a repository in one `biga_import_dependency`, and of a package in one
  `biga_find_dependency`. A later import of a repository can leave out its `TAG`, `PATCH`,
  `SUBMODULES`, `OPTIONS` and `BUILD_TYPE`: the first one's are used.
- `biga self update` says when the new release may break your projects, with its changelog.
- `INCLUDE_PREFIX .`: headers included by their path in the library's directory.
- A warning when `cmake/biga/internal/` was edited. `biga upgrade` puts its files back.
- `biga_find_dependency(... LIBRARY ... HEADER ...)`: a system library without a CMake package. `biga
  add --system` writes the line.
- `biga_make_test(... LAUNCHER ...)`: the program that starts a test, such as `dbus-run-session`.
- `biga_make_lib(... EXPORTS OWN)` keeps the code's own export macro, and `EXPORTS ALL` exports
  everything. Neither generates `export.hpp`.
- `PRIVATE_HEADERS`: headers that aren't installed. `verify_headers` fails if a public one
  includes one.
- `INCLUDE_PREFIX`: a published library moved to biga keeps the includes of its users. Only for
  that: see "Migrating a project".
- `biga_make_test(... ARGS ...)`: the test program's arguments.
- `biga_make_test(... NO_CTEST)`: for `catch_discover_tests` and `gtest_discover_tests`. `biga test
  <name>` runs its cases.
- `biga_make_manual_test`: a test that needs a server or a person. It is built, and run with
  `biga run`, not by `ctest`.
- `BIGA_DEPS_SHARED`: `OFF` makes all dependencies static, `ON` shared, whatever `BUILD_SHARED_LIBS`
  is for your own libraries.
- A warning when a dependency's `find_package` gets the system's copy of a library that you
  import, or none, and the docs of what to do: "A dependency that searches the system".
- `<project>_INSTALL`: a CMake project that has yours with `add_subdirectory()` installs it whole,
  with its package and dependencies. `<project>_INSTALL_DEPS=OFF` leaves the dependencies out,
  also in a project of its own.
- `biga_import_dependency(... COMPONENTS ...)`: for a dependency whose package needs them named, such
  as zlib's static library.
- `biga_setup_export(PKGCONFIG)`: a `.pc` file for each installed library.
- `biga migrate-check <old library> <new library>`: the symbols the new one no longer exports.
- `verify_headers` says how many headers of each library it checked, and which it can't.

Changed:
- New projects have no `vendor/` directory. One you make works as before.
- `biga_import_dependency` doesn't ask for `INCLUDE_DIR` when the library's target declares several
  directories: you get them all.
- `DUPLICATE_OK` is for the library, and what it uses of its own repository, whoever links it.
  Another dependency that linked it brought the warning back. What it uses of other repositories
  isn't covered now: you may see a new warning, which was hidden.

Fixed:
- A dependency that is an `OBJECT` library wasn't linked. In a MODULE nothing said so until the
  program loaded it. Its objects now go in each target with it in its `DEPS`. If you added them with
  `$<TARGET_OBJECTS:...>`, you can remove that.
- A dependency with no CMake package, but with a library inside that has one, stopped the
  project's install.
- Qt tests with their class in a header beside each `.cpp` didn't link with `biga_make_tests`: a
  header with a test's name is only that test's.
- A find module that finds the library and makes no target: the error named other packages'
  targets. It says what to write.
- A warning about `add_test()` in `tests/`, if there was a `tests/common/`.
- A static library that uses a dependency with no CMake package, such as Brotli, couldn't be
  installed. The dependency's libraries go in your project's package.
- `INTERNALS_OF` a library with `windows:` or `linux:` in its `DEPS` wrote a build that didn't
  start: `bad $-escape`.
- `verify_headers` took the C library's headers for a dependency's, if its find module gives
  `/usr/include`.
- `EXCLUDE dir/` and `EXCLUDE ./dir` left nothing out, and said nothing. They are `dir`.
- `verify_headers` failed if `PRIVATE_HEADERS` named a generated header.
- A biga project inside one that already had one of its dependencies didn't configure: it brought
  a second copy, with the same target names. It uses the parent's.
- A biga project installed as a dependency, with a `SHARED` library or a `MODULE` that nothing links,
  stopped the install: "cannot find". They are built.
- `find_package(<project> COMPONENTS <library>)` failed. Each library is a component.
- The package of a static library lacked the dependencies that its dependencies use, or looked
  for them too late.
- The package didn't have the project's own `Find<name>.cmake` files, which it uses.
- `cmake/biga/deps.lock` lost the lines of dependencies imported in a `foreach`
  (`Vorbis::${lib}`) when they weren't imported on that system.
- `biga_find_dependency` ran the find module again for each target of a package. Many fail then, or
  need a check for it.
- `biga link` and `biga unlink` took the words after `ARGS`, `EXPORTS`, `PRIVATE_HEADERS` and
  `INCLUDE_PREFIX` for dependencies.
- The configure log's library names have the build type's suffix (`DEBUG_POSTFIX`).

## 0.18.1

Changed:
- Configuring prints about half: no value that is the default, title without lines or empty
  line. `--log-level=VERBOSE` shows every value.
- It says every option that the build dir keeps and isn't the default: `--no-lto`, `--deps-cache`,
  `--locked` and others said nothing.

## 0.18.0

Breaking:
- `biga docs` is `biga self docs`: next to `biga doc`, which is about your project.

Added:
- `biga doc` makes a web of your libraries with Doxygen, from the comments in their
  headers. Each header's page says how to include it. It also writes what has no comment
  and Doxygen's warnings to files, and says how many there are: `--show` prints them, by
  file. `--open` opens the web. Without `biga`, it's the `<project>_doc` target.
- The web's look: the Catppuccin theme, light or dark, without Doxygen's relief. The diagrams too.
- `cmake/doxygen.cmake`, in the template: every option of Doxygen, with its value and what
  it does, to change there. Projects made before don't have it, nor need it: `biga init
  --force` in the project adds it.

## 0.17.2

Added:
- A warning when a dependency carries its own copy of another one you import, in another
  version, and a program gets both: spdlog and fmt. It names the options that may fix it.

Fixed:
- `biga test util`, with a library `util` and a test `test_util`, built the library, ran no
  test and passed. It runs the test, and a name without tests fails.
- `biga run`, `biga build` and `biga test` in a copy of a project used the original's build. They say so.
- `biga clean --deps` deleted a dependency with your changes when git refused to read it (another user's
  files), and one with a stash.
- `biga remove` took out a dependency still used in a generator expression, and comments
  above it about others.
- `biga run` gave a program 0.25 s to end after Ctrl+C, and lost its exit code.
- `biga run --preset <name>` ran another preset's program if that one doesn't inherit biga's.
- An installed program could miss a library of a biga project inside yours, and an installed
  library that uses one didn't configure if it was added with `add_subdirectory()`.
- An example of several files took the libraries it uses out of the package.
- Two targets with the same `biga_runtime_files()` stopped every build with Ninja.
- After `biga build --asan --tsan`, which can't be, every later build failed too: the build dir
  goes back to the sanitizers it had.
- `cmake/deps.lock` lost the lines of dependencies imported only on another system, in
  `cmake/deps.cmake`, another file of `cmake/` or a project inside yours.
- A dependency saw biga's own variables: libpng up to 1.6.44 didn't build.
- With `--deps-cache`: a moved tag wasn't followed after deleting its lock line; simdjson 3, which
  doesn't install its headers, didn't compile; and with other generators than Ninja, a change in a
  header of yours that a dependency includes didn't rebuild it.
- An installed program didn't start if it used a prebuilt `.so` without a SONAME.
- `BIGA_DEPS_MIRROR` in a directory failed for submodules, and a `REPOSITORY` with a space always.
- `PCH` in a target with C files; `biga_runtime_files(GENERATED)` with Makefiles; an unsaved
  file in Emacs broke the build.
- Commands ended in a Python error with a `CMakeLists.txt` that isn't UTF-8, without CMake,
  or with output in Windows' old encoding.
- `biga user` left presets that CMake can't read if `CMakeUserPresets.json` was of version 3
  or had one of that name.
- `biga new`: a root `CMakeLists.txt` with Windows line endings keeps them, `project("name")`
  works, and `biga new test` and other names that CMake has are refused.
- `biga update` without a terminal fails if it couldn't look for the updates.

Changed:
- The README has what the command line does, and a comparison with other languages' tools.
- The program that `biga new` makes says hello, and the library has a function: with MSVC, one
  that exported nothing couldn't be linked (`LNK1104`).
- `biga coverage` takes `--clang`, `--gcc` and `--msvc`, and says it at configure if Clang's
  coverage runtime isn't installed.
- A name in `DEPS` that no target has gets a suggestion.
- The template's `.clang-tidy` leaves out `bugprone-exception-escape`: it warned of most `main()`.
  GCC and Clang themselves warn of a `throw` in a destructor or a `noexcept` function.
- `biga build util --release app`: names can go after a flag. A flag with a typo gets a suggestion.

## 0.17.1

Added:
- `biga list --json` and `biga tree --json`, for scripts and editors.
- `biga build --timings` also draws the build in an HTML page: what ran when, and what
  ran with everything else waiting for it.

## 0.17.0

Added:
- `DEV` in `biga_import_dependency` and `biga_find_dependency`, and `biga add --dev`: a
  library that only tests and examples use. It isn't fetched when the project is inside
  another one.
- The licenses of the dependencies in what you install go with it, in
  `share/licenses/<dependency>/`, and configure warns about one that has none.
  `BIGA_INSTALL_LICENSES=OFF` turns it off.

## 0.16.0

Breaking:
- Everything has the names it keeps: the `biga` command, the `biga_*` functions, the
  `BIGA_*` options and variables, `cmake/biga/` and `~/.biga/cache`. `biga upgrade`
  doesn't move projects of earlier releases: make a new one with `biga init` and copy
  your `projects/`, `tests/` and `cmake/deps.cmake` into it, with the new names.
- `biga format` is `biga fmt`.
- The dependencies built once per machine are in `~/.biga/cache`, not `registry`, and
  `biga clean --deps-cache` deletes the unused ones, not `--registry`: the name of
  `biga build --deps-cache`, which turns them on.

Added:
- `biga completions <shell>` prints what bash, zsh, fish or PowerShell needs to complete
  biga's commands, flags, targets and dependencies with Tab.
- `examples/`: each source file is a program, linking what `biga_make_examples(DEPS ...)`
  says, that isn't installed. `biga new <name> --example` makes one, `biga run <name>`
  runs it.
- `biga build --timings` lists the files, links and targets that take longest to build.
- `--locked` (`BIGA_DEPS_LOCKED`): configure stops if a dependency isn't in
  `cmake/deps.lock`, instead of adding it. For CI.
- `--offline` (`BIGA_DEPS_OFFLINE`): configure fetches nothing, and names the dependency
  whose sources aren't here.
- `biga vendor` copies the sources of the dependencies into `cmake/vendor/`: once committed,
  the project builds without network, or if a repository is gone. `biga add`, `biga update`
  and `biga remove` then keep it up to date.
- The template's `.clang-tidy` finds more bugs: members left uninitialized, a base class
  without a virtual destructor, a derived object copied into its base, arguments that look
  swapped, a missing `std::move` or `std::forward`, coroutines that use what is already gone,
  one-argument constructors without `explicit` and `atoi`. It leaves out the pedantic checks
  that newer versions of clang-tidy add. Projects have their own copy: take the new
  `Checks` and `CheckOptions` from the template's.

Fixed:
- With git set to sign commits or tags (`commit.gpgsign`, `tag.gpgsign`), or with hooks for
  every repository (`core.hooksPath`), dependencies couldn't be fetched or patched.

## 0.15.0

Added:
- Dependencies can build once per machine, into `~/.biga/registry`, for every project, git
  worktree and build directory that needs the same ones, instead of each building its own.
  Off by default: `biga build --deps-cache`, or `BIGA_DEPS_CACHE=ON` in the environment, turns
  it on. `cmake/deps.cmake` stays as it is, unless it changes a dependency's own targets:
  add `CACHE OFF` to that import. What can't be built apart from a project builds in it, as
  before, and configure says why. See "Build dependencies once" in `docs/dependencies.md`.
- `CACHE OFF` in a `biga_import_dependency`, `BIGA_DEPS_CACHE` and `BIGA_DEPS_CACHE_DIR`.
- `biga clean --registry` deletes from there what no project has used in 90 days
  (`--days <n>`). It asks which, and `-y` doesn't.
- `biga tree` says which dependencies come from there, and why the rest don't.
- Configure warns when an installed library needs an install option of a dependency
  (`FMT_INSTALL=ON`) that only biga turned on, and `biga link` adds it to its `OPTIONS`.

Changed:
- `-j` and `BIGA_JOBS` also limit the dependencies that a configure builds.
- The template's CI keeps the built dependencies between runs and deletes the unused ones.
  To have it in your project, copy the two steps from the template's `ci.yml`.
- `biga run` of a program that isn't there lists those there are.
- Configure says `Fetched already ->`, not `From cache ->`, for a dependency in `.deps/`.

Fixed:
- With Xcode's generator (16 or newer), Debug builds with warnings as errors failed:
  `'_LIBCPP_HARDENING_MODE' macro redefined`.
- After saving edits of a dependency as its `PATCH`, configure still stopped to protect them.
- `biga tree | head` ended with a Python error.

## 0.14.2

Fixed:
- A configure run by a git hook or `git rebase --exec` that had to fetch a dependency did
  it in your own repository: it could move its HEAD, add a remote and tags, or leave
  `core.bare = true`, after which git refuses to work there. If that is your case,
  `git config core.bare false` fixes it.
- `biga clean --deps` deleted changes made in `.deps/` without a word. Checkouts with
  changes now stay, and biga names them.
- Changing a dependency's version or patch also deleted commits made in its checkout in
  `.deps/`, and new files if your git config hides them. It now stops, as with edits.
- `biga add` and `biga link` wrote over what was changed in `cmake/deps.cmake` or a
  `CMakeLists.txt` while they ran, two `biga add` at once included.
- After a dependency that stopped the configure (a failed `biga add`), the others could be
  built with its `BUILD_SHARED_LIBS`, until a clean build.
- A shared library whose own install rules are off (yaml-cpp's), used in a `PRIVATE_DEPS`,
  wasn't installed: the program didn't start out of its build directory.
- `biga link` and `biga add` kept one line ending only in a file with both, and could write
  an option inside a `#[[ ]]` comment.

A project gets the first one, and those of its configure, with `biga upgrade`.

## 0.14.1

Fixed:
- `SUBMODULES OFF` fetched every submodule from the second configure on.

## 0.14.0

Added:
- `biga tree`: which targets use which dependencies, in what version, and what the
  dependencies download by themselves, which `cmake/deps.lock` doesn't hold.
  `biga tree <target>` shows a part of it, and `biga tree --who <dependency>` who uses it.
- Configure warns when a dependency asks for another version of one that the
  project imports: a newer one, or of another major.
- Configure and `biga add --system` say when an installed package is there for
  other build types only (Conan's, installed for Release and used in Debug),
  which until now was just a missing header or symbol in the build.

Changed:
- A dependency that downloads, with `FetchContent` or CPM, a library the project
  imports before it gets that import, instead of failing with `cannot create target`.
  `-D BIGA_DEPS_ONE_COPY=OFF` turns it off. Imported after it, configure says to
  move the import up.
- `biga add --system OpenSSL` with Conan's packages asks which one, `OpenSSL::SSL`
  and `OpenSSL::Crypto` first, instead of adding `openssl::openssl`, which only
  Conan has.
- `biga add --system --all` and `--target` reach every library the package
  defines, also those of the packages it uses. When biga takes one without
  asking, it names the others.
- The Conan 2 steps in `docs/dependencies.md` are complete: the `conanfile.txt`,
  one install per build type, the generator (it failed with Visual Studio's
  compiler), and Conan's own presets, which stopped every
  preset from loading once `.build` was deleted.

Fixed:
- `biga add` of a library that stops because it needs a newer C++ standard than the
  compiler's default (abseil with Visual Studio) tries with the project's, and
  adds `OPTIONS CMAKE_CXX_STANDARD=<n>` if it works.
- `OPTIONS` named `CMAKE_*` reached the dependencies after that one and the
  project's own targets, and stayed when removed. A build directory made before
  keeps them: `biga config --fresh`, once.
- A header-only dependency that links the system's libraries by name (CLI11 on
  Windows: `shell32`) couldn't be in an installed library.
- `biga add <repo> --keep` could name a program of the dependency instead of its
  library (curl's). Importing a program now warns.
- `biga add --system` leaves out of its question the libraries of the packages a
  package uses: `Qt6Widgets` lists its own, not Qt's internal ones.
- `biga add --system` asks with every library of the package's own, not only those
  named as it (`Foo::a` and `extra::c`): `--all` is for what others
  define. Those empty on this system come last.
- `biga add --system` and `biga_find_dependency` take names with more than one `::`
  (`unofficial::sqlite3::sqlite3`), aliases, and packages that only have components.
- Windows: programs linked at the same time could fail with `Permission denied`
  while copying the same DLL (ASan's, a prebuilt library's) into `bin/`.
- A nested biga project importing another version of a dependency was ignored
  without a word: its warning was hidden with the rest of its messages.
- `biga add` and `biga update` missed the releases tagged `<repo>-<version>` when
  the repository's name has a hyphen (yaml-cpp: 0.8.0 instead of 0.9.0).
- `biga add --target` didn't know an alias written with variables
  (`${PROJECT_NAME}::${LIB_NAME}`: `CURL::libcurl`), and `--keep` guessed another
  name for it.
- `biga add --system` offered Conan's internal targets instead of the library, for
  a package whose library has no `::` and isn't named as the package.

## 0.13.7

Added:
- `biga link` finds the option that turns on a dependency's install rules when an
  installed library needs them, by configuring with it, and asks before adding
  it to its `OPTIONS` (without a terminal, adds it and says so).
- `biga add` of a library that is fetched but doesn't configure asks whether to
  leave its block in `cmake/deps.cmake` to finish by hand. `--keep` doesn't ask.
- `biga build verify_headers` says, without failing, which `DEPS` of a library no
  public header includes (`PRIVATE_DEPS`?), and which `PRIVATE_DEPS` one does;
  with `maybe:` and the reason when it can't be sure.

Changed:
- `biga add` and `biga link` name the packages a dependency needs that aren't
  installed.

## 0.13.6

Added:
- `OPTIONS` a dependency never reads are warned, with those of its options that
  look like it (`GLM_INSTALL`: did you mean `GLM_BUILD_INSTALL`?).
- `biga_find_dependency` and `biga add --system` take packages whose target has no
  `::` (`biga add --system glfw3`: `glfw`).
- `biga link`, `unlink` and `remove` take the part before `::` too, when one
  dependency has it: `biga link CURL app`.

Changed:
- Of a header-only dependency whose headers biga installs, the directories its own
  install rules don't name stay out (Eigen's `blas/` and `lapack/`).
  `INSTALL_HEADERS <dir>...` chooses them.
- `biga add --system` doesn't offer the libraries with nothing in them on this
  system (`OpenSSL::applink` off Windows). By name, they are added.

Fixed:
- One package per component (`CPACK_DEB_COMPONENT_INSTALL`...) made an empty one
  for each component only a dependency names (fmt's `fmt_core`).
- Two dependencies that bring the same target (a fetched zlib and the system's)
  failed with CMake's error alone: `biga` says which one is declared, and where.
- `biga link` names the right install option for more libraries (glm).

## 0.13.5

Added:
- An installed library can use libraries of a nested biga project in its `DEPS`:
  that project's package is bundled, with the libraries needed
  (`docs/subprojects.md`). CMake stopped, "not in any export set".
- Importing a biga project's library needs no `INCLUDE_DIR`.
- `biga add --system Qt6::GuiPrivate`: a library that is in a component of another
  name, which biga finds and writes. `--all` lists all a package defines, not only
  its components.

Changed:
- `biga add --system Qt6` lists its components (`Qt6::Widgets`) instead of its
  internal targets, and suggests one for a misspelt name.

Fixed:
- `biga add --system Boost::Thread` found `Boost::thread` but left `COMPONENTS` out.
- `biga add --system` suggests the right case of a Conan package.

## 0.13.4

Added:
- `biga add --system OpenSSL::SSL` declares an installed CMake package (the
  system's, vcpkg's, Conan's) in `cmake/deps.cmake`, filling in `PACKAGE` and
  `COMPONENTS`; several at once, `Qt6::Widgets@6.5` for a minimum version
  (`docs/dependencies.md` "System packages").
- `INSTALL_HEADERS` takes dirs or files: only those of a dependency's headers
  are installed (`INSTALL_HEADERS Eigen unsupported`).

Fixed:
- Two executables of the same name, in dependencies or in one and the project,
  stopped the build ("multiple rules generate"): the dependency's builds in its
  own dir.
- `biga install` failed when a dependency installs files its build generates: they
  are made first.
- The man pages of dependencies (curl has 501) aren't installed, nor made for it.
- A dependency whose package has another name, or that puts its library in two
  export sets, needs no `PACKAGE` or `OPTIONS` to be installed (libpng).
- `DEPS ZLIB`, for `ZLIB::ZLIB`, warns at configure and names it; it only failed
  when linking.
- The package of a library using a dependency with a version such as
  `8.11.0-DEV` couldn't be found.
- A dependency's `CPACK_*` cache settings changed the project's package.
- `biga add` offered names CMake doesn't take when the library's `project()` has
  spaces, and missed aliases made in a loop.

- Headers a dependency's headers include are installed whatever their extension
  or dir (Eigen 5's `.inc`).
- `biga install` failed with dependencies that install their libraries from a
  function of theirs (abseil).
- `INSTALL_HEADERS` on a compiled library warns: the installed package lacks it.
- Two `biga_find_dependency` of one package that find different versions stop,
  instead of using the first one's or the second's by turns.
- After a failed `--fresh`, `biga build` works again once the mistake is fixed.
- `biga add` knows `absl::strings`, whose target is `absl_strings`.

## 0.13.3

Fixed:
- After a first configure that failed, `biga build`, `run` and `test` stopped at
  "loading 'build.ninja'" once the mistake was fixed; they configure again.
- A dependency that changes its own sources when configured (zlib up to 1.3.1)
  couldn't change version: biga took it for your edits, and warned at each
  configure. Edits of yours still stop it. A checkout fetched by an earlier biga
  needs `biga clean --deps` once.
- `ctest` and `biga test` ran the tests of dependencies that turn testing on
  themselves (zlib, Eigen).
- `biga install` left out public headers without an extension (`Eigen/Dense`),
  without a warning. `demos/` is no longer installed.

## 0.13.2

Added:
- `biga update` lists the newer releases of the fetched dependencies and moves
  the chosen ones, each kept only if the project still configures;
  `biga update fmt`, `biga update fmt@11.2.0` without asking
  (`docs/dependencies.md` "biga update"). A branch moves to its last commit.

Changed:
- The header of `cmake/deps.lock` names `biga update`: one line changes at the
  next configure.
- An `INCLUDE_DIR` the dependency doesn't have stops configure if the library
  has no CMake target, and warns if it has one.
- `biga link <dep> <target>` without `--private` moves it from `PRIVATE_DEPS`
  to `DEPS`; it said there was nothing to change.

Fixed:
- After changing a dependency's version, a build dir kept the old version's
  option defaults, so it could configure where a clean one failed (fmt 12
  turned `FMT_INSTALL` off), or the reverse. The same after taking one of its
  `OPTIONS` away. They are dropped now, except the ones you set. A build dir
  configured with an earlier biga keeps them once more: `biga clean` it before
  changing a version.
- `biga install` failed when a dependency installs a library the project doesn't
  use (zlib's static one, beside the shared). Such targets are built now.
- When an installed library can't be exported because of a dependency without
  install rules, `biga link` and `biga update` say how to fix it.
- `biga link` and `biga unlink` see dependencies in quotes and files starting with
  a BOM, and `biga unlink` says when a target doesn't use the dependency or a
  variable holds it.
- Closing the terminal (Linux, macOS) or killing biga during `biga add`, `link`, `remove` or
  `update` puts the files back, as Ctrl+C did.
- `biga link` blamed the edit when the project was already broken. `biga add` takes
  `github.com/org/repo`, names the repo's other libraries, and for a version
  that isn't there suggests those of the same number.
- Docs: deleting a line of `cmake/deps.lock` doesn't move a branch whose
  sources are already in `.deps/`; `biga update` does.

## 0.13.1

Added:
- `biga link` chooses which targets use a dependency, or one of the project's
  own libraries, and edits their `DEPS`: it asks for both, or takes them,
  `biga link fmt app util` (`--private` for `PRIVATE_DEPS`). `biga unlink` is its
  opposite (`docs/dependencies.md` "biga link and biga unlink"). `biga add` asks
  for the targets too, on a terminal.
- `biga remove <dependency>` removes one from `cmake/deps.cmake` and from the
  targets using it.

Changed:
- `biga add`'s list of libraries is chosen with the arrows, not by number.

## 0.13.0

Breaking:
- biga 0.13 takes projects written for 0.12 or 0.13
  (`biga_pre_project(BIGA_VERSION ...)`). A 0.11 project keeps fetching its own
  biga (its `BIGA_GIT_TAG`); to move it to 0.13, `biga upgrade` and raise its
  `BIGA_VERSION`.
- SHARED libs carry the project's version: `libx.so.1.4.2`, loaded as
  `libx.so.1` (`libx.so.0.4` while the major is 0), with `libx.so` linking to
  it; on macOS `libx.1.dylib`. They had no soname version, so an incompatible
  release replaced the old one under programs built for it. Scripts that copy
  the `.so` alone need the versioned file too. DLL names don't change, nor
  anything without `project(VERSION)`. `biga_make_lib(<name> SHARED VERSION
  <x.y.z>)` gives a lib its own, `VERSION OFF` none (`docs/targets.md`
  "Version of SHARED libraries").
- Installed files are in the components `Runtime` and `Development`, not
  `Unspecified`: `cmake --install --component Runtime`, a DEB or RPM each
  (`docs/install.md` "Runtime and development files"). A plain install and
  `biga package` have everything, as before.
- `PRE_LOG_TAG` is now `BIGA_PRE_LOG_TAG`.

Added:
- `biga add <org>/<repo>[@<version>]` declares a dependency in
  `cmake/deps.cmake`: the latest release by default, and a question when the
  repo has several libraries. `gl:`, `bb:` and `cb:` before it for GitLab,
  Bitbucket and Codeberg, or any git URL (`docs/dependencies.md` "biga add").
- `biga_import_dependency(... CODEBERG <org>/<repo>)`.
- `biga run` without a name runs the project's executable when it has only one.

Fixed:
- The include dirs of a dep that joins them with `$<SEMICOLON>` (googletest)
  are read: "declares no include dir" was wrong.
- A deps dir biga creates has a `.gitignore` of its own: `.deps/` could be
  committed by a plain CMake parent, whose `.gitignore` doesn't know it.
- The root `compile_commands.json` follows the preset built last also when only
  some targets are built (`biga run`, `biga test <name>`, `cmake --build --target`):
  clangd kept the previous preset's flags. `biga coverage` leaves it alone.

## 0.12.2

Changed:
- Docs rewritten: a shorter README that starts with a walkthrough, and every
  page of `docs/` (`biga docs`) reordered from the common case to the rare ones.
  biga itself behaves as in 0.12.1.
- `biga docs` lists only pages for people using biga: "Developing biga" is now
  `CONTRIBUTING.md`, in biga's repo.

## 0.12.1

Added:
- Configure warns when an `LTO OFF` target links a lib built with LTO (a
  STATIC one with `LTO ON`, a SHARED one through `INTERNALS_OF`): Clang
  fails its link with wild, mold or bfd, and the error names no fix.

Changed:
- LTO links keep the code of the parts they optimized in the build dir
  (`CMakeFiles/biga_lto`), and an edit optimizes only what it changed: the
  same binaries, sooner. Clang, clang-cl and AppleClang (ThinLTO's cache),
  GCC 15 and 16 (`-flto-incremental`).
- Configure is faster where biga checks the compiler: hardening flags are tried
  together first, and LTO with the C compiler only if it isn't the C++ one's
  toolchain (Release: on every configure).
- `biga` starts sooner, some 20 ms per command.

Fixed:
- A dep's global launchers (`RULE_LAUNCH_COMPILE` and the like: assimp sets
  ccache there) no longer reach every target: they ran ccache against
  `BIGA_COMPILER_CACHE=none`, and twice with `auto`. One that isn't ccache or
  sccache is undone with a warning.
- `BUILD_TESTING` is per dep, as `BUILD_SHARED_LIBS`: one dep's
  `include(CTest)` or `OPTIONS BUILD_TESTING=...` no longer reaches the deps
  after it. One that relied on an earlier dep's `OFF` needs its own `OPTIONS`.
- More cache entries of a dep's CMake are undone, with the warning: unity
  build, linker type and launcher, cppcheck, cpplint, include-what-you-use,
  AUTOMOC/UIC/RCC, rpath and job pools; and `CACHE INTERNAL` ones.

## 0.12.0

Breaking:
- biga 0.12 takes projects written for 0.11 or 0.12
  (`biga_pre_project(BIGA_VERSION ...)`). A 0.10 project keeps fetching its own
  biga (its `BIGA_GIT_TAG`); to move it to 0.12, `biga upgrade` and raise its
  `BIGA_VERSION`.
- `verify_headers` also fails on a quoted `../` include that leaves its
  target's directory, in libs, exes and tests: list the lib in `DEPS` and
  include `"<project>/<lib>/<path>"` (`docs/targets.md` "Checking includes").

Added:
- `biga_make_test(<name> INTERNALS_OF <project>::<lib>)`: a SHARED lib's
  unexported code in a test, without compiling or listing its sources again
  (`docs/targets.md` "Testing unexported code").
- `<project>::tests_common`: `tests/common/` for the `DEPS` of tests in
  their own directory, not only `biga_make_tests`' ones.
- The template's CI runs `verify_headers`. Existing projects: copy the
  `Headers` step from the template's `ci.yml`.
- `biga build --clang`, `--gcc`, `--msvc` (`config`, `run`, `test`, `install`
  and `package` too): the build with that compiler, in its own build dir,
  through a `<preset>-<compiler>` preset written to `CMakeUserPresets.json`
  (`docs/configuration.md` "Choosing the compiler").
- `biga build --deps-warnings`: `BIGA_DEPS_WARNINGS`, as a flag.
- `biga_glob(<var> <patterns>... [EXCLUDE ...] [DIRS])`: files biga doesn't
  glob itself (QML, shaders), `**` for any depth.
- `INCLUDE_DIR` of `biga_import_dependency` is optional: by default the one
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
- `verify_headers` leaves out the libs of biga projects fetched as deps.
- The `LEGACY_INCLUDES` warning says where a header-only lib is declared
  (was `site-NOTFOUND`).
- Windows: `clang-cl` chosen from a plain terminal is found in Visual Studio.
- Windows: projects under a path with accents build: no compiler cache there by
  default (ccache crashed), `cl` without `/utf-8` (`verify_headers`, plain
  CMake targets) finds libs' headers, `biga` finds the build dir and exes, and it
  doesn't rebuild everything each time (`docs/configuration.md` "Accents in
  paths"). Plain `cmake` with `cl` needs `chcp 65001` for that: configure warns.

## 0.11.0

Breaking:
- biga 0.11 takes projects written for 0.10 or 0.11
  (`biga_pre_project(BIGA_VERSION ...)`). A 0.9 project keeps fetching its own
  biga (its `BIGA_GIT_TAG`); to move it to 0.11, `biga upgrade` and raise its
  `BIGA_VERSION`.
- biga no longer sets ccache's `base_dir` or `-fdebug-prefix-map`: they made
  diagnostics, `__FILE__` and debug info relative to the build dir for
  everyone. Diagnostics and `__FILE__` name absolute paths again, and
  worktrees miss each other's objects unless set up as
  `docs/configuration.md` "Sharing the cache across worktrees" says
  (ccache's own `base_dir`, a prefix map in a personal preset).
- An installed biga is used only for the project's own minor:
  `find_package(biga <version>...<next minor>)`, so `BIGA_GIT_TAG` pins it and
  CI and every machine run the same biga (a newer one installed is skipped,
  the tagged one fetched). From the template's `cmake/biga/` (`biga upgrade`).
- The installed package accepts `find_package(<project> <version>)` of the
  same major only (`SameMajorVersion`; was any newer):
  `biga_setup_export(COMPATIBILITY <mode>)` picks another.
- A nested biga project's option defaults (its `set()` before
  `biga_post_project()`) no longer reach the shared cache: the tree's options
  are the parent biga project's, and a differing default is logged
  (`Options ->`), not fought over every configure with a warning.
- A dep's git submodules are fetched with it, recursively and shallow, as
  FetchContent does (they weren't: such deps failed in their own CMake).
  A dep with large submodules it doesn't build from takes longer to fetch:
  list the ones it needs.
  `SUBMODULES OFF` or `SUBMODULES <paths>` skips them or picks some; a
  checkout from an earlier biga gets them on its next configure.

Added:
- Windows: Ninja with `cl` or `clang-cl` works from any terminal. Without
  VS's compiler environment, configure takes it from `vcvarsall.bat`
  (vswhere) and bakes it into the build dir (`docs/configuration.md`
  "Visual Studio's compiler environment"; `BIGA_MSVC_ENV=OFF` to opt out).
- A nested biga project installs its runtime (SHARED and MODULE libs, and the
  SHARED deps they link) for the parent's install: no headers or package.
- `biga build <lib>` and `biga test <name>` take the names `biga list` shows (`util`
  for `myproj_util`, `geo` for `test_geo`).
- `biga docs start`: the README's quick start.
- `biga user` writes a build and a test preset with the configure one, so plain
  `cmake --build --preset <name>` and `ctest --preset <name>` work.
- `biga init --force` in an existing project adds biga's lines to its
  `.gitignore` and biga's presets to its `CMakePresets.json`, and with a
  CMakeLists.txt of its own points to `biga docs migrating` instead of `biga run`.
- With MSVC or clang-cl and a compiler cache, debug info goes in the objects
  (`/Z7`, unless `CMAKE_MSVC_DEBUG_INFORMATION_FORMAT` is set): `/Zi`'s
  shared PDB made every compile uncacheable.

Fixed:
- clang-cl with ccache under Ninja: a header edit rebuilt nothing after a
  cache hit (newer CMake's gcc-style depfile, which ccache doesn't replay
  for clang-cl); biga asks for `/showIncludes`, as for cl.
- Editing a dep's PATCH file or `cmake/deps.lock` reconfigures, so a pull
  that changes them builds the new dep sources.
- `_FORTIFY_SOURCE=3` only where the toolchain takes it without a warning,
  else 2: GCC before 12 with glibc 2.34+ (Ubuntu 22.04) warned per file,
  fatal with `--strict`.
- `biga init` makes the repo on `main`, the branch the template's CI runs on,
  whatever git's default.
- The template's `.gitignore` ignores `build/`, `env/`, `venv/` and
  `compile_commands.json` at the root only, not a `projects/env/`. Its
  `.clang-tidy` header filter leaves out `.build/` and `.deps/` of a
  checkout under a dir named `projects/`. Existing projects: copy both from
  the template.
- CPack settings a project sets (`CPACK_SOURCE_GENERATOR`,
  `CPACK_PACKAGE_DIRECTORY`, `CPACK_SOURCE_IGNORE_FILES`) are kept; the
  source package leaves out `build/` at the root only.
- `biga clean --deps` removes git's read-only files (Windows).
- `biga test -j <n>` reaches ctest; `biga run app --foo` says the program's args
  go after `--`.
- `add_test()` under `projects/` reaches ctest: testing is on from the end of
  `biga_post_project()` (top-level project; deps' tests stay out), so a
  `biga_add_legacy` dir keeps its tests. In a `biga_make_*` dir it is warned:
  tests go in `tests/`.
- The linker biga picks links under a path with a space (wild's `-B` dir in
  the build dir, Clang's `--ld-path=`): the flag is quoted.
- The template's CI caches ccache's cache again (`CCACHE_DIR` in the
  workspace): since ccache keeps its own dir, every run was a cold build.
  Existing projects: add `CCACHE_DIR: ${{ github.workspace }}/.cache/ccache`
  to the build job's `env`.

## 0.10.0

Breaking:
- `biga` no longer reads a `.env` file: plain `cmake --preset` never did, so
  the two could load different biga dirs or compilers. Put those settings in
  personal presets (below), or in the environment.
- Compiled deps build with the project's build type (Debug deps in a Debug
  build), as with multi-config generators: no `NDEBUG` mismatch, and the
  debugger steps into them. `-D BIGA_DEPS_BUILD_TYPE=Release` keeps them
  Release; an existing build dir still on the old default follows it, with
  a warning.
- `vendor/` is no longer on every target's include path: it is the target
  `<project>::vendor`, listed by the targets that include it (`DEPS`, or
  `PRIVATE_DEPS` for a lib whose headers don't), as a system include. An
  installed lib with it in `DEPS` stops configure.
- A build with no `CMAKE_BUILD_TYPE` (plain `cmake -B build`) is
  RelWithDebInfo, as the `profile` preset, not Release; as a subproject biga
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
- `BIGA_USE_CCACHE` is gone: `BIGA_COMPILER_CACHE` (below) picks the cache,
  `none` for none; a `BIGA_USE_CCACHE=OFF` still set means `none`, with a
  warning.
- `BIGA_USE_MOLD` is gone: `BIGA_LINKER` (below) picks the linker, `default`
  for the compiler's own.
- ccache's cache is ccache's own (`CCACHE_DIR`, `ccache.conf`), not
  `<project>/.cache/ccache`, and a project's worktrees and clones share it
  (ccache 4.8+): paths under the root are hashed relative to it
  (`base_dir`), and debug info and `__FILE__` name files relative to it
  (`-fdebug-prefix-map`), so debuggers find sources from the worktree
  root. Not with coverage.
- Warnings biga raises at the end of configure (`LEGACY_INCLUDES`, options
  set after `biga_post_project()`) print as one `biga warning:` line, without a
  call stack that only named biga's own files. The `LEGACY_INCLUDES` and
  header-only `Q_OBJECT` warnings print in full on a build dir's first
  configure and when their text changes, then as one line.
- A dep's configure prints only its errors; `BIGA_DEPS_WARNINGS` shows its
  messages and warnings too.
- `biga_pre_project()` and `biga_post_project()` leave only biga's own state in
  the project's scope, named `__biga_*`: their temporaries (`__checks`,
  `__kind`, `__dir`, `__build_type`, ...) are gone, and the state later biga
  calls read is renamed (`__multi_config` is `__biga_multi_config`). Variables
  the project's `cmake/deps.cmake` sets stay. A project that read biga's
  internals breaks. ccache and clang-tidy are no longer found into cache
  entries (`__ccache_found`, `__clang_tidy_found`).
- An option whose default changed (a biga upgrade, or the project's `set()`
  before `biga_post_project()`) is listed in one warning for the build dir,
  naming the biga versions when biga changed: values still on the old default
  follow the new one, values set by `-D` or a biga flag stay. It was a log
  line per followed option and a warning per kept one.

New:
- C++20 modules: module units in a target's tree go in its `CXX_MODULES`
  file set; only targets with modules, or linking a lib that exports them,
  are scanned. An unsupported toolchain, HEADER_ONLY lib, standard below 20
  or module unit at the top of `tests/` stops configure. Installing them
  needs CMake 3.29+ (3.28: a configure warning, and install stops).
- `biga_add_legacy(<dir> [INSTALL] [WRITES_SOURCES])`: a dir of plain CMake
  added as it is, to move a project to biga a target at a time. Its targets
  get biga's toolchain and deps (and `<project>::<name>` aliases), none of its
  warnings, checks or layout; every configure counts them (`Legacy ->`), and
  `biga list` and `biga migrate-check` give the order to convert them in.
  `INSTALL` puts them in the package (configure stops if an interface
  points into the tree); `WRITES_SOURCES` lets that dir's configure write
  into its sources, warned. Top-level projects only.
- Personal presets: `biga user <name>` writes `cmake/presets/users/<name>.json`
  (committed, so your settings follow you to every clone; its presets inherit
  biga's) and this machine's `CMakeUserPresets.json` (ignored by git) that
  includes it. The template has the `cmake/presets/users/` dir.
- `biga` reads `BIGA_DIR` and `BIGA_DEPS_DIR` as the chosen preset's configure sees
  them (its `cacheVariables`, else its `environment`, else the environment),
  so a biga checkout set in a preset is the one `biga` uses too, without
  delegating to another release.
- `BIGA_DEPS_MIRROR` (or `$BIGA_DEPS_MIRROR`): fetch deps from mirrors by URL
  prefix (`https://github.com/=https://git.corp/github/`); the deps dir,
  stamps and `deps.lock` keep the original URLs.
- `biga_find_dependency(<package target> [VERSION] [COMPONENTS] ...)` for
  system, vcpkg and Conan packages: linked by its target's name, found in
  the project's scope, compiler floors, and installed libs that link one
  get its `find_dependency()` in their package config (no
  `biga_setup_export(PACKAGES)` needed). docs/dependencies.md "System
  packages" also shows the vcpkg and Conan user presets.
- docs/dependencies.md "Deps build as your project": what Release deps
  cost under a Debug build (headers that change with `NDEBUG`, stepping
  into a dep), and what sanitizers miss in deps (TSan and MSan reports).
- ASan on MSVC keeps the STL's container annotations (container overflows
  in own code are reported): deps, and whatever links a lib, build with
  them too, instead of annotations being off for everything.
- Installing or packaging a build with a sanitizer on warns: its libs bring
  the sanitizer runtime and flags to whatever links them.
- `biga upgrade` keeps the replaced `cmake/biga/` in `cmake/biga_<old>.bak/`.
- Errors and warnings biga raises at the end of configure, past the project's
  call stack, name the call they are about as `<CMakeLists.txt>:<line>`: a
  `biga_runtime_files(GENERATED)` file nothing writes, two MODULE libs
  building one file, a NO_INSTALL lib installed targets need, an installed
  STATIC lib with `LTO ON`, `LEGACY_INCLUDES`.
- A SHARED or MODULE lib hides its static deps' symbols when made, not at
  the end of configure (ELF); only macOS, which needs each archive, waits
  for the links added after `biga_make_lib`. `biga_runtime_files` after the
  dir's `biga_make_*` is attached to its target right away.
- `.inl`, `.ipp`, `.tpp` and `.tcc` files are a lib's headers: forwarded,
  installed and listed in IDEs (a public header including one used to work
  in the build tree only), not built on their own by `verify_headers`.
- The end of configure warns when a static lib (a dep, or an own STATIC
  lib) is copied into two or more SHARED or MODULE libs, each then with its
  own copy of its globals (registries, singletons), naming the lib and where
  it is copied, nested biga projects' libs included. `DUPLICATE_OK` on its `biga_import_dependency` or
  `biga_make_lib` silences it for libs without state to share (fmt). Existing
  projects may see it; it is a configure message, which
  `BIGA_WARNINGS_AS_ERRORS` (compiler warnings) never fails on.
- biga accepts projects written for the minor before its own (0.9 here), as
  `find_package(biga)` requests and as `biga_pre_project(BIGA_VERSION)`: a 0.10
  parent loads a nested biga project written for 0.9. One written for an
  older biga is logged as `Compat ->`.
- One-file tests, as Cargo's `tests/`: `biga_make_tests(DEPS ...)` in
  `tests/CMakeLists.txt` makes each source file there a test of its own
  (`test_<stem>`), all linking those deps; `tests/common/` is compiled once
  and linked by each. New projects' `tests/CMakeLists.txt` calls it, and
  `biga new <name> --test` writes `tests/test_<name>.cpp` (adding the call
  when missing) instead of a directory; test directories (`biga_make_test`)
  still work.
- `biga_runtime_files(... DESTINATION <subdir>)`: files and dirs go under
  `bin/<subdir>/`, built and installed, instead of `bin/` itself.
- An OS prefix in `DEPS`/`PRIVATE_DEPS` (`windows:winmm`, `linux:`,
  `macos:`, `unix:`) links a dep on that OS only.
- `.rc` files are globbed into exes, SHARED and MODULE libs on Windows.
- `$<COMPILE_ONLY:ns::t>` and `$<LINK_ONLY:ns::t>` in `DEPS` keep biga's
  wrapper of an imported dep (its `INCLUDE_DIR`, `DEFINES`).
- `BIGA_COMPILER_CACHE` (`auto`, `ccache`, `sccache`, `none`): `auto` takes
  sccache when its remote storage is set in the environment (CI, a team
  cache), else the first of ccache and sccache found.
- `BIGA_LINKER` (`auto`, `default`, `wild`, `mold`, `lld`): `auto` takes the
  first of wild, mold and lld that links here, LTO objects included when
  the build uses LTO, else the compiler's own.

Changed:
- `biga` with no command prints its help (it was an argparse error).
- `biga list` reads what the last configure made (`<build>/biga_targets.txt`:
  lib kinds, no target a `return()` skipped); before one, the
  CMakeLists.txt text, and says so.

Fixed:
- clang-tidy and clang-format are found by versioned names too
  (`clang-tidy-18`, as Debian and Ubuntu install them, often without the
  plain one): the compiler's major (Clang) or the pinned one first.
- `biga` in a project on another biga release runs that release's `biga` from
  the checkout its first configure fetched into `.deps/biga-v<version>`, so it
  works offline; `uvx`, which needs the network for a git tag, only without
  one.
- `biga migrate-check`: a source at the same path in both builds (a project
  moved in place) pairs with itself; it was listed as only in the new build.
- A dep's target is only taken from the dep itself: another dep's or the
  project's target of a candidate name (`core` for `box2d::core`) is
  skipped. The import's log line names the target linked, or says
  `(headers only)`, and a dep with CMake but no matching target warns,
  listing its library targets (it used to link nothing, silently).
- A second `biga_import_dependency` of an already configured repo (another of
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
- `-D BIGA_DEPS_DIR=<path>` given without a type no longer counts as the
  project's default for it, which made a nested biga project (or the next
  configure) warn that the default had changed.
- `biga_post_project()` restores `CMAKE_MESSAGE_LOG_LEVEL` as it was before
  `biga_pre_project()`, unset included; it was left at `STATUS`.
- ccache and biga's linker no longer override a project's choice: a compiler
  launcher set by the project, the toolchain, `-D` or the environment
  (`CMAKE_<LANG>_COMPILER_LAUNCHER`: sccache, distcc) is kept, per
  language, and so is a linker (`CMAKE_LINKER_TYPE`, `-fuse-ld=` or
  `--ld-path=` in the flags, `LDFLAGS`).
- A project's first configure no longer fetches biga from its git repo when
  the installed `biga` is that release: `biga init` and the first `biga` command
  that configures copy the `framework/` the command ships into
  `.deps/biga-v<version>`, where plain `cmake --preset` finds it too.

## 0.9.1

From the 0.9.0 field report of the same Qt application.

New:
- `biga_setup_export(NO_PACKAGE)`: an app's install, what runs only: no
  headers, no `find_package` package, no STATIC or HEADER_ONLY libs, and of
  the deps only the SHARED ones.
- Exes get the `<project>::<name>` alias libs have: one name for a build
  step's `COMMAND`/`DEPENDS` and generator expressions, nested too.
- `biga docs [<topic>]`: the docs ship with biga, so they match the installed
  release and read offline (`biga docs migrating`).
- A changed default of a `BIGA_*` option (the project's `set()` before
  `biga_post_project()`, or a new biga's) reaches a build dir still holding the
  old one, logged; a value set by `-D` or a flag stays, warned once. It no
  longer takes `--fresh`.
- `biga migrate-check` leaves out the sources the old build generated (Qt's
  `qrc_*.cpp`, `.rcc/`), and lists files of a common name that match only
  by name (`main.cpp`) apart, instead of pairing them at random. A
  directory whose sources are all on one side is one line
  (`tests/ (13 sources)`).
- Plain `biga_runtime_files` are built with their directory's target, as
  `GENERATED` ones (`biga build --target app` has them).
- Docs: plain system libs in `DEPS` (`${CMAKE_DL_LIBS}`; the rare `-z,undefs`
  opt-out of `--no-undefined`), an SDK's include root, Qt
  (`qt_add_qml_module` without `SOURCES`, `QT_QML_OUTPUT_DIRECTORY`),
  installed binaries differ from built ones (RPATH), `biga_log_*`
  signatures, `verify_headers` ignores the PCH, and in the migration guide:
  a list of the usual code changes, PCH, pinning the old recipe's commit,
  `biga crash` for a silent abort.

Fixed:
- A second plain `biga_runtime_files()` call stopped configure
  (`__biga_runtime_files_0` already exists).

## 0.9.0

From the 0.8.0 field report of the same Qt application.

Breaking:
- `BUILD_SHARED_LIBS` is each dep's own: one dep's `OPTIONS` value, or the
  `ON` its `option()` declares (assimp, SVT-AV1), no longer reaches the
  deps imported after it. A dep that got it from an earlier one now builds
  as its own default: give it `OPTIONS BUILD_SHARED_LIBS=...`.
- A lib that only `NO_INSTALL` targets link (an internal tool's helpers) is
  no longer installed, nor the libs only it links; the configure log lists
  them. `INSTALL` on `biga_make_lib` keeps one (a product lib whose only user
  here is a NO_INSTALL benchmark).

New:
- `biga_make_lib(<name> MODULE)` (`biga new <name> --module`): a plugin loaded at
  run time, which nothing links. Named `<name>`, built next to the exes (or
  in a subdir of their dir) and installed to the same place under `bin/`,
  never exported; its `export.hpp` marks what the loader looks up. On
  macOS, also copied into each `GUI` exe's bundle, `Contents/PlugIns/`.
- `biga init --name <name>`: the project's name, in place of its dir's.
- `biga new <name> --test`: a test in `tests/test_<name>/`, listed in
  `tests/CMakeLists.txt`.
- `biga migrate-check <old compile_commands.json>`: the sources the biga build
  compiles against an old build's, paired across moved directories; lists
  stale copies and sources gone.
- `PCH <headers>` on `biga_make_*`: precompiled headers, used only with
  `BIGA_USE_PCH` (`biga build --pch`, off by default), with the ccache settings
  that let their compiles hit the cache, and left out under clang-tidy.
- `biga_runtime_files` takes directories, copied and installed as a whole.
- `biga_runtime_files(GENERATED <path> OUTPUT_VARIABLE <var>)`: a file a build
  step writes, next to the exes, built with its directory's target and
  installed with them; configure stops if no step writes it.
- A plain `set(BUILD_SHARED_LIBS ...)`, which reaches every dep after it and
  hides their `OPTIONS`, is warned.
- `biga_make_*` set `BIGA_TARGET` to the real target name, for `target_*` and
  Qt's commands: an exe's name is prefixed once the project is nested, so a
  plain name broke as a subproject.
- The template's `.gitignore` no longer ignores `*.so`, `*.dll`, `*.exe`,
  ...: biga builds only into `.build/`, and the globs hid committed binary
  SDKs. Existing projects: drop those lines from their own.
- An empty cache entry a dep creates (assimp's `CMAKE_DEBUG_POSTFIX ""`) is
  removed without a warning.
- Docs: Qt (`qt_standard_project_setup()`, QML modules on biga targets),
  `cmake/deps.cmake`'s scope, tests of a lib's unexported code, what is
  installed (`docs/install.md`), and in the migration guide: install,
  `biga migrate-check`, the warnings that stay until the code is fixed.

Fixed:
- macOS `GUI` exes installed as bundles find biga's shared libs: their RPATH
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
- A shared `biga_import_prebuilt` library's DLL is copied next to each exe and
  shared lib linking it on Windows (any SHARED imported target with a DLL
  location: `$<TARGET_RUNTIME_DLLS>`), and `biga install` installs its runtime
  file, `.so` version symlinks included.
- `biga_runtime_files(<files>...)`: files loaded at run time (Qt's OpenSSL,
  plugins, data) copied next to the exes at build and installed with them.
- `LEGACY_INCLUDES **`: every directory holding one of the lib's headers.
- `biga build` / `biga test` with a configure preset that has no build or test
  preset of its name (a `CMakeUserPresets.json` entry per Qt or compiler)
  use its build dir.
- The configure log shows the output dirs, and whether biga set them.
- Docs: [Migrating a project](docs/migrating.md).
- Deps compile without warnings (`-w`, `/w`), so the build log shows only
  the project's; `BIGA_DEPS_WARNINGS=ON` shows them.

Fixed:
- A project's plain `set()` of a `BIGA_*` option before `biga_post_project()`
  (`set(BIGA_WARNINGS baseline)`) is its default: it no longer hides `-D` and
  `biga build`'s flags (`--warnings strict`), which went silently unused.
  One set after `biga_post_project()`, too late, is warned.
- Deps no longer pick their own LTO: biga sets `CMAKE_INTERPROCEDURAL_OPTIMIZATION`
  `OFF` for them (and for targets other code makes in your dirs), so a dep
  turning LTO on only when it's undefined (SVT-AV1) doesn't, and STATIC deps
  aren't LTO archives. Own targets still set it per target.
- A `CMakeLists.txt` under an `EXCLUDE`d directory of a target no longer
  stops configure as a nested target.

## 0.7.0

From the follow-up field report of the same Qt application.

Breaking:
- LTO is set on or off on each target `biga_make_*` makes, no longer through
  the `CMAKE_INTERPROCEDURAL_OPTIMIZATION_*` directory variables: targets
  made by others (Qt's `BIG_RESOURCES` objects, which LTO broke even with
  `NO_LTO` on the exe) get none, and setting those variables after
  `biga_post_project()` no longer turns LTO off (configure warns): use
  `BIGA_USE_LTO` / `biga build --no-lto`, or `NO_LTO`.
- `biga init --force` (or answering yes) in a dir that isn't empty keeps the
  dir's own files where the template has one of the same name, and lists
  them, instead of replacing them (a project's `.gitignore`). `cmake/biga/`
  is biga's: replaced, unless it's from a newer biga.

New:
- `NO_INSTALL` on `biga_make_exe`/`biga_make_lib`: built, but out of
  `biga install` / `biga package` (internal tools). An installed target needing
  one stops configure.
- `biga build -k` (`--keep-going`, Ninja and Makefiles; also on `run`,
  `test`, `install`, `package`); args after `--` go to the build tool for
  `biga build` (other generators' keep-going flag), to ctest for `biga test`
  (`--output-junit`).
- `BIGA_DEP_SOURCE_DIR` in `.cmake` `PATCH` scripts: the dep's checkout,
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
  indexed them all), a dep that is itself a biga project included.
- `biga_import_dependency` names the argument it misses.
- A SHARED or STATIC lib without headers no longer fails configure.

## 0.6.0

From a field report of migrating a large Qt application to biga.

Breaking:
- On Linux, a SHARED lib calling a symbol nothing it links exports (hidden
  in another lib, a missing `DEPS` entry) now fails its own link, naming
  the symbol, instead of the first program loading it (`--no-undefined`,
  not with sanitizers or coverage: their runtimes come with the exe).
  macOS and Windows already failed there. Code without export macros:
  `set(CMAKE_CXX_VISIBILITY_PRESET default)` after `biga_post_project()`.
- A dep's CMake can't change the project's targets any more: cache entries
  it changes are restored after it (libwebm's `CACHE FORCE` of
  `CMAKE_CXX_FLAGS` gave every target `-std=c++11`), new `CMAKE_*` ones own
  targets would read (`CMAKE_CXX_STANDARD`, `CMAKE_DEBUG_POSTFIX`, ...)
  removed, with a warning naming the dep. Its own targets build without
  them too.
- `biga init` makes a `-` in the dir's name a `_` in the project's
  (`poet-using-biga`: `project(poet_using_biga)`, targets `poet_using_biga_*`).

New:
- `EXCLUDE <globs>` on `biga_make_*`: files left out of the target (another
  platform's sources, code kept but not built); a dir leaves out its tree.
- `biga_import_prebuilt(<ns>::<name> DIR <dir> [LIB <file>] [DLL <file>]
  [OPTIONAL] ...)`: a target for a binary-only library. Not installed, and
  its DLL isn't copied next to exes yet.
- `LEGACY_INCLUDES [<subdirs>]` on `biga_make_lib`, for code being migrated:
  its headers also as `"<lib>/<path>"` and `"<path>"`, still only for
  targets linking it; configure warns until it's dropped.
- `PATCH` takes several files, applied in order (a diff, then a script).
- `biga_dep_source_dir(<ns>::<target> <var>)`: a dep's checkout, for its
  internal headers, without knowing biga's naming of `.deps/`.
- `GUI` on `biga_make_exe`: a Windows GUI-subsystem exe keeping `main()`,
  a macOS `.app` bundle (`biga run` and `biga install` handle it).
- `NO_LTO` on `biga_make_*`, and `biga build --no-lto` (`BIGA_USE_LTO`).
- `BIGA_GENERATED_DIR`: where generated headers go; every own target
  includes it.
- `BIGA_WARNINGS` (`biga build --warnings baseline|strict`): `baseline` keeps
  only `-Wall -Wextra -Wpedantic` (`/W4`), for code being brought up to
  biga's set.

Fixed:
- A lib's headers are among its sources, as an exe's already were: Qt's
  AUTOMOC sees them, IDEs list them.
- A header-only dep linking nothing, used by an installed lib's headers,
  no longer fails generate when its own install rules are off ("not in
  any export set"): biga installs its headers itself, as with
  `INSTALL_HEADERS`, and carries its compile requirements.
- `biga_setup_export()` in a project of exes only (an app) makes install
  rules (`biga install`, `biga package`) but no `find_package` package.
- Output dirs: a project setting only `CMAKE_RUNTIME_OUTPUT_DIRECTORY` got
  no library and archive dirs from biga; each is now set unless set already.

## 0.5.2

- `biga self update` installs the latest GitHub Release, which CI publishes
  only once every job passed, instead of the highest tag (pushed before
  CI runs). A repo outside GitHub still gets its highest tag; a version
  given by name installs that tag.

## 0.5.1

- **New** `biga set-remote <url>`: sets the project repo's `origin` (added, or
  its URL replaced); refused when the project is inside another repo.
- An unknown command names the closest one (`biga initi`: did you mean
  `biga init`?) instead of listing them all.

## 0.5.0

`biga`, a command installed once (`install.sh` / `install.ps1`, through uv),
replaces the template's `justfile`: the same commands on every platform,
with flags (`biga build --release --asan`). biga's parts of the template move
to `cmake/biga/`, which `biga upgrade` replaces with the installed biga's, so biga
upgrades bring their presets and loader fixes along. To move a 0.4 project (one
time; later, `biga upgrade` does it):
1. install `biga` (README);
2. copy the 0.5.0 template's `cmake/biga/` into `cmake/`, and delete
   `cmake/biga.cmake`;
3. in `CMakeLists.txt`, `include(cmake/biga.cmake)` becomes
   `include(cmake/biga/biga.cmake)`;
4. replace `CMakePresets.json` with the template's, then add back presets of
   your own below its `include`;
5. delete `justfile` (or keep recipes of your own in it).

- **New** `biga`: `init [<name>]` (was `new.sh` / `new.ps1`), `new <name>
  [--lib|--static|--header]` (was `add_exe` / `add_lib`), `list`, `config`,
  `build`, `run <name> [-- <args>]`, `test`, `coverage`, `install`,
  `package`, `clean [--deps|--all]`, `format [--check]`, `crash <name>
  [--debug|--dumps on|off]`, `upgrade`, `self update`. Checks are flags (`--asan`,
  `--no-asan`; was `asan=true`), presets too (`--release`, `--profile`,
  `--preset <name>`; was `preset=`), and `-j` takes a count or a percent
  (was `cores_percent`). `biga -h` and `biga <command> -h` list them. In a
  project on another biga release (another major, or minor in 0.x) it runs
  that release's through `uvx`.
- **New** `biga upgrade`: replaces `cmake/biga/` with the installed biga's
  release; prints the CHANGELOG sections in between and lists your template
  files the release has otherwise. `biga self update [<version>]` installs
  the latest biga release first, or the given one.
- `biga init` and `biga upgrade` copy the template shipped inside `biga`: no
  download. The release's `new.cmake`, `new.sh` and `new.ps1` are gone:
  `install.sh` / `install.ps1` install `biga`, then `biga init` makes projects.
  Without `biga`, copy `template/` and rename `myproj` in its
  `CMakeLists.txt`.
- A new lib's header is clang-formatted (`namespace <name> {}`), so
  `biga format --check` passes on it.

## 0.4.0

Template `justfile` review before 1.0; copy the new `justfile` into your
project:
- **Renamed** the check `stl_checks` to `stl_assertions`, after its option
  `BIGA_ENABLE_STL_ASSERTIONS`.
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
- **Renamed** `SUBDIR` of `biga_import_dependency` to `INCLUDE_DIR`: it is the
  dep's include dir, not a dir for `add_subdirectory`.
- **Renamed** `DEPS` of `biga_setup_export` to `PACKAGES`: it takes
  `find_package` names, not targets as `DEPS` does in `biga_make_*`.
- **Renamed** `BIGA_FORCE_ERRORS` to `BIGA_WARNINGS_AS_ERRORS` (`just
  strict=true` is unchanged). The old name is ignored: CMake lists it as an
  unused variable.
- **Stricter calls**: an unknown argument to `biga_make_*`,
  `biga_import_dependency`, `biga_setup_export` or `biga_pre_project` stops
  configure, naming it. `biga_make_*` took extra arguments as source files, so
  a mistyped keyword failed later as a missing file; extra sources are gone
  (a target is its directory). `biga_import_dependency` takes one source:
  `REPOSITORY`, `GITHUB`, `GITLAB` or `BITBUCKET`.
- **Prefixed lib headers**: a lib's headers are included as
  `"<project>/<lib>/<path>"` (`"myproj/util/geo/vec.hpp"`), in the build as
  when installed, so same-named headers of two libs or projects no longer
  shadow each other. The directory layout doesn't change: biga forwards the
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

- **Stability**: [Project](docs/project.md#stability) lists what biga keeps
  working across releases of a major from 1.0 on; anything else is
  internal.
- **Declared biga version**: `biga_pre_project(BIGA_VERSION x.y)` names the biga a
  project was written for, and is required. biga refuses a project written
  for a newer biga; later releases will gate behaviour changes on it, so a
  project keeps the behaviour it was written for until it raises it. To
  upgrade, add `BIGA_VERSION 0.2` to the call.
- **Lock file format**: `cmake/deps.lock` gains a `format 1` line, written
  at the next configure. A biga refuses a lock of a newer format instead of
  misreading it.
- **Renamed**: the API starts with `biga_`, so it can't clash with another
  project's functions: `biga_pre_project`, `biga_post_project`, `biga_make_exe`,
  `biga_make_lib`, `biga_make_test`, `biga_setup_testing`, `biga_setup_export`,
  `biga_import_dependency` and `biga_log_*`. To upgrade, add `biga_` to these calls
  in `CMakeLists.txt`, `cmake/deps.cmake` and each `projects/` and `tests/`
  dir.
- **Renamed**: internal functions start with `__biga_`, so they can't clash
  with a parent project's. That includes `setup_warnings`,
  `setup_sanitizers`, `setup_hardening`, `setup_coverage` (`make_*` calls
  them), `newest`, `log_level_to_notice` and `log_level_restore`, which had
  public-looking names.

## 0.1.7

- **Coverage**: `just coverage` runs the tests in its own Debug build dir
  (`.build/coverage/`) and reports which lines of the exes and libs they
  ran: a summary and an HTML report. Each compiler gets its own tool:
  llvm-cov for Clang (also Apple's and clang-cl), gcovr for GCC,
  OpenCppCoverage for MSVC. Plain CMake: `BIGA_ENABLE_COVERAGE` and the
  `coverage` target.
- **Fix**: on macOS (AppleClang, arm64), warnings as errors failed every
  build on `-fstack-clash-protection`, which Clang ignores there: hardening
  flags are now probed as errors.

## 0.1.6

- **clang-tidy**: `just tidy=true build` (`BIGA_USE_CLANG_TIDY`) runs it on
  own targets while building, with the template's new `.clang-tidy`; with
  `strict=true` its findings are errors; `CLANG_TIDY` (env) picks the
  binary. The template's CI runs it in the Clang build.
- The template's `just` loads a `.env` next to the justfile, if any
  (`BIGA_DIR`, `CC`, ...); git ignores it.
- The template's CI uses `actions/checkout@v7` and `actions/cache@v6`
  (Node 24; GitHub deprecated Node 20).

## 0.1.5

- **Hardening**, on by default for own targets: stack protector, stack
  clash protection, CET / branch protection, relro/now, `_FORTIFY_SOURCE=3`
  in optimized builds, and standard library assertions in Debug. A memory
  bug now aborts with a message instead of corrupting memory. Off with
  `just hardening=false` (`BIGA_ENABLE_HARDENING`); STL assertions in every
  config with `just stl_checks=true` (`BIGA_ENABLE_STL_ASSERTIONS`).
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
  `-D BIGA_ENABLE_ASAN=ON` etc. with plain CMake. They stay in the build dir
  until set again, and the configure log shows them. The `*-asan`,
  `*-sanitizers`, `*-strict`, ... presets are gone, and every preset builds
  into `.build/<preset>/`.
- **Sanitizers**: TSan, MSan (Clang) and LSan (`BIGA_ENABLE_TSAN`,
  `BIGA_ENABLE_MSAN`, `BIGA_ENABLE_LSAN`; `just tsan=true` ...). Combinations
  the compilers reject fail at configure.
- **Renamed** `BIGA_FORCE_ERROR` to `BIGA_FORCE_ERRORS`; the old name is
  ignored.
- **Presets** have a display name and a description for IDEs.
- The template's `.gitignore` ignores `CMakeUserPresets.json`.
- **biga's tests**: 4 builds per compiler instead of about 14, each
  combining several checks and named after them (`libs_release_lto_asan`,
  `libs_multi_config`, `nested_biga_tsan_lock`, `template_example_project`).
  The new-project test now also builds. Dropped: the plain CMake parent and
  the Debug install. CI lowers ASLR entropy so TSan can start.

## 0.1.3

- **Fix**: `just` (the project list) failed in a project without tests.
- **Fix**: `just test` / `ctest --preset` failed in a project without tests;
  the test presets no longer set `noTestsAction` to `error`.

## 0.1.2

- **New project**: `curl -fsSL https://github.com/byBretema/biga/releases/latest/download/new.sh | sh`
  (or `irm …/new.ps1 | iex` on Windows) turns the current dir into a git repo
  made from the latest release's template, named after the dir. They check
  for CMake and git, ask before using a dir that isn't empty, and run
  `new.cmake` (`NAME`, `FORCE`, `BIGA_GIT_TAG`).
- **Releases**: a green `v*` tag becomes a GitHub Release, with its
  CHANGELOG section and `new.cmake`, `new.sh`, `new.ps1` pinned to it.

## 0.1.1

- **Lock file**: configure writes `cmake/deps.lock`, the commit each dep's
  URL and `TAG` resolved to, and fetches that commit while they match
  (`BIGA_DEPS_LOCK`). Deps are re-fetched once, as their stamps now also hold
  the commit.
- **Fix**: the "save your local changes as a patch" hint pointed into biga's
  own dir; it now names the project's `cmake/patches/<ns>.patch`.
- **Sanitizers**: support is probed at configure, so a toolchain without the
  sanitizer runtimes (MinGW GCC, for one) fails there with a clear message.
- **mold**: used for ELF targets only; skipped for Windows (MinGW included)
  and macOS.

## 0.1.0

First release.

- **Layout**: `framework/` (biga itself), `template/` (the skeleton a project
  starts from), `tests/` (fixtures CI builds biga in).
- **Loading biga**: the template's `cmake/biga.cmake` uses `BIGA_DIR`, else an
  installed biga, else fetches `BIGA_GIT_TAG` (default `v0.1.0`) once into the
  deps dir. A biga project nested in another reuses the parent's biga and checks
  its version.
- **Targets**: one per `projects/<name>/` dir, sources globbed.
  `make_exe`, `make_lib(SHARED|STATIC|HEADER_ONLY)`, `make_test`, each linking
  only its own `DEPS` (libs also `PRIVATE_DEPS`). Libs are
  `<project>::<name>`; compiled libs export what `<NAME>_API` marks.
- **Dependencies**: `import_dependency()` in `cmake/deps.cmake`: shallow git
  fetch of a tag or commit, optional patch, `OPTIONS`, `DEFINES`, per-dep
  build type and compiler floors. Sources are shared across build dirs and
  re-fetched only when URL, tag or patch change; local edits block a re-fetch.
- **Defaults**: C++23 (`BIGA_CXX_STANDARD`), strict warnings for own targets
  only (`BIGA_EXTRA_WARNINGS`), hidden visibility, PIC, LTO in Release and
  RelWithDebInfo (not for STATIC libs), ccache, mold,
  `compile_commands.json` at the project root.
- **Presets**: `debug`, `profile`, `release`, each with `-asan`, `-ubsan`,
  `-sanitizers` and `-strict` (warnings as errors) variants.
- **Install and package**: `setup_export()` installs targets with a
  `find_package` config, plus only the deps installed targets need, through
  the deps' own install rules. CPack archives; relocatable RPATH.
- **As a subproject**: under any CMake project or another biga project, with
  shared deps and prefixed exe names.
- **Tooling**: `just` recipes over plain CMake (build, test, run, install,
  package, format, add_exe, add_lib); clang-format with a pinned version.
- **Generators**: Ninja (presets), Ninja Multi-Config and Unix Makefiles.
