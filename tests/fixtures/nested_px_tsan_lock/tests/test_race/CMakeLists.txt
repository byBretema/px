px_make_test(test_race)
if(PX_ENABLE_TSAN)
  # macOS sanitizers abort after a report (abort_on_error=1 there), which
  # ctest counts as a crash whatever the output says.
  set_tests_properties(test_race PROPERTIES PASS_REGULAR_EXPRESSION "ThreadSanitizer: data race"
    ENVIRONMENT "TSAN_OPTIONS=abort_on_error=0")
endif()
