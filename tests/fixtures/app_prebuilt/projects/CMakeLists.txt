# An app: exes only, so px_setup_export makes install rules but no package.
add_subdirectory(app)
# GUI: a Windows GUI-subsystem exe, a macOS bundle.
add_subdirectory(gui)
# NO_INSTALL: built, never installed (an internal tool).
add_subdirectory(tool)
