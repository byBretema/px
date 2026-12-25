# px_setup_export([PACKAGES <find_package names>...] [NO_PACKAGE])
#
# Install rules of every px_make_* target but NO_INSTALL ones (and the libs
# only those link, unless INSTALL), and of the deps they need, and, when there
# are libs, a package for find_package(<PROJECT_NAME>). PACKAGES: system
# packages installed targets need. NO_PACKAGE (an app whose libs are its
# own): what runs only, so no package, no headers, no STATIC or HEADER_ONLY
# libs, and of the deps only the SHARED ones. Top-level project only.
#
# Two install components: Runtime (exes, SHARED and MODULE libs, runtime files)
# and Development (headers, STATIC and import libs, the unversioned libx.so
# symlink, the package). A plain install has both.

include_guard(DIRECTORY)


function(px_setup_export)
  cmake_parse_arguments(ARG "NO_PACKAGE" "COMPATIBILITY" "PACKAGES" ${ARGN})
  if(ARG_UNPARSED_ARGUMENTS)
    list(JOIN ARG_UNPARSED_ARGUMENTS " " ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_setup_export(): unknown arguments '${ARG_UNPARSED_ARGUMENTS}'")
  endif()
  # find_package(<project> <version>): a newer major is another API.
  if(NOT ARG_COMPATIBILITY)
    set(ARG_COMPATIBILITY SameMajorVersion)
  elseif(NOT ARG_COMPATIBILITY MATCHES "^(AnyNewerVersion|SameMajorVersion|SameMinorVersion|ExactVersion)$")
    px_log_fatal("px_setup_export(COMPATIBILITY): AnyNewerVersion, SameMajorVersion, SameMinorVersion or "
      "ExactVersion, got '${ARG_COMPATIBILITY}'")
  endif()
  if(NOT PROJECT_IS_TOP_LEVEL)
    __px_install_nested_runtime()
    return()
  endif()
  px_log_header("Export")
  __px_warn_sanitized_install()

  set(ns "${PROJECT_NAME}")
  set(export_set "${ns}-targets")
  set(cmake_dest "${CMAKE_INSTALL_LIBDIR}/cmake/${ns}")
  set(config "${CMAKE_BINARY_DIR}/${ns}Config.cmake")
  set(config_version "${CMAKE_BINARY_DIR}/${ns}ConfigVersion.cmake")

  get_property(targets GLOBAL PROPERTY __px_export_${ns})
  __px_drop_no_install(targets ${ARG_NO_PACKAGE} ${targets})
  if(ARG_NO_PACKAGE)
    __px_drop_link_only(targets ${targets})
  endif()
  # vendor/ is the build tree's: an installed interface can't carry it.
  if(TARGET ${ns}_vendor)
    foreach(target IN LISTS targets)
      __px_link_closure(interface "INTERFACE_LINK_LIBRARIES" "(BUILD_INTERFACE|LINK_ONLY)" ${target})
      if(${ns}_vendor IN_LIST interface)
        get_target_property(site ${target} __px_call_site)
        px_log_fatal("${target} (${site}) is installed with ${ns}::vendor in its interface (DEPS), "
          "whose headers aren't installed: move it to PRIVATE_DEPS, or make that lib NO_INSTALL")
      endif()
    endforeach()
  endif()
  # An LTO archive holds compiler IR: it links only with the same compiler.
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    get_target_property(lto ${target} __px_lto)
    if(type STREQUAL "STATIC_LIBRARY" AND lto)
      get_target_property(site ${target} __px_call_site)
      px_log_fatal("${target} (${site}): LTO ON in an installed STATIC lib, whose archive would link only "
        "with the same compiler: add NO_INSTALL, or drop LTO ON")
    endif()
  endforeach()
  __px_check_legacy_interfaces(${targets})
  if(NOT targets)
    px_log_status("No targets registered for export")
    return()
  endif()

  # Exes only (an app): nothing for find_package, so no package of targets.
  set(export "")
  foreach(target IN LISTS targets)
    get_target_property(prefix ${target} __px_include_prefix)
    get_target_property(legacy ${target} __px_legacy)
    if((prefix OR (legacy AND NOT legacy STREQUAL "EXE")) AND NOT ARG_NO_PACKAGE)
      set(export EXPORT ${export_set})
    endif()
  endforeach()

  # Libs exporting C++20 modules (installed beside their headers). CMake 3.28
  # exports them so that no CMake can import them (3.29 can, and reads only
  # exports of 3.29+): the build is fine, installing stops before it starts.
  set(export_modules "")
  set(module_libs "")
  foreach(target IN LISTS targets)
    get_target_property(prefix ${target} __px_include_prefix)
    get_target_property(module_sets ${target} INTERFACE_CXX_MODULE_SETS)
    if(module_sets AND prefix AND export)
      get_target_property(name ${target} EXPORT_NAME)
      list(APPEND export_modules ${target})
      list(APPEND module_libs "${ns}::${name}")
    endif()
  endforeach()
  if(export_modules AND CMAKE_VERSION VERSION_LESS 3.29)
    list(JOIN module_libs ", " module_libs)
    set(why "${module_libs} export C++20 modules, and installing them needs CMake 3.29+: CMake ${CMAKE_VERSION} exports them so that no CMake can import them")
    __px_log_warning_once(cxx_modules_install "${module_libs}: installing their C++20 modules needs CMake 3.29+"
      "${why}. Building works, installing stops. Configure with CMake 3.29+ to install them, or make them NO_INSTALL.")
    install(CODE "message(FATAL_ERROR \"${why}: configure with CMake 3.29+, or make them NO_INSTALL.\")" COMPONENT Development)
  endif()

  set(bundles "")
  if(APPLE)
    __px_bundles(bundles ${targets})
  endif()
  set(names "")
  foreach(target IN LISTS targets)
    get_target_property(name ${target} EXPORT_NAME)
    if(NOT name)
      set(name ${target})
    endif()
    list(APPEND names ${name})
    get_target_property(type ${target} TYPE)
    if(type STREQUAL "MODULE_LIBRARY")
      __px_install_module(${target} ${bundles})
      continue()
    endif()
    if(target IN_LIST bundles AND __px_default_rpath)
      __px_bundle_rpath(${target})
    endif()
    set(includes "")
    get_target_property(prefix ${target} __px_include_prefix)
    if(prefix AND export)
      set(includes INCLUDES DESTINATION ${CMAKE_INSTALL_INCLUDEDIR})
      __px_install_headers(${target} ${prefix})
    endif()
    # C++20 module units a lib exports: beside its headers, for consumers
    # to build their own module files from (an exe's are its own).
    set(modules "")
    if(target IN_LIST export_modules)
      set(modules FILE_SET CXX_MODULES DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/${prefix} COMPONENT Development)
    endif()
    # The first COMPONENT is the unlisted kinds': else CPack also sees an
    # "Unspecified" one, an empty package.
    install(TARGETS ${target}
      ${export}
      COMPONENT Development
      RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR} COMPONENT Runtime
      BUNDLE DESTINATION ${CMAKE_INSTALL_BINDIR} COMPONENT Runtime
      LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR} COMPONENT Runtime NAMELINK_COMPONENT Development
      ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR} COMPONENT Development
      ${modules}
      ${includes})
  endforeach()

  set(find_deps "")
  foreach(dep IN LISTS ARG_PACKAGES)
    string(APPEND find_deps "find_dependency(${dep})\n")
  endforeach()
  __px_install_deps(${export_set} "${ARG_NO_PACKAGE}" code dep_names ${targets})
  __px_install_prebuilt(${targets})
  string(APPEND find_deps "${code}")
  if(NOT ARG_NO_PACKAGE)
    __px_system_find_code(code ${targets})
    string(APPEND find_deps "${code}")
  endif()
  string(JOIN ", " names ${names})
  if(dep_names)
    string(JOIN ", " dep_names ${dep_names})
  endif()
  if(ARG_NO_PACKAGE)
    px_log_status("Install rules -> ${names} (NO_PACKAGE: no package for find_package, no headers)")
    __px_setup_package("${dep_names}")
    return()
  elseif(NOT export)
    px_log_status("Install rules -> ${names} (no libs: no package for find_package)")
    __px_setup_package("${dep_names}")
    return()
  endif()

  # A STATIC lib's PRIVATE_DEPS vendor stays in its interface ($<LINK_ONLY>):
  # exported as an empty target (its include dir is the build tree's).
  if(TARGET ${ns}_vendor)
    __px_link_closure(linked "INTERFACE_LINK_LIBRARIES" BUILD_INTERFACE ${targets})
    if(${ns}_vendor IN_LIST linked)
      install(TARGETS ${ns}_vendor EXPORT ${export_set} COMPONENT Development)
    endif()
  endif()
  set(module_info "")
  if(export_modules)
    set(module_info CXX_MODULES_DIRECTORY cxx-modules)
  endif()
  install(EXPORT ${export_set} NAMESPACE ${ns}:: DESTINATION ${cmake_dest} COMPONENT Development ${module_info})

  set(content "@PACKAGE_INIT@\n\n")
  if(export_modules)
    string(APPEND content "if(CMAKE_VERSION VERSION_LESS 3.29)\n"
      "  message(FATAL_ERROR \"${ns}: its libs export C++20 modules, which CMake 3.29+ imports, \"\n"
      "    \"this is CMake \${CMAKE_VERSION}\")\n"
      "endif()\n\n")
  endif()
  if(find_deps)
    string(APPEND content "include(CMakeFindDependencyMacro)\n${find_deps}")
  endif()
  string(APPEND content
    "include(\"\${CMAKE_CURRENT_LIST_DIR}/${export_set}.cmake\")\n"
    "check_required_components(${ns})\n")
  file(WRITE "${config}.in" "${content}")

  include(CMakePackageConfigHelpers)
  configure_package_config_file("${config}.in" "${config}" INSTALL_DESTINATION "${cmake_dest}")
  install(FILES "${config}" DESTINATION "${cmake_dest}" COMPONENT Development)
  if(PROJECT_VERSION)
    write_basic_package_version_file("${config_version}"
      VERSION ${PROJECT_VERSION} COMPATIBILITY ${ARG_COMPATIBILITY})
    install(FILES "${config_version}" DESTINATION "${cmake_dest}" COMPONENT Development)
  endif()

  px_log_status("Export generated (${ns} :: ${names})")
  __px_setup_package("${dep_names}")
endfunction()


#-------------------------------------------------------------------------------
# Internals
#-------------------------------------------------------------------------------

# A nested px project: what the parent's installed exes load, its SHARED and
# MODULE libs (and the SHARED deps they link), with no headers, package or
# CPack (the parent's). A px parent runs these rules only for the libs its
# installed targets need (the nested project is its dep); a plain parent's
# install gets them all.
function(__px_install_nested_runtime)
  get_property(targets GLOBAL PROPERTY __px_export_${PROJECT_NAME})
  __px_drop_no_install(targets ON ${targets})
  set(runtime "")
  foreach(target IN LISTS targets)
    get_target_property(type ${target} TYPE)
    if(type STREQUAL "MODULE_LIBRARY")
      __px_install_module(${target})
    elseif(type STREQUAL "SHARED_LIBRARY")
      install(TARGETS ${target} COMPONENT Runtime
        RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR} COMPONENT Runtime
        LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR} COMPONENT Runtime NAMELINK_COMPONENT Development
        ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR} COMPONENT Development)
    else()
      continue()
    endif()
    list(APPEND runtime ${target})
  endforeach()
  if(NOT runtime)
    return()
  endif()
  __px_install_deps(${PROJECT_NAME}-targets ON code dep_names ${runtime})
  __px_install_prebuilt(${runtime})
  set(names "")
  foreach(target IN LISTS runtime)
    get_target_property(name ${target} EXPORT_NAME)
    list(APPEND names ${name})
  endforeach()
  list(JOIN names ", " names)
  px_log_status("Install rules -> ${names} (nested: runtime only, the libs the parent's exes load)")
endfunction()


# CPack (px package) over the install rules; logs the deps they install.
function(__px_setup_package dep_names)
  if(dep_names)
    px_log_status("Deps installed -> ${dep_names}")
  endif()
  include(${__px_base_dir}/configs/package.cmake)
  list(JOIN CPACK_GENERATOR ", " generators)
  px_log_status("Package -> ${generators} (${CPACK_PACKAGE_DIRECTORY})")
endfunction()


# Installed where it builds, relative to the exes: bin/, or bin/<subdir> for
# one built in a subdir of the exes' dir (bin/plugins). On macOS also into
# each installed GUI bundle (ARGN): <app>.app/Contents/PlugIns/<subdir>, as
# at build (__px_bundle_modules). px's RPATH (to lib/) follows each depth: a
# missing RPATH entry is skipped, so one list serves every copy.
function(__px_install_module target)
  __px_module_subdir(${target} rel)
  set(dests "${CMAKE_INSTALL_BINDIR}/${rel}")
  foreach(exe IN LISTS ARGN)
    __px_bundle_name(${exe} bundle)
    list(APPEND dests "${CMAKE_INSTALL_BINDIR}/${bundle}/Contents/PlugIns/${rel}")
  endforeach()
  set(rpath "")
  foreach(dest IN LISTS dests)
    file(RELATIVE_PATH to_lib "/${dest}" "/${CMAKE_INSTALL_LIBDIR}")
    list(APPEND rpath "${__px_origin}/${to_lib}")
    install(TARGETS ${target} COMPONENT Runtime LIBRARY DESTINATION "${dest}")
  endforeach()
  if(__px_default_rpath)
    set_target_properties(${target} PROPERTIES INSTALL_RPATH "${rpath};${__px_origin}")
  endif()
endfunction()


# A bundle's binary is <app>.app/Contents/MacOS/<app>: px's RPATH to lib/
# from there, not from bin/.
function(__px_bundle_rpath exe)
  __px_bundle_name(${exe} bundle)
  file(RELATIVE_PATH to_lib "/${CMAKE_INSTALL_BINDIR}/${bundle}/Contents/MacOS" "/${CMAKE_INSTALL_LIBDIR}")
  set_target_properties(${exe} PROPERTIES INSTALL_RPATH "${__px_origin}/${to_lib};${__px_origin}")
endfunction()


# NO_INSTALL targets out, and the libs only they link: kept are exes, INSTALL
# libs, libs no other registered target links (tests aren't: a library
# project's libs stay), and everything those link. A NO_INSTALL one an
# installed target needs (in its interface, or a SHARED lib it links) stops
# configure. runtime_only (NO_PACKAGE): only a SHARED lib is needed.
function(__px_drop_no_install out runtime_only)
  set(roots "")
  set(linked "")
  foreach(target IN LISTS ARGN)
    __px_link_closure(closure "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${target})
    list(REMOVE_ITEM closure ${target})
    list(APPEND linked ${closure})
  endforeach()
  foreach(target IN LISTS ARGN)
    get_target_property(no_install ${target} __px_no_install)
    get_target_property(install ${target} __px_install)
    get_target_property(type ${target} TYPE)
    if(NOT no_install AND (install OR type MATCHES "^(EXECUTABLE|MODULE_LIBRARY)$" OR NOT target IN_LIST linked))
      list(APPEND roots ${target})
    endif()
  endforeach()
  __px_link_closure(reached "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${roots})
  set(kept "")
  set(dropped "")
  set(unneeded "")
  foreach(target IN LISTS ARGN)
    get_target_property(no_install ${target} __px_no_install)
    if(no_install)
      list(APPEND dropped ${target})
    elseif(target IN_LIST reached)
      list(APPEND kept ${target})
    else()
      list(APPEND unneeded ${target})
    endif()
  endforeach()
  if(dropped)
    __px_link_closure(interface "INTERFACE_LINK_LIBRARIES" BUILD_INTERFACE ${kept})
    foreach(target IN LISTS dropped)
      get_target_property(type ${target} TYPE)
      if((target IN_LIST interface AND NOT runtime_only) OR (type STREQUAL "SHARED_LIBRARY" AND target IN_LIST reached))
        get_target_property(site ${target} __px_call_site)
        get_target_property(legacy ${target} __px_legacy)
        if(legacy)
          get_target_property(dir ${target} __px_legacy_dir)
          px_log_fatal("${target} (legacy ${dir}, ${site}) isn't installed, but installed targets need it: "
            "px_add_legacy(${dir} INSTALL), or make what links it NO_INSTALL")
        endif()
        px_log_fatal("${target} (${site}) is NO_INSTALL, but installed targets need it: install it too "
          "(drop NO_INSTALL), or make what links it NO_INSTALL as well")
      endif()
    endforeach()
    set(plain "")
    set(legacy_names "")
    foreach(target IN LISTS dropped)
      get_target_property(legacy ${target} __px_legacy)
      if(legacy)
        list(APPEND legacy_names ${target})
      else()
        list(APPEND plain ${target})
      endif()
    endforeach()
    if(plain)
      list(JOIN plain ", " names)
      px_log_status("Not installed (NO_INSTALL) -> ${names}")
    endif()
    if(legacy_names)
      list(JOIN legacy_names ", " names)
      px_log_status("Not installed (legacy, no INSTALL) -> ${names}")
    endif()
  endif()
  if(unneeded)
    list(JOIN unneeded ", " names)
    px_log_status("Not installed (only NO_INSTALL targets link them: INSTALL keeps one) -> ${names}")
  endif()
  set(${out} ${kept} PARENT_SCOPE)
endfunction()


# NO_PACKAGE: STATIC and HEADER_ONLY libs are inside what links them.
function(__px_drop_link_only out)
  set(kept "")
  set(dropped "")
  foreach(target IN LISTS ARGN)
    get_target_property(type ${target} TYPE)
    if(type MATCHES "^(STATIC|INTERFACE)_LIBRARY$")
      list(APPEND dropped ${target})
    else()
      list(APPEND kept ${target})
    endif()
  endforeach()
  if(dropped)
    list(JOIN dropped ", " names)
    px_log_status("Not installed (NO_PACKAGE: linked into what uses them) -> ${names}")
  endif()
  set(${out} ${kept} PARENT_SCOPE)
endfunction()


function(__px_register_export name)
  set_property(GLOBAL APPEND PROPERTY __px_export_${PROJECT_NAME} ${name})
endfunction()


# The sources the lib's stubs forward to, at the paths the stubs have.
function(__px_install_headers target prefix)
  get_target_property(dir ${target} SOURCE_DIR)
  # A lib without headers: an empty list unsets the property.
  get_property(headers TARGET ${target} PROPERTY __px_headers)
  foreach(header IN LISTS headers)
    file(RELATIVE_PATH rel "${dir}" "${header}")
    get_filename_component(sub "${rel}" DIRECTORY)
    install(FILES "${header}" DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/${prefix}/${sub} COMPONENT Development)
  endforeach()
  get_target_property(export_header ${target} __px_export_header)
  if(export_header)
    install(FILES "${export_header}" DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}/${prefix} COMPONENT Development)
  endif()
endfunction()


# Each dep through its own install rules, run from its build dir (patches,
# OPTIONS and build type kept), or px-installed headers. runtime_only: the
# SHARED ones only. A dep's rules name components of their own, or none, so
# it goes whole into one: Runtime when it has a SHARED lib the installed
# targets load, else Development.
function(__px_install_deps export_set runtime_only out_find out_names)
  __px_needed_deps(interface runtime "${runtime_only}" ${ARGN})
  set(find "")
  set(names "")
  set(done "")
  # By repo, not import: one of its targets may be SHARED, another not.
  set(runtime_scripts "")
  __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${ARGN})
  foreach(item IN LISTS linked)
    get_target_property(type ${item} TYPE)
    get_property(wrapper GLOBAL PROPERTY __px_dep_of_${item})
    if(type STREQUAL "SHARED_LIBRARY" AND wrapper)
      get_target_property(script ${wrapper} __px_dep_install_script)
      list(APPEND runtime_scripts "${script}")
    endif()
  endforeach()
  foreach(wrapper IN LISTS interface runtime)
    get_target_property(name ${wrapper} __px_dep_name)
    get_target_property(real ${wrapper} __px_dep_real)
    get_target_property(script ${wrapper} __px_dep_install_script)
    get_target_property(build_type ${wrapper} __px_dep_build_type)
    get_target_property(headers ${wrapper} __px_dep_headers)
    get_target_property(only ${wrapper} __px_dep_headers_only)
    if(NOT only)
      set(only "")
    endif()
    list(APPEND names ${name})
    set(public OFF)
    if(wrapper IN_LIST interface)
      set(public ON)
      install(TARGETS ${wrapper} EXPORT ${export_set} COMPONENT Development)
    endif()

    # Several imports may share a dep (same URL).
    if(real)
      set(key "${script}")
    else()
      list(JOIN only "|" key)
      set(key "${headers}|${key}")
    endif()
    if(NOT key IN_LIST done)
      list(APPEND done "${key}")
      if(real)
        set(component Development)
        if(script IN_LIST runtime_scripts)
          set(component Runtime)
        endif()
        get_target_property(source ${wrapper} __px_dep_source)
        __px_build_installed("${source}")
        __px_install_dep_script("${script}" "${build_type}" ${component})
      else()
        __px_install_dep_headers("${headers}" ${only})
      endif()
    endif()

    if(real AND public)
      __px_find_dependency_code(code ${wrapper})
      string(FIND "${find}" "${code}" pos)
      if(pos EQUAL -1)
        string(APPEND find "${code}")
      endif()
    endif()
  endforeach()
  set(${out_find} "${find}" PARENT_SCOPE)
  set(${out_names} ${names} PARENT_SCOPE)
endfunction()


# The runtime files (DLL, .so, .dylib) of the shared prebuilt libs installed
# targets link, next to them: lib/ is on installed exes' RPATH. Off Windows
# with their version symlinks: LIB often names libx.so, the exe needs the
# soname (libx.so.1).
function(__px_install_prebuilt)
  __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${ARGN})
  set(shared "")
  foreach(item IN LISTS linked)
    get_property(prebuilt TARGET ${item} PROPERTY __px_prebuilt)
    get_target_property(type ${item} TYPE)
    if(prebuilt AND type STREQUAL "SHARED_LIBRARY")
      list(APPEND shared ${item})
    endif()
  endforeach()
  if(NOT shared)
    return()
  endif()
  if(WIN32)
    install(IMPORTED_RUNTIME_ARTIFACTS ${shared} RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR} COMPONENT Runtime)
  else()
    foreach(item IN LISTS shared)
      get_target_property(file ${item} IMPORTED_LOCATION)
      cmake_path(GET file PARENT_PATH dir)
      cmake_path(GET file STEM stem)
      file(GLOB files "${dir}/${stem}.*")
      list(FILTER files INCLUDE REGEX "\\.(so(\\.[0-9.]+)?|([0-9.]+\\.)?dylib)$")
      install(FILES ${files} DESTINATION ${CMAKE_INSTALL_LIBDIR} COMPONENT Runtime)
    endforeach()
  endif()
  list(JOIN shared ", " shared)
  px_log_status("Prebuilt runtime files installed -> ${shared}")
endfunction()


# out_interface: consumers link them (static libs' $<LINK_ONLY:> included);
# none when runtime_only. out_runtime: the other SHARED deps, for their
# runtime files.
function(__px_needed_deps out_interface out_runtime runtime_only)
  set(interface "")
  if(NOT runtime_only)
    __px_link_closure(interface "INTERFACE_LINK_LIBRARIES" BUILD_INTERFACE ${ARGN})
    list(FILTER interface INCLUDE REGEX "^__px_dep_")
  endif()
  __px_link_closure(linked "LINK_LIBRARIES;INTERFACE_LINK_LIBRARIES" INSTALL_INTERFACE ${ARGN})
  set(runtime "")
  foreach(item IN LISTS linked)
    get_target_property(type ${item} TYPE)
    get_property(wrapper GLOBAL PROPERTY __px_dep_of_${item})
    if(type STREQUAL "SHARED_LIBRARY" AND wrapper AND NOT wrapper IN_LIST interface)
      list(APPEND runtime ${wrapper})
    endif()
  endforeach()
  set(${out_interface} ${interface} PARENT_SCOPE)
  set(${out_runtime} ${runtime} PARENT_SCOPE)
endfunction()


# A dep's targets are built when something uses them, but its rules install all
# they name (zlib: a shared and a static one), and fail on a missing file: those
# are built with the project. CMake doesn't tell what's installed: read from the
# install(TARGETS) calls in its CMakeLists.txt and what they include(), whatever
# if() they are in. Only what the dep's own build makes: not EXCLUDE_FROM_ALL
# ones. Also the add_custom_target(<name> ALL DEPENDS <files>) of a dir that
# installs files its build generates (man pages); not one with a COMMAND of its
# own (a check, a formatter), which would run at each build. One not seen (a call in a function) fails in the install, naming the file.
function(__px_build_installed dir)
  __px_dep_all_targets(targets "${dir}")
  __px_installed_names(names "${dir}")
  foreach(target IN LISTS names)
    if(NOT target IN_LIST targets)
      continue()
    endif()
    get_target_property(excluded ${target} EXCLUDE_FROM_ALL)
    if(excluded)
      continue()
    endif()
    if(NOT TARGET px_installed_deps)
      add_custom_target(px_installed_deps ALL)
    endif()
    add_dependencies(px_installed_deps ${target})
  endforeach()
endfunction()


# The targets of a dep's dir and those below, but in dirs it leaves out.
function(__px_dep_all_targets out dir)
  get_property(all DIRECTORY "${dir}" PROPERTY BUILDSYSTEM_TARGETS)
  get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
  foreach(subdir IN LISTS subdirs)
    get_property(excluded DIRECTORY "${subdir}" PROPERTY EXCLUDE_FROM_ALL)
    if(NOT excluded)
      __px_dep_all_targets(more "${subdir}")
      list(APPEND all ${more})
    endif()
  endforeach()
  set(${out} "${all}" PARENT_SCOPE)
endfunction()


function(__px_installed_names out dir)
  set(names "")
  set(generates OFF)
  set(makers "")
  set(pending "${dir}/CMakeLists.txt")
  set(seen "")
  while(pending)
    list(POP_FRONT pending file)
    if(file IN_LIST seen OR NOT EXISTS "${file}" OR IS_DIRECTORY "${file}")
      continue()
    endif()
    list(APPEND seen "${file}")
    file(READ "${file}" text)
    # Not list syntax: ';' and '[' would join or split elements.
    string(REGEX REPLACE "#[^\n]*" "" text "${text}")
    string(REGEX REPLACE "[][;\"]" " " text "${text}")
    string(REGEX MATCHALL "[A-Za-z_]+[ \t]*\\([^()]*" calls "${text}")
    set(loops "")
    foreach(call IN LISTS calls)
      string(REGEX MATCH "^[A-Za-z_]+" command "${call}")
      string(TOLOWER "${command}" command)
      string(REGEX REPLACE "^[^(]*\\(" "" call "${call}")
      string(REGEX MATCHALL "[^ \t\r\n]+" args "${call}")
      list(LENGTH args count)
      if(command STREQUAL "include" AND count GREATER 0)
        list(GET args 0 arg)
        __px_expand(arg "${dir}" "${arg}" "")
        cmake_path(ABSOLUTE_PATH arg BASE_DIRECTORY "${dir}" NORMALIZE)
        list(APPEND pending "${arg}")
      elseif(command STREQUAL "foreach" AND count GREATER 1)
        # <name>=<item> <item>, for the calls after it. IN LISTS: their items.
        list(POP_FRONT args name)
        set(items "")
        set(lists OFF)
        foreach(arg IN LISTS args)
          if(arg STREQUAL "LISTS")
            set(lists ON)
          elseif(arg STREQUAL "ITEMS")
            set(lists OFF)
          elseif(NOT arg STREQUAL "IN")
            if(lists)
              set(arg "\${${arg}}")
            endif()
            __px_expand(arg "${dir}" "${arg}" "${loops}")
            list(APPEND items ${arg})
          endif()
        endforeach()
        list(JOIN items " " items)
        list(PREPEND loops "${name}=${items}")
      elseif(command STREQUAL "add_custom_target" AND "${args}" MATCHES "^[^;]+;ALL(;(DEPENDS|COMMENT|VERBATIM|SOURCES|WORKING_DIRECTORY);|$)"
          AND NOT "COMMAND" IN_LIST args)
        list(GET args 0 arg)
        __px_expand(arg "${dir}" "${arg}" "${loops}")
        list(APPEND makers ${arg})
      elseif(command STREQUAL "install" AND "${args}" MATCHES "^(FILES|PROGRAMS);")
        list(POP_FRONT args)
        foreach(arg IN LISTS args)
          if(generates OR arg MATCHES "^(TYPE|DESTINATION|PERMISSIONS|CONFIGURATIONS|COMPONENT|RENAME|OPTIONAL|EXCLUDE_FROM_ALL)$")
            break()
          endif()
          __px_expand(arg "${dir}" "${arg}" "${loops}")
          foreach(file IN LISTS arg)
            cmake_path(ABSOLUTE_PATH file BASE_DIRECTORY "${dir}" NORMALIZE)
            get_property(generated SOURCE "${file}" DIRECTORY "${dir}" PROPERTY GENERATED)
            if(generated)
              set(generates ON)
              break()
            endif()
          endforeach()
        endforeach()
      elseif(command STREQUAL "install" AND "${args}" MATCHES "^TARGETS;")
        list(POP_FRONT args)
        foreach(arg IN LISTS args)
          if(arg MATCHES "^(EXPORT|RUNTIME_DEPENDENCIES|RUNTIME_DEPENDENCY_SET|ARCHIVE|LIBRARY|RUNTIME|OBJECTS|FRAMEWORK|BUNDLE|PRIVATE_HEADER|PUBLIC_HEADER|RESOURCE|FILE_SET|INCLUDES|DESTINATION|COMPONENT|OPTIONAL)$")
            break()
          endif()
          __px_expand(arg "${dir}" "${arg}" "${loops}")
          list(APPEND names ${arg})
        endforeach()
      endif()
    endforeach()
  endwhile()
  if(generates)
    list(APPEND names ${makers})
  endif()
  get_property(subdirs DIRECTORY "${dir}" PROPERTY SUBDIRECTORIES)
  foreach(subdir IN LISTS subdirs)
    get_property(excluded DIRECTORY "${subdir}" PROPERTY EXCLUDE_FROM_ALL)
    if(NOT excluded) # else its rules aren't in its parent's
      __px_installed_names(more "${subdir}")
      list(APPEND names ${more})
    endif()
  endforeach()
  list(REMOVE_DUPLICATES names)
  set(${out} "${names}" PARENT_SCOPE)
endfunction()


# text's ${variables} as dir has them, inside out (${a_${b}}). One in loops
# (<name>=<item> <item>) gives a text per item.
function(__px_expand out dir text loops)
  set(result "")
  set(pending "${text}")
  foreach(step RANGE 200)
    list(LENGTH pending count)
    if(count EQUAL 0)
      break()
    endif()
    list(POP_FRONT pending item)
    if(NOT item MATCHES "\\\${([A-Za-z0-9_.-]+)}")
      list(APPEND result "${item}")
      continue()
    endif()
    set(name "${CMAKE_MATCH_1}")
    set(looped OFF)
    foreach(loop IN LISTS loops)
      if(loop MATCHES "^${name}=(.*)$")
        set(looped ON)
        separate_arguments(items UNIX_COMMAND "${CMAKE_MATCH_1}")
        foreach(value IN LISTS items)
          string(REPLACE "\${${name}}" "${value}" one "${item}")
          list(APPEND pending "${one}")
        endforeach()
        break()
      endif()
    endforeach()
    if(NOT looped)
      if(name STREQUAL "CMAKE_CURRENT_LIST_DIR")
        set(value "${dir}")
      else()
        get_directory_property(value DIRECTORY "${dir}" DEFINITION ${name})
      endif()
      string(REPLACE "\${${name}}" "${value}" one "${item}")
      list(APPEND pending ${one})
    endif()
  endforeach()
  set(${out} "${result}" PARENT_SCOPE)
endfunction()


# Under the dep's build type: install(EXPORT) rules match the config name, so
# a Debug install of a Release dep would skip its targets file. The component
# asked for is px's: cleared, or the dep's own rules would all be skipped.
function(__px_install_dep_script script build_type component)
  set(config "")
  if(build_type)
    set(config "set(CMAKE_INSTALL_CONFIG_NAME ${build_type})\n  ")
  endif()
  # Each script falls back to COMPONENT, then to the -D (a cache entry) of
  # `cmake --install --component`: cleared too. Variables of its own per
  # script: a nested px project's runs others.
  string(SHA1 id "${script}")
  string(SUBSTRING ${id} 0 8 id)
  install(CODE "set(__px_config_${id} \"\${CMAKE_INSTALL_CONFIG_NAME}\")
  set(__px_install_component_${id} \"\${CMAKE_INSTALL_COMPONENT}\")
  set(__px_component_${id} \"\${COMPONENT}\")
  unset(CMAKE_INSTALL_COMPONENT CACHE)
  set(CMAKE_INSTALL_COMPONENT \"\")
  set(COMPONENT \"\")
  ${config}include(\"${script}\")
  set(CMAKE_INSTALL_CONFIG_NAME \"\${__px_config_${id}}\")
  set(CMAKE_INSTALL_COMPONENT \"\${__px_install_component_${id}}\")
  set(COMPONENT \"\${__px_component_${id}}\")" COMPONENT ${component})
endfunction()


# The headers in root, relative to it, but its tests', examples'...
function(__px_headers_below out root)
  set(not_api "(^|/)(\\.git|tests?|examples?|demos?|docs?|bench(mark)?s?)/")
  __px_ext_patterns(patterns "${root}" ${__px_header_exts})
  file(GLOB_RECURSE files RELATIVE "${root}" ${patterns})
  list(FILTER files EXCLUDE REGEX "${not_api}")
  # Public headers without an extension (Eigen/Dense), told from a README or a
  # script by what they hold.
  file(GLOB_RECURSE others RELATIVE "${root}" "${root}/*")
  list(FILTER others EXCLUDE REGEX "${not_api}|\\.[^/]*$")
  foreach(file IN LISTS others)
    file(READ "${root}/${file}" text LIMIT 65536)
    if(NOT text MATCHES "^#!" AND text MATCHES "(^|\n)[ \t]*#(include[ \t]*[<\"]|pragma once|ifndef |define )")
      list(APPEND files "${file}")
    endif()
  endforeach()
  set(${out} "${files}" PARENT_SCOPE)
endfunction()


# INCLUDE_DIR may be the repo root: non-API dirs dropped. Per file, as
# install(DIRECTORY FILES_MATCHING) also creates every other dir, empty.
function(__px_install_dep_headers root)
  set(files "")
  if(ARGN)
    # INSTALL_HEADERS <dir or file>...: a file as it is, a dir's headers.
    foreach(item IN LISTS ARGN)
      string(REGEX REPLACE "/+$" "" item "${item}")
      if(IS_DIRECTORY "${root}/${item}")
        __px_headers_below(more "${root}/${item}")
        if(NOT more)
          px_log_fatal("INSTALL_HEADERS ${item}: no header in ${root}/${item}")
        endif()
        list(TRANSFORM more PREPEND "${item}/")
        list(APPEND files ${more})
      else()
        list(APPEND files "${item}")
      endif()
    endforeach()
    list(REMOVE_DUPLICATES files)
  else()
    __px_headers_below(files "${root}")
  endif()
  set(dirs "")
  foreach(file IN LISTS files)
    cmake_path(GET file PARENT_PATH dir)
    # Empty items vanish from lists: the root is ".".
    if(dir STREQUAL "")
      set(dir .)
    endif()
    string(MAKE_C_IDENTIFIER "files_${dir}" key)
    list(APPEND ${key} "${root}/${file}")
    list(APPEND dirs "${dir}")
  endforeach()
  list(REMOVE_DUPLICATES dirs)
  foreach(dir IN LISTS dirs)
    string(MAKE_C_IDENTIFIER "files_${dir}" key)
    # NORMAL_PATH: "include/." would trip CMP0177.
    cmake_path(APPEND CMAKE_INSTALL_INCLUDEDIR ${dir} OUTPUT_VARIABLE dest)
    cmake_path(NORMAL_PATH dest)
    install(FILES ${${key}} DESTINATION ${dest} COMPONENT Development)
  endforeach()
endfunction()


# HINTS: the bundled copy wins over others on the consumer's path. A compiled
# dep the consumer already loaded wins anyway; another version would link
# mismatched, so stop.
function(__px_find_dependency_code out wrapper)
  get_target_property(package ${wrapper} __px_dep_package)
  get_target_property(version ${wrapper} __px_dep_version)
  get_target_property(type ${wrapper} __px_dep_type)
  # Numbers alone, all find_package takes: 8.11.0-DEV, 1.2.0-rc1.
  if(NOT version MATCHES "^[0-9]+(\\.[0-9]+)?(\\.[0-9]+)?(\\.[0-9]+)?")
    set(version "")
  else()
    set(version "${CMAKE_MATCH_0}")
  endif()
  string(STRIP "${package} ${version}" args)
  set(code "find_dependency(${args} CONFIG HINTS \"\${PACKAGE_PREFIX_DIR}\")\n")
  if(version AND NOT type STREQUAL "INTERFACE_LIBRARY")
    string(PREPEND code
      "if(DEFINED ${package}_VERSION AND NOT ${package}_VERSION VERSION_EQUAL ${version})\n"
      "  message(FATAL_ERROR \"${PROJECT_NAME} was built with ${package} ${version}, but ${package} "
      "\${${package}_VERSION} is already loaded (\${${package}_DIR}): use ${version}, "
      "or find_package(${PROJECT_NAME}) before ${package}\")\n"
      "endif()\n")
  endif()
  set(${out} "${code}" PARENT_SCOPE)
endfunction()


# find_dependency for the px_find_dependency packages installed targets'
# interfaces link (static libs' $<LINK_ONLY:> too): one per package, its
# highest VERSION, every component asked for.
function(__px_system_find_code out)
  __px_link_closure(linked "INTERFACE_LINK_LIBRARIES" BUILD_INTERFACE ${ARGN})
  set(packages "")
  foreach(item IN LISTS linked)
    get_property(info GLOBAL PROPERTY __px_system_${item})
    if(NOT info)
      continue()
    endif()
    string(REPLACE "|" ";" info "${info}")
    list(GET info 0 package)
    list(GET info 1 version)
    list(GET info 2 components)
    string(MAKE_C_IDENTIFIER "${package}" key)
    if(NOT package IN_LIST packages)
      list(APPEND packages ${package})
      set(version_${key} "")
      set(components_${key} "")
    endif()
    if(version AND (NOT version_${key} OR version VERSION_GREATER version_${key}))
      set(version_${key} ${version})
    endif()
    string(REPLACE "," ";" components "${components}")
    list(APPEND components_${key} ${components})
  endforeach()
  set(code "")
  foreach(package IN LISTS packages)
    string(MAKE_C_IDENTIFIER "${package}" key)
    set(args "${package}")
    if(version_${key})
      string(APPEND args " ${version_${key}}")
    endif()
    if(components_${key})
      list(REMOVE_DUPLICATES components_${key})
      list(JOIN components_${key} " " components)
      string(APPEND args " COMPONENTS ${components}")
    endif()
    string(APPEND code "find_dependency(${args})\n")
  endforeach()
  if(packages)
    list(JOIN packages ", " packages)
    px_log_status("System packages -> ${packages} (find_dependency in the package config)")
  endif()
  set(${out} "${code}" PARENT_SCOPE)
endfunction()


# A sanitizer build installs (consumers can test with it), but its libs carry
# the runtime and link flags (PUBLIC) to whatever links them: a warning when
# installing or packaging it, not on every configure.
function(__px_warn_sanitized_install)
  set(sanitizers "")
  set(flags "")
  foreach(check ASAN UBSAN TSAN MSAN LSAN)
    if(PX_ENABLE_${check})
      string(TOLOWER ${check} check)
      list(APPEND sanitizers ${check})
      list(APPEND flags --no-${check})
    endif()
  endforeach()
  if(NOT sanitizers)
    return()
  endif()
  list(JOIN sanitizers ", " sanitizers)
  list(JOIN flags " " flags)
  px_log_status("Sanitizers -> ${sanitizers}: installing or packaging this build warns")
  install(CODE "message(WARNING [[px: this build has ${sanitizers} on. Its libs bring the sanitizer runtime and link flags to whatever links them: fine for testing, not to ship. Install or package a build without them for that (px build ${flags}).]])" ALL_COMPONENTS)
endfunction()
