# Not with MSan: fmt isn't instrumented, so what it writes reads as uninitialized.
if(NOT PX_ENABLE_MSAN)
  make_test(test_libs DEPS lib::hdr lib::shl lib::stat)
endif()
