# C++20 modules (named modules: `export module x;` / `import x;`), not to be
# confused with MODULE libs (plugins).
#
# A target's interface units (and partitions), by extension (sources.cmake:
# cppm ixx ccm cxxm), are its CXX_MODULES file set: a lib's PUBLIC, so its
# consumers import them, installed with its headers (include/<ns>/<name>/)
# and exported (px_setup_export: CXX_MODULES_DIRECTORY), so a find_package
# consumer imports them too. Implementation units are plain sources.
#
# Scanning (a dependency-scan step per source, for the import order) is on
# only for targets that need it: those with module units, and those linking
# a lib that exports some (own, a nested px project's, a dep's or an
# installed package's), found at the end of configure. Other targets, and
# projects without modules, build as before.
#
# Toolchains CMake scans with: Clang 16+ (with clang-scan-deps), GCC 14+,
# MSVC 19.34+, on Ninja 1.11+ or Visual Studio 17.4+; clang-cl (newer CMakes)
# and AppleClang not yet with CMake 3.28. px asks CMake (CMAKE_CXX_SCANDEP_SOURCE),
# so a newer CMake that scans with more compilers needs no px change.
# `import std;` is CMake's experiment (3.30+), left to the project.

include_guard(DIRECTORY)


# Why this toolchain can't build C++20 modules, empty when it can.
function(__px_cxx_modules_unsupported out)
  set(why "")
  set(compiler "${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION}")
  if(CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC" AND CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    string(APPEND compiler " (clang-cl)")
  endif()
  if(NOT DEFINED CMAKE_CXX_SCANDEP_SOURCE)
    set(why "CMake ${CMAKE_VERSION} can't scan C++20 modules with ${compiler}: it can with Clang 16+, GCC 14+ "
      "and MSVC 19.34+ (clang-cl with newer CMakes, AppleClang not yet)")
  elseif(CMAKE_CXX_COMPILER_ID MATCHES "Clang" AND NOT CMAKE_CXX_COMPILER_CLANG_SCAN_DEPS)
    set(why "clang-scan-deps, which scans C++20 modules for ${compiler}, isn't found: install it (it comes "
      "with Clang, e.g. the clang-tools package) or -D CMAKE_CXX_COMPILER_CLANG_SCAN_DEPS=<path>")
  elseif(NOT CMAKE_GENERATOR MATCHES "^(Ninja|Visual Studio)")
    set(why "the ${CMAKE_GENERATOR} generator can't build C++20 modules: Ninja 1.11+ (px's presets) or Visual Studio 17.4+")
  endif()
  set(${out} "${why}" PARENT_SCOPE)
endfunction()


# Module units of a target in dir: refused where they can't build.
function(__px_check_cxx_modules dir kind modules)
  list(TRANSFORM modules REPLACE "^${dir}/" "")
  list(JOIN modules ", " names)
  if(kind STREQUAL "HEADER_ONLY")
    px_log_fatal("${dir}: C++20 module units (${names}) are compiled: a STATIC or SHARED lib, not HEADER_ONLY")
  endif()
  string(REGEX REPLACE "^cxx_std_" "" standard "${__px_cxx_std}")
  if(standard LESS 20)
    px_log_fatal("${dir}: C++20 module units (${names}) need C++20 or later, the project is on ${standard} "
      "(PX_CXX_STANDARD)")
  endif()
  __px_cxx_modules_unsupported(why)
  if(why)
    px_log_fatal("${dir}: C++20 module units (${names}), but ${why}")
  endif()
endfunction()


# Deferred (__px_targets_summary): scanning on for the targets of project
# that have module units or link a lib exporting some; clang-tidy off on
# them (it can't read the module files the build makes); one log line.
function(__px_cxx_modules project)
  get_property(targets GLOBAL PROPERTY __px_made_${project})
  set(own "")
  set(importers "")
  foreach(target IN LISTS targets)
    get_target_property(sets ${target} CXX_MODULE_SETS)
    if(sets)
      list(APPEND own ${target})
      continue()
    endif()
    __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${target})
    list(REMOVE_ITEM linked ${target})
    foreach(lib IN LISTS linked)
      get_target_property(exported ${lib} INTERFACE_CXX_MODULE_SETS)
      if(exported)
        list(APPEND importers ${target})
        break()
      endif()
    endforeach()
  endforeach()
  set(scanned ${own} ${importers})
  if(NOT scanned)
    return()
  endif()
  if(importers)
    __px_cxx_modules_unsupported(why)
    if(why)
      list(JOIN importers ", " names)
      px_log_fatal("${names} link libs with C++20 modules, but ${why}")
    endif()
  endif()
  # An installed lib's modules are built again by each consumer, with the
  # options CMake records: the consumer's own, not the lib's private ones
  # (px's warnings, hardening, sanitizers), as a compiler refuses a module
  # file built with other language options (-fcf-protection, -fsanitize).
  foreach(target IN LISTS own)
    get_target_property(exported ${target} INTERFACE_CXX_MODULE_SETS)
    get_property(options TARGET ${target} PROPERTY COMPILE_OPTIONS)
    if(exported AND options)
      set_property(TARGET ${target} PROPERTY COMPILE_OPTIONS "$<BUILD_INTERFACE:${options}>")
    endif()
  endforeach()
  # clang-cl: CMake passes -TP to a module unit's compile, which also gets
  # -x c++-module from its modmap, so the -TP is unused (fatal with -WX).
  set(clang_cl OFF)
  if(CMAKE_CXX_SIMULATE_ID STREQUAL "MSVC" AND CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    set(clang_cl ON)
  endif()
  foreach(target IN LISTS scanned)
    set_property(TARGET ${target} PROPERTY CXX_SCAN_FOR_MODULES ON)
    if(clang_cl)
      set_property(TARGET ${target} APPEND PROPERTY COMPILE_OPTIONS
        "$<BUILD_INTERFACE:$<$<COMPILE_LANGUAGE:CXX>:-Wno-unused-command-line-argument>>")
    endif()
    if(__px_clang_tidy)
      set_property(TARGET ${target} PROPERTY CXX_CLANG_TIDY "")
    endif()
  endforeach()
  set(labels "")
  foreach(target IN LISTS scanned)
    get_target_property(label ${target} __px_label)
    if(NOT label)
      set(label ${target})
    endif()
    list(APPEND labels ${label})
  endforeach()
  list(JOIN labels ", " labels)
  set(note "")
  if(__px_clang_tidy)
    set(note ", without clang-tidy, which can't read module files")
  endif()
  px_log_status("C++20 modules -> ${labels} (scanned${note})")
endfunction()
