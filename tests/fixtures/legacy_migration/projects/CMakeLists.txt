# A plain CMake dir, as before the move to px (legacy_migration_*), then px
# targets linking its libs by their <project>::<name> aliases.
px_add_legacy(old INSTALL WRITES_SOURCES)
add_subdirectory(pxshared)
add_subdirectory(app)
