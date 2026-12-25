# Third-party dependencies: one px_import_dependency() block each, then list them
# in a target's DEPS. `px add <org>/<repo>` writes one. All keywords: px docs/dependencies.md.
#
# px_import_dependency(fmt::fmt
#   GITHUB      fmtlib/fmt
#   TAG         11.1.4
#   OPTIONS     FMT_INSTALL=ON FMT_TEST=OFF FMT_DOC=OFF FMT_DEBUG_POSTFIX=
# )
#
# System libraries (Qt, Boost; vcpkg, Conan): found, not fetched, then listed
# in DEPS by their own target's name:
# px_find_dependency(Qt6::Widgets VERSION 6.5 COMPONENTS Widgets)

include_guard(DIRECTORY)
