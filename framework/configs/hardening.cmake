# Hardening of own targets (PX_ENABLE_HARDENING): checks that abort on a
# memory bug (buffer overflow, smashed stack) instead of running on corrupted
# memory. The standard library's bounds checks (PX_ENABLE_STL_ASSERTIONS) are
# on in Debug only unless asked: they abort on latent bugs that seemed to work.
# MSVC needs nothing here: /GS, /DYNAMICBASE and /NXCOMPAT are its defaults.

set(__px_hardening_compile "")
set(__px_hardening_link "")
if(PX_ENABLE_HARDENING AND NOT MSVC)
  include(CheckCXXCompilerFlag)
  include(CheckLinkerFlag)
  set(CMAKE_REQUIRED_QUIET ON)
  # Probed: they depend on the compiler version and the target arch
  # (-fcf-protection x86 only, -mbranch-protection AArch64 only). -Werror:
  # Clang only warns about one it ignores (AppleClang arm64:
  # -fstack-clash-protection), which CMake's C++ probe takes as supported.
  # First all of x86's at once, with the two checks below: a pass answers each
  # (its cache entry), six checks in the time of one. Any warning or error:
  # each on its own.
  if(NOT DEFINED __px_link_relro_now AND NOT __px_san_flags AND NOT WIN32)
    include(CheckCXXSourceCompiles)
    block()
      set(CMAKE_REQUIRED_FLAGS "-Werror -fstack-protector-strong -fstack-clash-protection -fcf-protection=full")
      string(APPEND CMAKE_REQUIRED_FLAGS " -O2 -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=3")
      set(CMAKE_REQUIRED_LINK_OPTIONS "LINKER:-z,relro,-z,now")
      check_cxx_source_compiles("#include <cstdio>\nint main() { std::puts(\"\"); }" __px_hardening_all
        FAIL_REGEX "[Ww]arning|[Ii]gnor|[Uu]nsupported|[Uu]nknown|[Uu]nrecogni")
      if(__px_hardening_all)
        foreach(ok __px_cxx_werror_fstack_protector_strong __px_cxx_werror_fstack_clash_protection
            __px_cxx_werror_fcf_protection_full __px_link_relro_now __px_fortify_3)
          set(${ok} 1 CACHE INTERNAL "Test ${ok}")
        endforeach()
        # AArch64's: never next to -fcf-protection.
        set(ok __px_cxx_werror_mbranch_protection_standard)
        set(${ok} "" CACHE INTERNAL "Test ${ok}")
      endif()
      unset(__px_hardening_all CACHE)
    endblock()
  endif()
  set(CMAKE_REQUIRED_FLAGS -Werror)
  foreach(__flag -fstack-protector-strong -fstack-clash-protection -fcf-protection=full -mbranch-protection=standard)
    string(MAKE_C_IDENTIFIER "__px_cxx_werror${__flag}" __ok)
    check_cxx_compiler_flag(${__flag} ${__ok})
    if(${__ok})
      list(APPEND __px_hardening_compile ${__flag})
    endif()
  endforeach()
  unset(CMAKE_REQUIRED_FLAGS)
  # Relocations read-only after startup (ELF only).
  check_linker_flag(CXX "LINKER:-z,relro,-z,now" __px_link_relro_now)
  if(__px_link_relro_now)
    list(APPEND __px_hardening_link "LINKER:-z,relro,-z,now")
  endif()
  unset(CMAKE_REQUIRED_QUIET)

  # Sanitizers replace these checks (ASan intercepts the same calls; MSan
  # reports the fortified ones). Needs optimization; -U: some toolchains
  # predefine it (Ubuntu, Arch), and a redefinition warns. MinGW's needs
  # libssp linked by hand. Level 3 where the C library takes it without a
  # warning (glibc 2.34+ warns with GCC < 12, Ubuntu 22.04's), else 2.
  if(NOT __px_san_flags AND NOT WIN32)
    include(CheckCXXSourceCompiles)
    set(CMAKE_REQUIRED_QUIET ON)
    set(CMAKE_REQUIRED_FLAGS "-O2 -Werror -U_FORTIFY_SOURCE -D_FORTIFY_SOURCE=3")
    check_cxx_source_compiles("#include <cstdio>\nint main() { std::puts(\"\"); }" __px_fortify_3)
    unset(CMAKE_REQUIRED_FLAGS)
    unset(CMAKE_REQUIRED_QUIET)
    set(__fortify 2)
    if(__px_fortify_3)
      set(__fortify 3)
    endif()
    list(APPEND __px_hardening_compile $<$<NOT:$<CONFIG:Debug>>:-U_FORTIFY_SOURCE;-D_FORTIFY_SOURCE=${__fortify}>)
  endif()
endif()

set(__px_stl_assertions _GLIBCXX_ASSERTIONS _LIBCPP_HARDENING_MODE=_LIBCPP_HARDENING_MODE_FAST)

function(__px_setup_hardening project_name)

  if(NOT PX_ENABLE_HARDENING)
    return()
  endif()

  target_compile_options(${project_name} PRIVATE ${__px_hardening_compile})
  target_link_options(${project_name} PRIVATE ${__px_hardening_link})
  if(PX_ENABLE_STL_ASSERTIONS)
    target_compile_definitions(${project_name} PRIVATE ${__px_stl_assertions})
  else()
    target_compile_definitions(${project_name} PRIVATE $<$<CONFIG:Debug>:${__px_stl_assertions}>)
  endif()

endfunction()
