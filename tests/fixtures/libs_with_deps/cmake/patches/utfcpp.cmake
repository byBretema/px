# Trivial patch exercising the PATCH path; checked by tests/test_patch. The
# fetch-named variable still works (utfcpp_cache.cmake uses PX_DEP_SOURCE_DIR).
file(APPEND "${nemtrif_utfcpp_SOURCE_DIR}/source/utf8.h" "\n#define PX_PATCHED_UTFCPP 1\n")
# A script's variables are its own: px's fetch (which renames its tmp dir
# once the patches ran) and the next script (utfcpp_cache.cmake) don't see them.
set(tmp "${PX_DEP_SOURCE_DIR}/not_px_tmp")
set(px_fixture_first_patch ON)
