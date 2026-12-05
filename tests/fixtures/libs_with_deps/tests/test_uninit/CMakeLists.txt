px_make_test(test_uninit)
if(PX_ENABLE_MSAN)
  set_tests_properties(test_uninit PROPERTIES PASS_REGULAR_EXPRESSION "MemorySanitizer: use-of-uninitialized-value")
endif()
