make_test(test_race)
if(PX_ENABLE_TSAN)
  set_tests_properties(test_race PROPERTIES PASS_REGULAR_EXPRESSION "ThreadSanitizer: data race")
endif()
