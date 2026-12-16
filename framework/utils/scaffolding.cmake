# Targets: one per directory, its whole tree globbed.
#
#   px_make_exe(<name> [DEPS ...] [EXCLUDE ...] [LTO ON|OFF] [NO_INSTALL] [GUI])
#   px_make_lib(<name> SHARED|STATIC|HEADER_ONLY [DEPS ...] [PRIVATE_DEPS ...] [EXCLUDE ...] [LTO ON|OFF]
#               [NO_INSTALL] [LEGACY_INCLUDES [<subdirs>... | **]])
#   px_make_test(<name> [DEPS ...] [EXCLUDE ...] [LTO ON|OFF])
#
# DEPS: used by public headers (libs) or at all (exes); PRIVATE_DEPS: by lib
# sources only, and left out of a SHARED lib's installed package. EXCLUDE:
# globs relative to the target dir (win32/*.cpp, *_mac.cpp) left out of it,
# headers too; a dir leaves out its whole tree. LTO: this target's own, over
# its kind's default (on, but off for STATIC libs, whose LTO archive links
# only with the same compiler; installed ones can't have it); PX_USE_LTO is
# the whole project's switch, and wins. NO_INSTALL: left out of
# px_setup_export's install rules (internal tools). Every target includes
# PX_GENERATED_DIR (<project build>/px_generated), for configure_file outputs.
# GUI (exes): no console window on Windows (main() still the entry point), an
# .app bundle on macOS; nothing on Linux.
# LEGACY_INCLUDES (libs, for code being migrated; warns): its headers also as
# "<name>/<path>" and "<path>" (also relative to each listed subdir, or with **
# to every dir holding a header), still only for targets linking it.

include_guard(DIRECTORY)
include(${CMAKE_CURRENT_LIST_DIR}/logger.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/sources.cmake)
include(${CMAKE_CURRENT_LIST_DIR}/export.cmake)


# Target names are global: prefixed when nested, and always for libs (used
# through the <project>::<name> alias, which is also the installed name).
function(px_make_exe name)
  set(target ${name})
  if(NOT PROJECT_IS_TOP_LEVEL)
    set(target ${PROJECT_NAME}_${name})
  endif()
  __px_make_target(${target} EXE ${ARGN})
  __px_coverage_reported(${target})
  __px_register_export(${target})
endfunction()


function(px_make_lib name kind)
  if(NOT kind MATCHES "^(SHARED|STATIC|HEADER_ONLY)$")
    px_log_fatal("px_make_lib(${name}): type must be SHARED, STATIC or HEADER_ONLY, got '${kind}'")
  endif()
  set(target ${PROJECT_NAME}_${name})
  __px_make_target(${target} ${kind} ${ARGN})
  __px_coverage_reported(${target})
  add_library(${PROJECT_NAME}::${name} ALIAS ${target})
  set_target_properties(${target} PROPERTIES EXPORT_NAME ${name})
  __px_lib_headers(${target} ${name} ${kind})
  __px_register_export(${target})
endfunction()


function(px_make_test name)
  if("NO_INSTALL" IN_LIST ARGN)
    px_log_fatal("px_make_test(${name}): NO_INSTALL is for exes and libs (tests are never installed)")
  endif()
  __px_make_target(${name} EXE ${ARGN})
  add_test(NAME ${name} COMMAND ${name})
endfunction()


# Macro: enable_testing() must run in the caller's scope.
macro(px_setup_testing)
  px_log_header("Testing enabled")
  enable_testing()
  if(PX_ENABLE_COVERAGE)
    cmake_language(DEFER CALL __px_coverage_target)
  endif()
endmacro()


#-------------------------------------------------------------------------------
# Internals
#-------------------------------------------------------------------------------

function(__px_make_target target kind)
  cmake_parse_arguments(ARG "NO_INSTALL;GUI" "LTO" "DEPS;PRIVATE_DEPS;EXCLUDE;LEGACY_INCLUDES" ${ARGN})
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("${dir}: unknown arguments '${ARG_UNPARSED_ARGUMENTS}' (DEPS, PRIVATE_DEPS, EXCLUDE, LTO, NO_INSTALL, GUI, LEGACY_INCLUDES)")
  endif()
  if(DEFINED ARG_LTO OR "LTO" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(NOT ARG_LTO MATCHES "^(ON|OFF)$")
      px_log_fatal("${dir}: LTO ON or LTO OFF, got '${ARG_LTO}'")
    endif()
    if(kind STREQUAL "HEADER_ONLY")
      px_log_fatal("${dir}: LTO is for compiled targets (a header-only lib compiles nothing)")
    endif()
  endif()
  if(ARG_GUI AND NOT kind STREQUAL "EXE")
    px_log_fatal("${dir}: GUI is for exes")
  endif()
  set(legacy "")
  if(ARG_LEGACY_INCLUDES OR "LEGACY_INCLUDES" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
    if(kind STREQUAL "EXE")
      px_log_fatal("${dir}: LEGACY_INCLUDES is for libs (an exe's own dir is already included)")
    endif()
    set(legacy . ${ARG_LEGACY_INCLUDES})
  endif()

  file(GLOB_RECURSE nested CONFIGURE_DEPENDS "${dir}/*/CMakeLists.txt")
  __px_ext_patterns(patterns "${dir}" ${__source_exts})
  file(GLOB_RECURSE sources CONFIGURE_DEPENDS ${patterns})
  __px_ext_patterns(patterns "${dir}" ${__header_exts})
  file(GLOB_RECURSE headers CONFIGURE_DEPENDS ${patterns})
  foreach(glob IN LISTS ARG_EXCLUDE)
    set(pattern "${dir}/${glob}")
    if(IS_DIRECTORY "${pattern}")
      string(APPEND pattern "/*")
    endif()
    file(GLOB_RECURSE excluded "${pattern}")
    if(NOT excluded)
      px_log_warning("${dir}: EXCLUDE ${glob} matches no file")
      continue()
    endif()
    list(REMOVE_ITEM sources ${excluded})
    list(REMOVE_ITEM headers ${excluded})
    list(REMOVE_ITEM nested ${excluded})
  endforeach()
  if(nested)
    px_log_fatal("one target per directory: move nested target(s) out of ${dir}, or EXCLUDE their dirs: ${nested}")
  endif()

  # Headers are sources too: AUTOMOC scans only sources, IDEs list them.
  if(kind STREQUAL "EXE")
    set(scope PRIVATE)
    add_executable(${target} ${sources} ${headers})
    target_include_directories(${target} PRIVATE "${dir}")
    if(ARG_GUI)
      # px run finds a bundle's binary: <build>/exe/<name> is its TARGET_FILE.
      set_target_properties(${target} PROPERTIES WIN32_EXECUTABLE ON MACOSX_BUNDLE ON)
      # The GUI subsystem's default entry calls WinMain.
      if(MSVC)
        target_link_options(${target} PRIVATE /ENTRY:mainCRTStartup)
      endif()
    endif()
    __px_write_exe_path(${target})
  elseif(kind STREQUAL "HEADER_ONLY")
    if(sources OR ARG_PRIVATE_DEPS)
      px_log_fatal("header-only lib in ${dir}: no sources or PRIVATE_DEPS allowed, got ${sources} ${ARG_PRIVATE_DEPS}")
    endif()
    set(scope INTERFACE)
    add_library(${target} INTERFACE ${headers})
    __px_check_moc_headers(${target} "${headers}")
  else()
    set(scope PUBLIC)
    add_library(${target} ${kind} ${sources} ${headers})
  endif()
  set_property(TARGET ${target} PROPERTY __px_no_install ${ARG_NO_INSTALL})
  if(NOT kind STREQUAL "HEADER_ONLY")
    __px_set_lto(${target} ${kind} "${ARG_LTO}")
  endif()
  if(NOT kind STREQUAL "EXE")
    set_property(TARGET ${target} PROPERTY __px_headers ${headers})
    set_property(TARGET ${target} PROPERTY __px_legacy_includes ${legacy})
  endif()

  target_compile_features(${target} ${scope} ${__cxx_std})
  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${PX_GENERATED_DIR}>")
  __px_link_deps(${target} ${scope} ${ARG_DEPS})
  if(scope STREQUAL "INTERFACE")
    return()
  endif()
  __px_link_deps(${target} PRIVATE ${ARG_PRIVATE_DEPS})
  target_include_directories(${target} PRIVATE "${dir}" "${PROJECT_SOURCE_DIR}/vendor")
  __px_setup_warnings(${target})
  __px_setup_sanitizers(${target})
  __px_setup_hardening(${target})
  __px_setup_coverage(${target})
  if(WIN32 AND kind MATCHES "^(EXE|SHARED)$")
    __px_copy_runtime_dlls(${target})
  endif()

  if(kind STREQUAL "SHARED")
    __px_no_undefined(${target})
    # Deferred, so links added after px_make_lib count. EVAL: DEFER would
    # expand ${target} only when the call runs.
    cmake_language(EVAL CODE
      "cmake_language(DEFER DIRECTORY [[${CMAKE_SOURCE_DIR}]] CALL __px_hide_static_deps [[${target}]])")
  endif()
endfunction()


# Windows has no RPATH: the DLLs of the SHARED imported targets it links
# (px_import_prebuilt, find_package targets with a DLL location) next to it.
# Built ones land in bin/ already; copied too when the target's dir differs.
function(__px_copy_runtime_dlls target)
  set(dlls "$<TARGET_RUNTIME_DLLS:${target}>")
  add_custom_command(TARGET ${target} POST_BUILD
    COMMAND "$<$<BOOL:${dlls}>:${CMAKE_COMMAND};-E;copy_if_different;${dlls};$<TARGET_FILE_DIR:${target}>>"
    COMMAND_EXPAND_LISTS VERBATIM)
endfunction()


# On or off on every own target, never left to the directory variables: a
# project setting those gets a warning, as px_make_* ignores them. LTO
# objects (GCC GIMPLE, LLVM bitcode) in an installed archive link only with
# the same compiler's LTO: STATIC libs go without.
function(__px_set_lto target kind request)
  if(request STREQUAL "")
    set(request ON)
    if(kind STREQUAL "STATIC")
      set(request OFF)
    endif()
  endif()
  set_property(TARGET ${target} PROPERTY __px_lto ${request})
  set(lto OFF)
  if(request AND __px_lto)
    set(lto ON)
  endif()
  set_target_properties(${target} PROPERTIES INTERPROCEDURAL_OPTIMIZATION OFF
    INTERPROCEDURAL_OPTIMIZATION_RELEASE ${lto} INTERPROCEDURAL_OPTIMIZATION_RELWITHDEBINFO ${lto})
  get_property(warned GLOBAL PROPERTY __px_lto_vars_warned)
  if(warned)
    return()
  endif()
  # px sets the plain one OFF.
  foreach(suffix "" _RELEASE _RELWITHDEBINFO)
    if(CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix} OR (suffix AND DEFINED CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix}))
      set_property(GLOBAL PROPERTY __px_lto_vars_warned ON)
      px_log_warning("CMAKE_INTERPROCEDURAL_OPTIMIZATION${suffix} is set, but px targets ignore it: "
        "px_make_* turns LTO on or off itself. Use PX_USE_LTO (px build --no-lto) for the "
        "whole project, LTO ON|OFF for one target.")
      return()
    endif()
  endforeach()
endfunction()


# AUTOMOC never runs on an INTERFACE library: a Q_OBJECT class in a
# header-only lib gets no metaobject (undefined staticMetaObject at link).
function(__px_check_moc_headers target headers)
  set(found "")
  foreach(header IN LISTS headers)
    file(STRINGS "${header}" hits REGEX "^[ \t]*Q_(OBJECT|GADGET|NAMESPACE)([^A-Za-z0-9_]|$)" LIMIT_COUNT 1)
    if(hits)
      cmake_path(GET header FILENAME file)
      list(APPEND found ${file})
    endif()
  endforeach()
  if(found)
    list(JOIN found ", " found)
    px_log_warning("${target}: header-only, but with Q_OBJECT, Q_GADGET or Q_NAMESPACE in ${found}, "
      "and AUTOMOC never runs on a header-only (INTERFACE) lib: nothing generates their "
      "meta-objects. Make it SHARED, so one lib owns the moc output (STATIC would copy it into every "
      "shared lib linking it).")
  endif()
endfunction()


# Through the px wrapper even when the dep owns the ns::target name.
function(__px_link_deps target scope)
  foreach(dep IN LISTS ARGN)
    __px_dep_wrapper(wrapper ${dep})
    if(TARGET ${wrapper})
      set(dep ${wrapper})
    endif()
    target_link_libraries(${target} ${scope} ${dep})
  endforeach()
endfunction()


# A lib's headers are included as "<project>/<lib>/<path in its dir>", unique
# across projects as installed (include/<project>/<lib>/). One-line stubs under
# <bin>/px_include forward to the sources, so the tree needs no such dirs and a
# target sees only the libs it links. Compiled libs also get export.hpp there:
# <PROJECT>_<LIB>_API marks what they export (symbols are hidden by default,
# and MSVC DLLs export nothing unmarked); empty for STATIC.
function(__px_lib_headers target name kind)
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(root "${CMAKE_CURRENT_BINARY_DIR}/px_include")
  set(prefix "${PROJECT_NAME}/${name}")
  # A lib without headers: an empty list unsets the property.
  get_property(headers TARGET ${target} PROPERTY __px_headers)
  get_target_property(legacy ${target} __px_legacy_includes)
  set(scope PUBLIC)
  if(kind STREQUAL "HEADER_ONLY")
    set(scope INTERFACE)
  endif()

  set(outputs "")
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    if(rel STREQUAL "export.hpp" AND NOT kind STREQUAL "HEADER_ONLY")
      px_log_fatal("${header}: export.hpp is the name of the lib's generated export header")
    endif()
    list(APPEND outputs "${root}/${prefix}/${rel}")
    file(CONFIGURE OUTPUT "${root}/${prefix}/${rel}" CONTENT "#include \"${header}\"\n" @ONLY)
  endforeach()
  __px_legacy_includes(${target} ${name} ${scope} "${legacy}" "${headers}")

  if(NOT kind STREQUAL "HEADER_ONLY")
    include(GenerateExportHeader)
    string(MAKE_C_IDENTIFIER "${PROJECT_NAME}_${name}" id)
    string(TOUPPER "${id}" id)
    set(export_header "${root}/${prefix}/export.hpp")
    generate_export_header(${target} BASE_NAME ${id} EXPORT_MACRO_NAME ${id}_API EXPORT_FILE_NAME "${export_header}")
    list(APPEND outputs "${export_header}")
    set_property(TARGET ${target} PROPERTY __px_export_header "${export_header}")
    if(kind STREQUAL "STATIC")
      target_compile_definitions(${target} PUBLIC ${id}_STATIC_DEFINE)
    endif()
  endif()

  # A deleted header's stub would still be found, pointing nowhere.
  file(GLOB_RECURSE stale "${root}/*")
  if(outputs)
    list(REMOVE_ITEM stale ${outputs})
  endif()
  if(stale)
    file(REMOVE ${stale})
  endif()

  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${root}>")
  set_property(TARGET ${target} PROPERTY __px_include_prefix "${prefix}")

  # Each public header compiled on its own (target verify_headers); also gives
  # header-only libs compile_commands entries (clangd flags).
  set(checks "")
  foreach(output IN LISTS outputs)
    file(RELATIVE_PATH rel "${root}" "${output}")
    set(check "${CMAKE_CURRENT_BINARY_DIR}/px_verify/${rel}.cpp")
    file(CONFIGURE OUTPUT "${check}" CONTENT "#include \"${rel}\"\n" @ONLY)
    list(APPEND checks "${check}")
  endforeach()
  if(checks)
    add_library(${target}_verify_headers OBJECT EXCLUDE_FROM_ALL ${checks})
    target_link_libraries(${target}_verify_headers PRIVATE ${target})
    if(NOT TARGET verify_headers)
      add_custom_target(verify_headers)
    endif()
    add_dependencies(verify_headers ${target}_verify_headers)
  endif()
endfunction()


# LEGACY_INCLUDES: "<name>/<path>" through stubs of their own (as px_include,
# without the project), and the lib's dir and listed subdirs: build only, and
# only for targets linking it. Off: the stubs go.
function(__px_legacy_includes target name scope legacy headers)
  set(dir "${CMAKE_CURRENT_SOURCE_DIR}")
  set(root "${CMAKE_CURRENT_BINARY_DIR}/px_include_legacy")
  if(NOT legacy)
    file(REMOVE_RECURSE "${root}")
    return()
  endif()
  set(outputs "")
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    list(APPEND outputs "${root}/${name}/${rel}")
    file(CONFIGURE OUTPUT "${root}/${name}/${rel}" CONTENT "#include \"${header}\"\n" @ONLY)
  endforeach()
  file(GLOB_RECURSE stale "${root}/*")
  if(outputs)
    list(REMOVE_ITEM stale ${outputs})
  endif()
  if(stale)
    file(REMOVE ${stale})
  endif()

  # **: every dir holding one of its headers.
  if("**" IN_LIST legacy)
    list(REMOVE_ITEM legacy "**")
    foreach(header IN LISTS headers)
      cmake_path(GET header PARENT_PATH parent)
      list(APPEND legacy "${parent}")
    endforeach()
    list(REMOVE_DUPLICATES legacy)
  endif()
  set(dirs "${root}")
  foreach(sub IN LISTS legacy)
    cmake_path(ABSOLUTE_PATH sub BASE_DIRECTORY "${dir}" NORMALIZE OUTPUT_VARIABLE path)
    if(NOT IS_DIRECTORY "${path}")
      px_log_fatal("px_make_lib(${name}): LEGACY_INCLUDES ${sub}: no such dir in ${dir}")
    endif()
    list(APPEND dirs "${path}")
  endforeach()
  target_include_directories(${target} ${scope} "$<BUILD_INTERFACE:${dirs}>")
endfunction()


# End of configure (deferred from px_post_project): each lib's file, which
# code loading it by name needs; visibility, when shared libs could disagree
# on an inline function's static locals; one nudge for all LEGACY_INCLUDES.
function(__px_targets_summary project)
  get_property(targets GLOBAL PROPERTY __px_export_${project})
  set(lines "")
  set(shared 0)
  set(visibility "")
  set(legacy "")
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type STREQUAL "EXECUTABLE")
      continue()
    endif()
    get_target_property(name ${target} EXPORT_NAME)
    if(type STREQUAL "INTERFACE_LIBRARY")
      set(file "header-only")
    else()
      __px_lib_file(file ${target} ${type})
    endif()
    if(type STREQUAL "SHARED_LIBRARY")
      math(EXPR shared "${shared} + 1")
      # Unset reads NOTFOUND, booleans as 1/ON/TRUE: print words.
      get_property(preset TARGET ${target} PROPERTY CXX_VISIBILITY_PRESET)
      get_property(inlines TARGET ${target} PROPERTY VISIBILITY_INLINES_HIDDEN)
      if(NOT preset)
        set(preset "default")
      endif()
      if(inlines)
        list(APPEND visibility "${preset}, inlines hidden")
      else()
        list(APPEND visibility "${preset}, inlines visible")
      endif()
    endif()
    list(APPEND lines "${project}::${name} -> ${file}")
    get_target_property(dirs ${target} __px_legacy_includes)
    if(dirs)
      list(APPEND legacy ${name})
    endif()
  endforeach()
  if(NOT lines)
    return()
  endif()

  px_log_header("Libraries")
  foreach(line IN LISTS lines)
    px_log_status("${line}")
  endforeach()
  # MSVC has no visibility: DLLs export only what is marked.
  if(shared GREATER 1 AND NOT MSVC)
    list(REMOVE_DUPLICATES visibility)
    if(visibility STREQUAL "hidden, inlines hidden")
      px_log_status("Visibility -> hidden, inline functions too: each shared lib has its own copy of an "
        "inline function's static locals (a singleton defined in a header). Define such a function "
        "in one lib's .cpp, exported (docs/targets.md)")
    else()
      list(JOIN visibility " / " visibility)
      px_log_status("Visibility -> set by the project: ${visibility}")
    endif()
  endif()
  if(legacy)
    list(JOIN legacy ", " legacy)
    px_log_warning("LEGACY_INCLUDES on ${legacy}: targets linking them can include their headers as "
      "\"<lib>/<path>\" and \"<path>\", names other libs can shadow, which installed headers don't "
      "have. Move to \"${project}/<lib>/<path>\" and drop it.")
  endif()
endfunction()


# The file name a compiled lib builds to, from the properties CMake names it
# by (a plugin's PREFIX ""). Per-config names (OUTPUT_NAME_<CONFIG>) aren't
# followed.
function(__px_lib_file out target type)
  if(type STREQUAL "STATIC_LIBRARY")
    set(kind STATIC)
    set(artifact ARCHIVE)
  else()
    set(kind SHARED)
    set(artifact LIBRARY)
    # A DLL is a runtime artifact.
    if(WIN32)
      set(artifact RUNTIME)
    endif()
  endif()
  set(name ${target})
  foreach(prop ${artifact}_OUTPUT_NAME OUTPUT_NAME)
    get_target_property(value ${target} ${prop})
    if(value)
      set(name "${value}")
      break()
    endif()
  endforeach()
  foreach(part PREFIX SUFFIX)
    get_property(is_set TARGET ${target} PROPERTY ${part} SET)
    if(is_set)
      get_target_property(${part} ${target} ${part})
    else()
      set(${part} "${CMAKE_${kind}_LIBRARY_${part}}")
    endif()
  endforeach()
  set(${out} "${PREFIX}${name}${SUFFIX}" PARENT_SCOPE)
endfunction()


# For `px run`. Multi-config: the config `cmake --build` builds by default.
function(__px_write_exe_path name)
  set(condition 1)
  if(__multi_config)
    set(default "${CMAKE_DEFAULT_BUILD_TYPE}")
    if(NOT default)
      list(GET CMAKE_CONFIGURATION_TYPES 0 default)
    endif()
    set(condition "$<CONFIG:${default}>")
  endif()
  file(GENERATE OUTPUT "${CMAKE_BINARY_DIR}/exe/${name}" CONTENT "$<TARGET_FILE:${name}>" CONDITION ${condition})
endfunction()


# A symbol a SHARED lib uses that nothing it links exports (hidden in another
# lib, a missing DEPS entry) fails its link, naming the symbol, instead of the
# first program that loads it. ELF only: ld64 and link.exe fail by default.
# Sanitizers and coverage leave their runtimes to the exe: off with them.
function(__px_no_undefined target)
  if(WIN32 OR APPLE OR PX_ENABLE_COVERAGE)
    return()
  endif()
  foreach(check ASAN UBSAN TSAN MSAN LSAN)
    if(PX_ENABLE_${check})
      return()
    endif()
  endforeach()
  target_link_options(${target} PRIVATE "LINKER:--no-undefined")
endfunction()


# Static deps' symbols (fmt) stay private to the shared lib, so they can't
# clash with a consumer's copies. MSVC DLLs export only dllexport'd ones.
function(__px_hide_static_deps target)
  if(MSVC)
    return()
  endif()
  if(NOT APPLE)
    target_link_options(${target} PRIVATE "LINKER:--exclude-libs,ALL")
    return()
  endif()
  # ld64 has no --exclude-libs. It resolves from an archive's first copy,
  # and these options precede the link libraries.
  __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${target})
  foreach(dep IN LISTS linked)
    get_target_property(type ${dep} TYPE)
    get_target_property(imported ${dep} IMPORTED)
    if(type STREQUAL "STATIC_LIBRARY" AND NOT imported)
      target_link_options(${target} PRIVATE "LINKER:-load_hidden,$<TARGET_FILE:${dep}>")
    endif()
  endforeach()
endfunction()


# Targets reachable from ARGN through `props`, imported ones not walked.
# Genexes: `$<skip:...>` (BUILD_ or INSTALL_INTERFACE) is dropped, then any
# word naming a target counts ($<LINK_ONLY:x>, both $<CONFIG> branches).
function(__px_link_closure out props skip)
  set(found "")
  set(queue ${ARGN})
  while(queue)
    list(POP_FRONT queue item)
    if(NOT TARGET ${item})
      continue()
    endif()
    get_target_property(aliased ${item} ALIASED_TARGET)
    if(aliased)
      set(item ${aliased})
    endif()
    if(item IN_LIST found)
      continue()
    endif()
    list(APPEND found ${item})
    get_target_property(imported ${item} IMPORTED)
    if(imported)
      continue()
    endif()
    foreach(prop IN LISTS props)
      get_target_property(value ${item} ${prop})
      if(value)
        string(REGEX REPLACE "\\$<${skip}:[^>]*>" "" value "${value}")
        string(REGEX MATCHALL "[A-Za-z0-9_.+-]+(::[A-Za-z0-9_.+-]+)*" words "${value}")
        list(APPEND queue ${words})
      endif()
    endforeach()
  endwhile()
  set(${out} ${found} PARENT_SCOPE)
endfunction()
