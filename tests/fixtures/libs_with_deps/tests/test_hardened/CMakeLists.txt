px_make_test(test_hardened)
# Where px must harden, worked out here apart from px's own logic: on Linux,
# fortify in optimized builds without sanitizers, STL assertions in Debug (or
# with stl_assertions). Elsewhere the test is skipped.
set(on 0)
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND PX_ENABLE_HARDENING)
  set(on 1)
endif()
set(sanitized 0)
if(PX_ENABLE_ASAN OR PX_ENABLE_UBSAN OR PX_ENABLE_TSAN OR PX_ENABLE_MSAN OR PX_ENABLE_LSAN)
  set(sanitized 1)
endif()
target_compile_definitions(test_hardened PRIVATE
  "EXPECT_FORTIFY=$<AND:${on},$<NOT:${sanitized}>,$<CONFIG:Release,RelWithDebInfo>>"
  "EXPECT_STL=$<AND:${on},$<OR:$<CONFIG:Debug>,$<BOOL:${PX_ENABLE_STL_ASSERTIONS}>>>")
set_tests_properties(test_hardened PROPERTIES SKIP_RETURN_CODE 77)
