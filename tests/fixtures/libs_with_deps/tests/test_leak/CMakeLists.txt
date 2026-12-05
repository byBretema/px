px_make_test(test_leak)
# LSan (alone, or within ASan on Linux) must report the leak.
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND (PX_ENABLE_ASAN OR PX_ENABLE_LSAN))
  set_tests_properties(test_leak PROPERTIES PASS_REGULAR_EXPRESSION "LeakSanitizer: detected memory leaks")
endif()
