# An app (NO_PACKAGE at the root): its SHARED lib installed for it to run,
# no headers, nor the HEADER_ONLY lib that lib uses, no package.
add_subdirectory(consts)
add_subdirectory(engine)
add_subdirectory(app)
# GUI: a Windows GUI-subsystem exe, a macOS bundle.
add_subdirectory(gui)
# NO_INSTALL: built, never installed (an internal tool), nor the lib only it links.
add_subdirectory(tool)
add_subdirectory(helper)
# MODULE: a plugin the app loads at run time, never exported.
add_subdirectory(plug)
