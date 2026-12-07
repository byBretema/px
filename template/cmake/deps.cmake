# Third-party dependencies: one px_import_dependency() block each, then list them
# in a target's DEPS. All keywords: px docs/dependencies.md.
#
# px_import_dependency(fmt::fmt
#   GITHUB      fmtlib/fmt
#   TAG         11.1.4
#   INCLUDE_DIR include
#   OPTIONS     FMT_INSTALL=ON FMT_TEST=OFF FMT_DOC=OFF FMT_DEBUG_POSTFIX=
# )
#
# System libraries (Qt, Boost): find_package(Qt6 REQUIRED COMPONENTS Core),
# then px_setup_export(PACKAGES Qt6) if installed libs use them.

include_guard(DIRECTORY)
