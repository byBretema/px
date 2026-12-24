# Every bundled example dep, so each import keeps being checked.

include_guard(DIRECTORY)

#-------------------------------------------------------------------------------
# Printing — fmtlib
#-------------------------------------------------------------------------------
px_import_dependency(fmt::fmt
  GITHUB      fmtlib/fmt
  TAG         11.1.4
  INCLUDE_DIR include
  OPTIONS     FMT_INSTALL=ON
              FMT_TEST=OFF
              FMT_DOC=OFF
              FMT_DEBUG_POSTFIX=
)

#-------------------------------------------------------------------------------
# Networking — Asio (standalone)
#-------------------------------------------------------------------------------
px_import_dependency(asio::asio
  GITHUB      chriskohlhoff/asio
  TAG         asio-1-38-2
  INCLUDE_DIR asio/include
  DEFINES     ASIO_STANDALONE
              ASIO_NO_DEPRECATED
)

#-------------------------------------------------------------------------------
# HTTP Server — cpp-httplib
#-------------------------------------------------------------------------------
px_import_dependency(httplib::httplib
  GITHUB      yhirose/cpp-httplib
  TAG         v0.18.2
  INCLUDE_DIR .
)

#-------------------------------------------------------------------------------
# HTTP Requests — cpr
#-------------------------------------------------------------------------------
px_import_dependency(cpr::cpr
  GITHUB      libcpr/cpr
  TAG         1.11.1
  INCLUDE_DIR include
  OPTIONS     CPR_BUILD_TESTS=OFF
              CPR_BUILD_EXAMPLES=OFF
              CPR_USE_SYSTEM_CURL=ON
)

#-------------------------------------------------------------------------------
# JSON — Glaze
#-------------------------------------------------------------------------------
px_import_dependency(glaze::glaze
  GITHUB      stephenberry/glaze
  TAG         v7.9.1
  INCLUDE_DIR include
  # docs/project.md "Requirements": CI covers GCC 13+, Clang 18+, latest MSVC and Apple Clang only.
  COMPILERS   GNU=13 Clang=18 AppleClang=17 MSVC=19.50
  OPTIONS     glaze_BUILD_TEST=OFF
              glaze_INSTALL=ON
)

#-------------------------------------------------------------------------------
# Unicode — utfcpp
#-------------------------------------------------------------------------------
px_import_dependency(utfcpp::utfcpp
  GITHUB      nemtrif/utfcpp
  TAG         v4.0.6
  INCLUDE_DIR source
  PACKAGE     utf8cpp
)

#-------------------------------------------------------------------------------
# CLI Args — argparse
#-------------------------------------------------------------------------------
px_import_dependency(argparse::argparse
  GITHUB      p-ranav/argparse
  TAG         v3.2
  INCLUDE_DIR include
  OPTIONS     ARGPARSE_INSTALL=ON
)

#-------------------------------------------------------------------------------
# Maths — GLM (its include dir: the target glm::glm links has it)
#-------------------------------------------------------------------------------
px_import_dependency(glm::glm
  GITHUB      g-truc/glm
  TAG         1.0.1
  OPTIONS     GLM_TEST_ENABLE=OFF
              GLM_BUILD_INSTALL=ON
)

#-------------------------------------------------------------------------------
# Regex — CTRE
#-------------------------------------------------------------------------------
px_import_dependency(ctre::ctre
  GITHUB      hanickadot/compile-time-regular-expressions
  TAG         v3.10.0
  INCLUDE_DIR include
)

#-------------------------------------------------------------------------------
# Function2 — function2::function2
#-------------------------------------------------------------------------------
px_import_dependency(function2::function2
  GITHUB      Naios/function2
  TAG         4.2.2
  INCLUDE_DIR include
  INSTALL_HEADERS
)

#-------------------------------------------------------------------------------
# Better Enums
#-------------------------------------------------------------------------------
px_import_dependency(enum::enum
  GITHUB      aantron/better-enums
  TAG         0.11.3
  INCLUDE_DIR .
)

#-------------------------------------------------------------------------------
# Ranges — range-v3
#-------------------------------------------------------------------------------
px_import_dependency(range-v3::range-v3
  GITHUB      ericniebler/range-v3
  TAG         0.12.0
  INCLUDE_DIR include
  OPTIONS     RANGES_BUILD_CALENDAR_EXAMPLE=OFF
              RANGES_BUILD_DOCS=OFF
              RANGE_V3_TESTS=OFF
              RANGE_V3_EXAMPLES=OFF
              RANGE_V3_PERF=OFF
              RANGE_V3_HEADER_CHECKS=OFF
)

#-------------------------------------------------------------------------------
# Hash map/set — parallel-hashmap (replaces abseil flat_hash_map/flat_hash_set)
#-------------------------------------------------------------------------------
px_import_dependency(phmap::phmap
  GITHUB      greg7mdp/parallel-hashmap
  TAG         v2.0.0
  INCLUDE_DIR .
  INSTALL_HEADERS
)

#-------------------------------------------------------------------------------
# ECS — EnTT (entity-component-system)
#-------------------------------------------------------------------------------
px_import_dependency(EnTT::EnTT
  GITHUB      skypjack/entt
  TAG         v4.0.0
  INCLUDE_DIR src
  OPTIONS     ENTT_BUILD_TESTING=OFF
              ENTT_BUILD_BENCHMARK=OFF
              ENTT_BUILD_DOCS=OFF
              ENTT_BUILD_EXAMPLE=OFF
              ENTT_INSTALL=ON
)

#-------------------------------------------------------------------------------
# EASTL — east::string / east::vector
#-------------------------------------------------------------------------------
px_import_dependency(EASTL::EASTL
  GITHUB      electronicarts/EASTL
  TAG         3.21.23
  INCLUDE_DIR include
  OPTIONS     EASTL_BUILD_TESTS=OFF
              EASTL_BUILD_BENCHMARK=OFF
)

#-------------------------------------------------------------------------------
# SDL-gpu — Graphics (requires SDL2)
# NOTE: SDL-gpu depends on SDL2 + OpenGL and may need system packages.
#       Uncomment and adapt the following block once SDL2 is available.
#
# find_package(SDL2 REQUIRED)
# px_import_dependency(gpu::gpu
#   GITHUB      grimfang4/sdl-gpu
#   TAG         master
#   OPTIONS     SDL_GPU_DISABLE_PNG=ON
#               SDL_GPU_DISABLE_NPOT=ON
# )
#-------------------------------------------------------------------------------

px_log_ln()
px_log_status("All dependencies fetched and configured.")


