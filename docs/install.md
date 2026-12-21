# Install and package

```sh
px install --release      # into .install/release/
px package --release      # .tar.gz (.zip on Windows) in .build/release/packages/
```

The install tree has your exes, libraries, public headers and, when there
are libraries, a CMake package (an app of exes only gets none). It also
contains the dependencies your installed libraries expose, built with
the same patches and options as in your build, and nothing else. Another
project then uses it with:

```cmake
find_package(myproj REQUIRED)    # with CMAKE_PREFIX_PATH pointing at the install tree
target_link_libraries(app PRIVATE myproj::util)
```

- See [What is installed](#what-is-installed) for `NO_INSTALL`, `INSTALL`
  and the libs left out on their own.
- The package finds its bundled deps first, so an older copy elsewhere on the
  consumer's path isn't picked by mistake.
- If the consumer has already loaded another version of a compiled dep (such
  as fmt), configure stops with an error naming both versions, instead of a
  link failure later.
- System packages found with `px_find_dependency()` that your installed
  libraries link are looked for again on the consumer's side (their
  `find_dependency()` is in the package config). Others (a plain
  `find_package()`): `px_setup_export(PACKAGES Qt6 ...)`.
- A dependency without usable install rules fails at generate with "requires
  target ... that is not in any export set". The fixes are listed in the
  `px_import_dependency` docs in `framework/utils/importer.cmake`: turn its install
  option on in `OPTIONS`, or keep it in `PRIVATE_DEPS` of a SHARED lib.
  Header-only deps don't hit this: px installs their headers itself.
- A build with a sanitizer on (`--asan`, ...) installs and packages, with a
  warning: its libs bring the sanitizer runtime and link flags to whatever
  links them, which suits testing a consumer, not shipping. Ship a build
  without them.

`find_package(myproj 1.2)` accepts 1.2 and later of the same major
(`SameMajorVersion`); `px_setup_export(COMPATIBILITY <mode>)` picks
CMake's `AnyNewerVersion`, `SameMinorVersion` or `ExactVersion` instead.

Installed executables find px shared libraries next to them
(`$ORIGIN/../lib`), so the tree can be moved anywhere. A macOS `GUI` exe's
binary sits deeper, in `<app>.app/Contents/MacOS/`, and its RPATH reaches
the same `lib/`. The install writes that RPATH into each binary it copies,
so an installed exe or lib is not byte for byte the built one: sign or hash
binaries after `px install`, not at build.

## Apps: no package

`px_setup_export(NO_PACKAGE)` is for an app whose libs serve only it: the
install holds what runs (exes, `MODULE`s, SHARED libs, runtime files, the
SHARED deps), and no headers, no `find_package` package, no STATIC or
HEADER_ONLY libs (they are inside what links them). The configure log
lists the libs it leaves out. SHARED deps still install through their own
rules, which may add their headers. An app of exes only gets no package
anyway, without it.

## What is installed

Every exe and lib of `projects/` is, but:

- `NO_INSTALL` (exes, libs) keeps a target out: internal tools, a licence
  generator, a benchmark. An installed target needing one (linking a
  NO_INSTALL SHARED lib, or one in its interface) stops configure, naming
  it.
- A lib that only NO_INSTALL targets link is left out too: it ships
  nothing anyone installed uses. The configure log lists it:
  `Not installed (only NO_INSTALL targets link them: INSTALL keeps one) ->
  myproj_crypto_utils`. This repeats down the links: a lib only that lib
  links goes as well. Tests don't count as links.
- `INSTALL` (libs) keeps a lib in all the same: a product lib whose only
  user in this project is a NO_INSTALL tool or benchmark, but which is
  meant for other projects' `find_package`.

So, for a lib:

| Linked by | Installed |
|---|---|
| nothing, or only tests | yes: a library project's libs are its product |
| any installed exe or lib, directly or through other libs | yes |
| only NO_INSTALL targets (or libs left out by this rule) | no, unless `INSTALL` |
| (it is `NO_INSTALL`) | no |

`MODULE` libs follow the exes: nothing links them, so only `NO_INSTALL`
keeps one out. A project whose libs are all left out gets no
`find_package` package, as an app of exes only. With `NO_PACKAGE`, STATIC
and HEADER_ONLY libs are left out as well: [Apps](#apps-no-package).

```cmake
px_make_exe(keygen NO_INSTALL DEPS myproj::crypto)  # internal tool
px_make_lib(crypto STATIC)                          # only keygen links it: not installed
px_make_lib(codec SHARED INSTALL)                   # only a NO_INSTALL benchmark links it: kept
```

