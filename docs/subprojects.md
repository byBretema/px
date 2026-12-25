# Monorepo, subprojects, px inside px

How a px project grows, and what changes when another project includes it.

## Many targets in one project

A px project can hold one executable or many apps and libraries: one directory
each under `projects/`. Each target lists only what it uses. Dependencies are
fetched and built once, and shared by all of them.

## Under any CMake project

Any CMake project can add a px project and link its libraries:

```cmake
add_subdirectory(myproj)
target_link_libraries(app PRIVATE myproj::util)
```

The px project then leaves the top level to its parent:

- Its dependencies are fetched into `.deps/` in the parent's root, shared by every
  px project in it. git ignores that directory without touching the parent's
  `.gitignore`: px puts one inside when it creates it. `PX_DEPS_DIR` moves it.
- It registers no tests and writes no `compile_commands.json`.
- It installs only what the parent's executables load: its SHARED and MODULE
  libraries, and the SHARED dependencies they link. Headers, the CMake package
  and CPack are the parent's.

## px inside px

When the parent is a px project too, both share one px and one copy of each
dependency:

- **px**: the child uses the parent's. Configure stops if the child doesn't
  accept that version.
- **Dependencies**: the first import of a dependency wins.
- **Installing**: if the `DEPS` of an installed library have one of the child's, the
  child's package goes along, with the libraries needed and their headers. Who uses
  yours needs nothing else.
- **Executables**: the child's get its project name as a prefix (`child_app`), so
  names don't collide.
- **Options**: the parent's `PX_*` options apply to the whole tree. A default the
  child sets for itself isn't applied, and the configure log says so if it
  differs.
