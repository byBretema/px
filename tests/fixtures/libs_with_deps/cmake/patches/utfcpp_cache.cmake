# Second PATCH of utfcpp (a list, applied in order; checked by tests/test_patch).
# Its CMake also forces a compile flag into the cache, as libwebm does: px
# must undo it, or every target would get it (test_patch #errors on it).
file(APPEND "${nemtrif_utfcpp_SOURCE_DIR}/source/utf8.h" "\n#define PX_PATCHED_UTFCPP_SECOND 1\n")
file(APPEND "${nemtrif_utfcpp_SOURCE_DIR}/CMakeLists.txt"
  "\nset(CMAKE_CXX_FLAGS \"\${CMAKE_CXX_FLAGS} -DPX_DEP_CACHE_LEAK\" CACHE STRING \"\" FORCE)\n")
