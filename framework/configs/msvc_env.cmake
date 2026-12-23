# Visual Studio's compiler environment, for Ninja (and Makefiles) on Windows
# from any shell: what vcvarsall.bat sets (cl, link, rc, mt on PATH; INCLUDE,
# LIB, LIBPATH), captured once per build dir before project() finds the
# compiler. The configure process gets it in its environment (compiler
# checks, try_compile); the build gets it baked in, as Ninja runs from
# whatever shell `cmake --build` is in: INCLUDE as the languages' standard
# include dirs (system ones, as INCLUDE is), LIB/LIBPATH as /LIBPATH: link
# flags.
#
# Only when it's needed and wanted: a Windows host, not a Visual Studio
# generator (it sets this up itself), no compiler loaded yet (top level,
# first configure or a reconfigure), INCLUDE unset (not a Developer prompt),
# and cl or clang-cl chosen (CMAKE_<LANG>_COMPILER, else CC/CXX), or nothing
# chosen and no compiler CMake would take on PATH. -D PX_MSVC_ENV=OFF: never.
# Targets the host's architecture (x64, arm64, x86); others: a Developer
# prompt for them, or a Visual Studio generator.

include_guard(GLOBAL)

# What's kept of vcvarsall's environment: path lists, then plain values.
macro(__px_msvc_env_names)
  set(lists INCLUDE LIB LIBPATH PATH)
  set(values VCINSTALLDIR VCToolsInstallDir VCToolsVersion VSINSTALLDIR VisualStudioVersion
    WindowsSdkDir WindowsSDKVersion WindowsSdkBinPath UniversalCRTSdkDir UCRTVersion VSCMD_ARG_TGT_ARCH)
endmacro()


function(__px_msvc_env)
  if(NOT CMAKE_HOST_WIN32 OR CMAKE_GENERATOR MATCHES "^Visual Studio"
      OR CMAKE_C_COMPILER_LOADED OR CMAKE_CXX_COMPILER_LOADED
      OR (DEFINED PX_MSVC_ENV AND NOT PX_MSVC_ENV))
    return()
  endif()
  set(__px_msvc_env_used OFF CACHE INTERNAL "")

  set(chosen "")
  foreach(lang C CXX)
    set(compiler "${CMAKE_${lang}_COMPILER}")
    if(NOT compiler)
      set(env_name CC)
      if(lang STREQUAL "CXX")
        set(env_name CXX)
      endif()
      set(compiler "$ENV{${env_name}}")
    endif()
    if(compiler)
      cmake_path(GET compiler STEM name)
      string(TOLOWER "${name}" name)
      list(APPEND chosen ${name})
    endif()
  endforeach()
  if(chosen)
    foreach(name IN LISTS chosen)
      if(NOT name MATCHES "^(cl|clang-cl)$")
        return()
      endif()
    endforeach()
  else()
    # CMake takes the first of these on PATH (MinGW's g++ included).
    find_program(any_compiler NAMES c++ g++ cl clang++ clang-cl icx NAMES_PER_DIR NO_CACHE)
    if(any_compiler)
      return()
    endif()
  endif()
  if(NOT "$ENV{INCLUDE}" STREQUAL "")
    return()
  endif()

  if(NOT __px_msvc_env_vcvarsall)
    __px_msvc_capture()
  elseif(NOT IS_DIRECTORY "${__px_msvc_env_check}")
    px_log_fatal("Visual Studio's compiler environment this build dir took from ${__px_msvc_env_vcvarsall} "
      "is gone (${__px_msvc_env_check}: VS updated or removed): configure it again with --fresh.")
  endif()

  set(__px_msvc_env_used ON CACHE INTERNAL "")
  __px_msvc_env_names()

  # The configure process: CMake's compiler search and checks.
  foreach(name IN LISTS lists values)
    if(NOT DEFINED __px_msvc_env_${name})
      continue()
    endif()
    set(value "${__px_msvc_env_${name}}")
    if(name IN_LIST lists)
      list(TRANSFORM value REPLACE "/" "\\\\")
      if(NOT "$ENV{${name}}" STREQUAL "")
        list(APPEND value "$ENV{${name}}")
      endif()
      # VS's clang-cl, which vcvarsall may leave off PATH: last, so another wins.
      if(name STREQUAL "PATH" AND "clang-cl" IN_LIST chosen)
        set(llvm_x64 x64/bin)
        set(llvm_arm64 ARM64/bin)
        set(llvm_x86 bin)
        cmake_path(APPEND_STRING __px_msvc_env_vcvarsall "/../../../Tools/Llvm/${llvm_${__px_msvc_env_arch}}" OUTPUT_VARIABLE llvm)
        cmake_path(NORMAL_PATH llvm)
        if(IS_DIRECTORY "${llvm}")
          cmake_path(NATIVE_PATH llvm llvm)
          list(APPEND value "${llvm}")
        endif()
      endif()
    endif()
    set(ENV{${name}} "${value}")
  endforeach()

  # The build: Ninja runs from the shell `cmake --build` is in.
  foreach(lang C CXX RC)
    set(CMAKE_${lang}_STANDARD_INCLUDE_DIRECTORIES ${CMAKE_${lang}_STANDARD_INCLUDE_DIRECTORIES}
      ${__px_msvc_env_INCLUDE} PARENT_SCOPE)
  endforeach()
  set(flags "")
  foreach(dir IN LISTS __px_msvc_env_LIB __px_msvc_env_LIBPATH)
    string(APPEND flags " \"/LIBPATH:${dir}\"")
  endforeach()
  foreach(kind EXE SHARED MODULE)
    set(CMAKE_${kind}_LINKER_FLAGS_INIT "${CMAKE_${kind}_LINKER_FLAGS_INIT}${flags}" PARENT_SCOPE)
  endforeach()
endfunction()


# vswhere (VS 2017 and later, any edition, Build Tools too) finds the newest
# VS with the host's C++ tools; vcvarsall's environment minus the current one
# goes into INTERNAL cache entries: lists as the entries it added, others as
# they are.
function(__px_msvc_capture)
  __px_msvc_env_names()
  set(arch "$ENV{PROCESSOR_ARCHITEW6432}")
  if(NOT arch)
    set(arch "$ENV{PROCESSOR_ARCHITECTURE}")
  endif()
  string(TOUPPER "${arch}" arch)
  if(arch STREQUAL "ARM64")
    set(arch arm64)
    set(component Microsoft.VisualStudio.Component.VC.Tools.ARM64)
  elseif(arch STREQUAL "X86")
    set(arch x86)
    set(component Microsoft.VisualStudio.Component.VC.Tools.x86.x64)
  else()
    set(arch x64)
    set(component Microsoft.VisualStudio.Component.VC.Tools.x86.x64)
  endif()

  set(program_files_x86 "ProgramFiles(x86)")
  set(vs "")
  find_program(vswhere vswhere NO_CACHE
    HINTS "$ENV{${program_files_x86}}/Microsoft Visual Studio/Installer" "$ENV{ProgramFiles}/Microsoft Visual Studio/Installer")
  if(vswhere)
    execute_process(COMMAND "${vswhere}" -latest -products * -requires ${component} -property installationPath
      OUTPUT_VARIABLE vs
      OUTPUT_STRIP_TRAILING_WHITESPACE
      ERROR_QUIET)
    string(REGEX REPLACE "[\r\n].*" "" vs "${vs}")
    file(TO_CMAKE_PATH "${vs}" vs)
  endif()
  set(vcvarsall "${vs}/VC/Auxiliary/Build/vcvarsall.bat")
  if(NOT vs OR NOT EXISTS "${vcvarsall}")
    px_log_fatal("No compiler environment: Ninja on Windows needs Visual Studio's (cl, its headers and "
      "libraries), and no Visual Studio with C++ tools for ${arch} was found (vswhere). Install VS or its "
      "Build Tools with \"Desktop development with C++\"; or configure from a Developer prompt, or name "
      "another compiler (-D CMAKE_CXX_COMPILER=..., CXX).")
  endif()

  # A script of its own: cmd's quoting of a path with spaces and && in one
  # command line is fragile.
  set(script "${CMAKE_BINARY_DIR}/CMakeFiles/px_vcvarsall.bat")
  cmake_path(NATIVE_PATH vcvarsall native)
  file(WRITE "${script}" "@call \"${native}\" ${arch} >nul\r\n@if errorlevel 1 exit /b 1\r\n@set\r\n")
  cmake_path(NATIVE_PATH script native_script)
  execute_process(COMMAND cmd /d /c "${native_script}"
    OUTPUT_VARIABLE out
    ERROR_VARIABLE err
    RESULT_VARIABLE rc)
  set(out "\n${out}")
  if(rc OR NOT out MATCHES "\nINCLUDE=[^\r\n]")
    string(STRIP "${err}" err)
    px_log_fatal("${vcvarsall} ${arch} failed (exit ${rc}): ${err}")
  endif()

  foreach(name IN LISTS lists values)
    # Windows names are case-insensitive: cmd's `set` says Path.
    set(pattern "${name}")
    if(name STREQUAL "PATH")
      set(pattern "PATH|Path|path")
    endif()
    if(NOT out MATCHES "\n(${pattern})=([^\r\n]*)")
      continue()
    endif()
    set(value "${CMAKE_MATCH_2}")
    if(name IN_LIST lists)
      file(TO_CMAKE_PATH "${value}" value)
      file(TO_CMAKE_PATH "$ENV{${name}}" before)
      list(REMOVE_ITEM value ${before} "")
      list(REMOVE_DUPLICATES value)
    elseif("$ENV{${name}}" STREQUAL "${value}")
      continue()
    endif()
    set(__px_msvc_env_${name} "${value}" CACHE INTERNAL "")
  endforeach()
  list(GET __px_msvc_env_INCLUDE 0 check)
  set(__px_msvc_env_check "${check}" CACHE INTERNAL "")
  set(__px_msvc_env_vcvarsall "${vcvarsall}" CACHE INTERNAL "")
  set(__px_msvc_env_arch "${arch}" CACHE INTERNAL "")
endfunction()
