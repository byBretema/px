# Personal presets

One file per person, committed: `<name>.json`, presets that inherit px's
(`debug`, `profile`, `release`) and add what only you need: `PX_DIR` (a px
checkout), `CMAKE_PREFIX_PATH`, a compiler (`CC`, `CXX` in `environment`), a
Qt kit, a vcpkg toolchain.

`px user <name>` writes yours (a `<name>` preset inheriting `debug`) and this
machine's `CMakeUserPresets.json` (ignored by git) that includes it, so your
settings follow you to every clone; on another machine, `px user <name>` again
writes only the include. CMake reads the file like any other preset:
`cmake --preset <name>`, an IDE's preset list, `px build --preset <name>`.

A user file includes `../../../CMakePresets.json`, which lets it inherit px's
presets. Name your presets after you (`ana`, `ana-release`): every person's
file is read only on the machines that include it, but two files with the same
preset name can't be included together.
