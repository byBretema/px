# A SHARED lib's unexported code, one copy of its statics. Not with MSan: fmt
# isn't instrumented.
if(NOT PX_ENABLE_MSAN)
  px_make_test(test_internals INTERNALS_OF lib::shl)
endif()
