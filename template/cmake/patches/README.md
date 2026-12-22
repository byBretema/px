# Dependency patches

Local modifications to third-party dependencies fetched by `px_import_dependency()`
(`cmake/deps.cmake`), hooked up with the `PATCH` argument: one file, or
several applied in order (e.g. a diff, then a script adding generated files):

```cmake
px_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt
  TAG         11.1.4
  INCLUDE_DIR include
  PATCH       ${CMAKE_CURRENT_LIST_DIR}/patches/fmt.patch
)
```

## Formats

- `<name>.patch` / `<name>.diff`: a git diff, applied with `git apply` at the
  root of the dependency's checkout. Preferred for source changes.
- `<name>.cmake`: a CMake script, `include()`d in a function scope of its
  own (its variables don't reach px or the next script) with `${PX_DEP_SOURCE_DIR}`
  pointing at the checkout (use it: relative paths resolve against your
  project, not the dep). It is a temporary dir, renamed once the patches
  ran: files a script writes must not embed it (in a generated
  `CMakeLists.txt`, use paths relative to it, or `${CMAKE_CURRENT_SOURCE_DIR}`). Use it for changes a diff expresses badly, such as
  generated or appended content, or a whole `CMakeLists.txt` for a dep
  without one.

## Lifecycle

- A patch runs once, right after a fresh fetch of the dependency into
  `.deps/<fetch_id>-src`, never on cached sources.
- Each patch file's SHA1 is part of the dependency's stamp
  (`.deps/<fetch_id>.stamp`), so editing one re-fetches and re-patches on the
  next configure. Files a `.cmake` script reads aren't, so embed their
  content in the script.
- The fetched upstream commit is tagged `px-base`; the patch result is committed
  on top of it, so a patched checkout counts as clean.
- A failing patch stops configure and leaves the previous source untouched.

## Turning local edits into a patch

Edit the checkout in `.deps/<fetch_id>-src` directly, then capture the full
diff from upstream (it includes the patches already applied, so it replaces them):

```sh
git -C .deps/<fetch_id>-src add -A
git -C .deps/<fetch_id>-src diff --cached --binary px-base > cmake/patches/<name>.patch
```

For a dependency with submodules, stage inside them too and diff the working
tree (the patch then holds their changes, applied after they're fetched):

```sh
git -C .deps/<fetch_id>-src add -A
git -C .deps/<fetch_id>-src submodule foreach --recursive git add -A
git -C .deps/<fetch_id>-src diff --binary --submodule=diff px-base > cmake/patches/<name>.patch
```

Point the dependency's `PATCH` at the new file alone (dropping the previous ones) and
reconfigure. Configure prints these same commands when a re-fetch would
otherwise discard local edits.

Both formats are exercised by the px repo's `tests/fixtures/libs_with_deps`.
