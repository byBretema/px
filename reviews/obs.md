# Review: OBS Studio moved to biga

biga 0.20.0 (not released yet), OBS `5c7e065` (33.1.0). Linux only: GCC 13, Qt 6.8, FFmpeg 8.
The migrated code is in the private repository `biga-migrations`, `obs/`.

OBS Studio is the program to record and stream video. It was chosen for its plugins: a library in C, a Qt program, and 27
plugins built on this Linux, which libobs looks for by path and loads when it starts. Others write plugins for it too, against its installed
headers. All its dependencies are the system's, and it has two scripting languages made with SWIG.

**Result**: it starts, loads the same 25 plugins, writes the same log, and records: an empty scene gives the same 12.8 MB
file, byte by byte, as in the original build. The same files are installed, except those of the CMake package. A plugin of someone
else builds against it without changes. No bug of biga stopped the migration, and none of these findings is high. 1, 3, 4, 5, 7, 8 and 9 are fixed in biga 0.20.0; 6 stays as it is. 5 only for
packages declared `OPTIONAL`: most of the long forms here are of what an option of OBS turns off, which `deps.cmake` then doesn't name.

The CMake code went from 8,185 lines to 2,928, without the files only for macOS and the `Find` modules, which are OBS's in both.

## Findings

### Medium

1. **biga hides the symbols of C++, but not those of C.** It sets `CMAKE_CXX_VISIBILITY_PRESET` and not `CMAKE_C_VISIBILITY_PRESET`.
   Nothing warns. libobs exported 2,003 symbols in place of 1,753, and a plugin, `obs-outputs`, 165 in place of 8. Plugins of one
   program with the same function name can then call each other's. Here it is one line in the project. It is the first project
   here with large libraries in C.
2. **A plugin can only go in `bin/`.** OBS looks for them in `lib/obs-modules/core/`, and for their data in `share/obs/`, as most
   Linux programs do. `biga_make_lib(... MODULE)` installs in `bin/` or below, and `biga_runtime_files` too. So each plugin
   has `NO_INSTALL`, and a macro of the project (`cmake/obs_module.cmake`) does the rest: output directory, install rule, RPATH, and the
   data's copy. Two things follow: a library that only plugins link isn't installed, as biga sees no use for it (the log says it, and
   `INSTALL` solves it), and plugins are left out of `biga`'s own checks of what is installed.
3. **A library loaded by its name is found when installed, and not in the build directory.** libobs opens `libobs-opengl.so.30`
   with `dlopen`. biga's RPATH for installed files has `$ORIGIN`, and the one of the build directory only has what is linked. OBS
   started with "Graphics module not found". One property (`BUILD_RPATH "$ORIGIN"`) solves it.
4. **`baseline` warnings have `-Wpedantic`, for C too.** 3,756 of the 3,873 warnings of the first build were that one: macros written in
   GNU C, which OBS uses on purpose, and GCC and Clang take. CMake lets C use them by default, and so does biga. Turning it off is
   one item in `BIGA_EXTRA_WARNINGS`; `add_compile_options(-Wno-pedantic)` does nothing, as biga's flags go after.

### Low

5. **Optional dependencies make long lists.** `biga_find_dependency(... OPTIONAL)` leaves no target if the library isn't there, and then
   each `DEPS` needs `$<TARGET_NAME_IF_EXISTS:Wayland::Client>`. There are 37 of them here, in 16 files. The guide only
   shows `if(TARGET ...)`.
6. **The same list for Linux and BSD is written twice.** `ONLY_UNIX` has macOS too. 8 targets here have the same files in `ONLY_LINUX` and
   `ONLY_BSD`.
7. **`biga migrate-check` says that the C standard changed, and it didn't.** The old build gives `-std=gnu17`, and the new one nothing,
   because 17 is already GCC 13's default and CMake leaves it out.
8. **A generated header without the library's name in its path is taken for any library's.** `obsconfig.h` is libobs's, and plugins
   include it as `<obsconfig.h>`, so it is straight in `${BIGA_GENERATED_DIR}`. The log says that it is installed with three libraries. And
   `verify_headers` says that it is of `OBS::caption`, a private dependency, and to run `biga link OBS::caption libobs`: a wrong advice.
   The build works.
9. **`verify_headers` fails for an `#include` that is only for Windows.** `util/threading.h` has `#include "threading-windows.h"` in its
   `#ifdef _WIN32`, and here that one is in `PRIVATE_HEADERS`, as OBS doesn't install it on Linux. For a header of a private
   dependency, biga says "maybe" when it is in an `#if`. For one of `PRIVATE_HEADERS`, it stops.

### Out of biga's reach

- **Includes**: libraries' headers are now `"OBS/<library>/<file>"`. 174 files changed, with a script. libobs, the frontend's API and the
  websocket's keep theirs (`<obs-module.h>`), with `INCLUDE_PREFIX .`: plugins of others use them.
- **SWIG**: no keyword for it. Two targets with about 30 lines each of plain CMake: a command, and `target_sources`. biga takes a library whose only
  source is generated.
- **Sources in an `INTERFACE` library**, compiled again in each program that links it: a `STATIC` library here. For Steinberg's VST3, whose target does
  that too, it is a `PRIVATE_DEPS` of the only library that compiles it.
- **32-bit helpers on Windows**: OBS configures itself again for the other processor. Kept as it was, in `cmake/windows/`.
- **Not carried**: the list of features at the end of configure, and the macOS build number.
- One line of OBS changed, in both builds: a `QString::arg()` that Qt 6.8 doesn't have.

## What went well

- **Linking with `--no-undefined` found three targets of OBS that don't link all they use**: libobs uses GLib and GObject,
  libobs-opengl Xlib, and the screen capture `libX11-xcb`. They work because something else loaded those first.
- **`verify_headers` found** that who uses obs-frontend-api needs libobs too, which OBS's CMake doesn't say, a typo in `dvtcc.h` (`#defing`),
  and 16 headers that only compile after another one.
- Forms, `moc` and the `.qrc` file needed nothing. The program's list of 394 files, written in 24, is now the directory, and what each option leaves out.
- OBS's 36 `Find` modules work with `biga_find_dependency` as they are.
- OBS runs from the build directory. The original needs a second copy of everything, `rundir/`.
- `biga_setup_export()` makes one package. `find_package(libobs)`, and pkg-config's `libobs.pc`, are a few lines in the project.

## Checked

| | OBS's CMake | biga |
|---|---|---|
| Sources compiled | 581 | the same |
| Installed files | 2,018 | the same, except the CMake package's |
| Symbols of libobs, libobs-opengl, obs-frontend-api, obs-scripting | | the same |
| Starts in a virtual screen, and its log | 25 of 27 plugins; `decklink` and `obs-nvenc` need their cards' libraries | the same lines |
| `obs --startrecording`, x264 | 12.8 MB | the same bytes |
| A plugin with `find_package(libobs)`, `obs-frontend-api`, `obs-websocket-api`, each alone | builds | builds; also gives the targets of the whole package |
| The same, asking for version 30 | refused | the same. My first version took it: a mistake of the migration, fixed |
| `pkg-config libobs obs-frontend-api` | | the same flags |
| `obs-x264-test` | passes | passes |
| The 4 test programs of libobs, with cmocka | not tried | pass |
| `verify_headers` | | 16 of OBS's headers need others before them: 5 of its shared libraries, as said above, and 11 of libobs, seen once biga had findings 8 and 9 fixed |
| Configure, from nothing | 6.2 s | 6.5 s |
| Clean build, 4 cores, no cache | 240 s | 235 s (each measured once) |

## Not checked

**macOS isn't moved**: configure stops there and says it. What is missing is the app's bundle and its signing, the renderer in Swift, and the virtual camera.
biga doesn't look for `.swift` files. Its plugins (`mac-*`) still have their old CMake files.

Windows is written, by reading the original, and wasn't built: 8 plugins, the Direct3D renderer, the updater and the 32-bit helpers.

The browser (Chromium) and AJA plugins were off in both builds. Their biga files are written and weren't tried. Nor were BSD, Flatpak, Clang, ARM,
sanitizers, streaming, scripts in Lua and Python, hardware encoders, or real cameras and screens.
