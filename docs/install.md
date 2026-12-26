# Install and package

How to install what you built, make an archive of it, and use your libraries from
another CMake project.

```sh
px install --release      # into .install/release/
px package --release      # .tar.gz (.zip on Windows) in .build/release/packages/
```

The install tree has your executables, your libraries and their public headers.
It also has the dependencies your installed libraries expose, built with the same
patches and options as in your build. If there are libraries, it includes a CMake
package.

## Using it from another project

```cmake
find_package(myproj REQUIRED)    # with CMAKE_PREFIX_PATH pointing at the install tree
target_link_libraries(app PRIVATE myproj::util)
```

`find_package(myproj 1.2)` accepts 1.2 and later versions of the same major. To
change that rule:

```cmake
px_setup_export(COMPATIBILITY SameMinorVersion)
```

It takes CMake's modes: `SameMajorVersion` (the default), `SameMinorVersion`,
`AnyNewerVersion` and `ExactVersion`.

## What is installed

Every executable and library in `projects/`, with two exceptions:

- Targets marked `NO_INSTALL`: internal tools, benchmarks.
- Libraries that only `NO_INSTALL` targets link. Nothing installed uses them, so
  they are left out too. `INSTALL` keeps one.

```cmake
px_make_exe(keygen NO_INSTALL DEPS myproj::crypto)  # internal tool
px_make_lib(crypto STATIC)                          # only keygen links it: not installed
px_make_lib(codec SHARED INSTALL)                   # only a NO_INSTALL benchmark links it: kept
```

For a library:

| Linked by | Installed |
|---|---|
| Nothing, or only tests | Yes: it is what the project ships. |
| An installed executable or library, directly or through others | Yes |
| Only `NO_INSTALL` targets, or libraries left out by this rule | No, unless `INSTALL` |

`MODULE` libraries are installed unless they are `NO_INSTALL`.

The `Export` section of the configure log lists what is installed and what isn't,
and why. Configure stops if an installed target needs a `NO_INSTALL` one.

## Runtime and development files

A plain install has everything. Each file is also in one of two CMake install
components, to install or package them apart:

| Component | |
|---|---|
| `Runtime` | What runs: executables, SHARED and `MODULE` libraries, [runtime files](dependencies.md#files-loaded-at-run-time). |
| `Development` | What building against your libraries needs too: headers, static and import libraries, the `libmyproj_util.so` link, the CMake package. |

```sh
cmake --install .build/release --component Runtime --prefix <dir>
```

One package each (`myproj-runtime` and `myproj-development`), before
`px_setup_export()`:

```cmake
set(CPACK_GENERATOR DEB)
set(CPACK_PACKAGE_CONTACT "me@example.com")   # DEB requires it
set(CPACK_DEB_COMPONENT_INSTALL ON)   # CPACK_RPM_..., CPACK_ARCHIVE_... for others
```

The `Development` DEB then depends on the `Runtime` one.

A dependency goes whole into one: `Runtime`, headers included, if your targets load
a SHARED library of it, else `Development`. Your own `install()` calls need their
`COMPONENT`, or they go in a third one, `Unspecified`.

## Apps: no package

An app whose libraries are only for itself doesn't need to ship headers or a CMake
package:

```cmake
px_setup_export(NO_PACKAGE)
```

The install then has only what runs: executables, `MODULE` and SHARED libraries,
[runtime files](dependencies.md#files-loaded-at-run-time) and SHARED dependencies.
A SHARED dependency installs through its own rules, which may add its headers.

A project with only executables gets no package even without `NO_PACKAGE`.

## Dependencies in the package

- A dependency is installed with its own rules, without its man pages.
- The package finds the dependencies it bundles before others on the system.
- If the consumer already loaded another version of a compiled dependency,
  configure stops and names both versions.
- Packages found with [`px_find_dependency()`](dependencies.md#system-packages)
  aren't bundled. The package looks for them again on the consumer's machine.
- For packages you found with a plain `find_package()`, say so:
  `px_setup_export(PACKAGES Qt6)`.

### "requires target ... that is not in any export set"

CMake prints this when a dependency of an installed library has no install rules.
Many libraries turn them off when they are built inside another project. To fix it,
do one of these:

- Turn the rules on with the dependency's own switch, for example
  `OPTIONS FMT_INSTALL=ON`. `px link` finds it and adds it for you, when it is what
  puts the dependency in `DEPS`.
- Move the dependency to `PRIVATE_DEPS` of a SHARED library, so consumers don't
  need it.

Header-only dependencies don't have this problem: px installs their headers itself.

## Moving, signing and sanitizers

- The install tree can be moved: executables find the shared libraries by relative
  path.
- Installing changes that path inside each binary, so installed files differ from
  the built ones. Sign or hash them after `px install`, not after the build.
- Don't ship a build with a sanitizer on. It installs, with a warning, but its
  libraries bring the sanitizer to whatever links them. That is useful only to
  test a consumer.

## Changing the archive

`CPACK_*` variables work as usual. Set them before `px_setup_export()`:

```cmake
set(CPACK_GENERATOR ZIP)
```
