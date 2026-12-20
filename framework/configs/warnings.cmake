# Warnings of own targets (PX_WARNINGS_AS_ERRORS: as errors). PX_WARNINGS
# baseline: the common ones only, for code being brought up to strict.
# PX_EXTRA_WARNINGS, read when each target is made, go last, so they can also
# turn px's off (-Wno-shadow).

function(__px_setup_warnings project_name)

  # Conformance, not warnings.

  set(MSVC_OPTIONS
    /Zc:preprocessor  # standard-conforming preprocessor
    /utf-8            # source + execution character set = UTF-8
  )

  # /w1NNNN: enables an off-by-default warning; /weNNNN: as error.

  set(MSVC_WARNINGS
    /W4               # warning level 4 (reasonable maximum)
    /permissive-      # strict standards conformance (incl. two-phase name lookup)

    /w14242           # C4242 — conversion from 'T1' to 'T2', possible loss of data
    /w14254           # C4254 — 'operator': conversion from 'T1' to 'T2', possible loss of data
    /w14263           # C4263 — member function does not override any base class virtual
    /w14265           # C4265 — class has virtual functions but destructor is not virtual
    /w14287           # C4287 — unsigned/negative constant mismatch
    /we4289           # C4289 — nonstandard extension: loop var used outside for-scope (error)
    /w14296           # C4296 — expression is always 'value'
    /w14311           # C4311 — pointer truncation from 'T1' to 'T2'
    /w14545           # C4545 — expression before comma evaluates to function missing arg list
    /w14546           # C4546 — function call before comma missing argument list
    /w14547           # C4547 — 'op': operator before comma has no effect
    /w14549           # C4549 — 'op1': operator before comma has no effect; did you mean 'op2'?
    /w14555           # C4555 — expression has no effect; expected expression with side-effect
    /w14619           # C4619 — #pragma warning: there is no warning number 'N'
    /w14640           # C4640 — construction of local static object is not thread-safe
    /w14826           # C4826 — conversion from 'T1' to 'T2' is sign-extended
    /w14905           # C4905 — wide string literal cast to 'LPSTR'
    /w14906           # C4906 — string literal cast to 'LPWSTR'
    /w14928           # C4928 — illegal copy-initialisation; more than one implicit conversion
  )

  set(COMMON_WARNINGS
    -Wall
    -Wextra
    -Wpedantic
    -Wconversion
    -Wsign-conversion
    -Wshadow
    -Wcast-align
    -Wnull-dereference
    -Wformat=2
    -Wundef
    -Wdouble-promotion
    -Wimplicit-fallthrough
    # GCC rejects these for C sources.
    $<$<COMPILE_LANGUAGE:CXX>:-Wnon-virtual-dtor;-Wold-style-cast;-Woverloaded-virtual>
  )

  set(GCC_WARNINGS
    -Wmisleading-indentation
    -Wduplicated-cond
    -Wduplicated-branches
    -Wlogical-op
    $<$<COMPILE_LANGUAGE:CXX>:-Wuseless-cast>
  )

  if(PX_WARNINGS STREQUAL "baseline")
    set(MSVC_WARNINGS /W4 /permissive-)
    set(COMMON_WARNINGS -Wall -Wextra -Wpedantic)
    set(GCC_WARNINGS "")
  endif()

  if(PX_WARNINGS_AS_ERRORS)
    set_target_properties(${project_name} PROPERTIES COMPILE_WARNING_AS_ERROR ON)
  endif()

  if(MSVC)
    # clang-cl's preprocessor conforms already; it rejects the flag as unused.
    if(CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
      list(REMOVE_ITEM MSVC_OPTIONS /Zc:preprocessor)
    endif()
    target_compile_options(${project_name} PRIVATE ${MSVC_OPTIONS} ${MSVC_WARNINGS})
  elseif(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    target_compile_options(${project_name} PRIVATE ${COMMON_WARNINGS})
  elseif(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
    target_compile_options(${project_name} PRIVATE ${COMMON_WARNINGS} ${GCC_WARNINGS})
  endif()
  target_compile_options(${project_name} PRIVATE ${PX_EXTRA_WARNINGS})

  # Checks from the project's .clang-tidy. Its findings are warnings too. It
  # sees the compiler's flags: GCC-only ones it doesn't know aren't findings.
  if(__px_clang_tidy)
    set(tidy "${__px_clang_tidy}" --extra-arg=-Wno-unknown-warning-option
      --extra-arg=-Wno-unused-command-line-argument)
    if(PX_WARNINGS_AS_ERRORS)
      list(APPEND tidy --warnings-as-errors=*)
    endif()
    set_target_properties(${project_name} PROPERTIES CXX_CLANG_TIDY "${tidy}" C_CLANG_TIDY "${tidy}")
  endif()

endfunction()
