// Fails to compile unless cmake/patches/* were applied to the deps.
#include <argparse/argparse.hpp>
#include <utf8.h>

static_assert(PX_PATCHED_ARGPARSE == 1, "argparse patch not applied");
static_assert(PX_PATCHED_UTFCPP == 1, "utfcpp patch not applied");
static_assert(PX_PATCHED_UTFCPP_SECOND == 1, "utfcpp's second patch not applied");

#ifdef PX_DEP_CACHE_LEAK
#error "a dep's CACHE FORCE of CMAKE_CXX_FLAGS reached own targets"
#endif

int main() {
    return 0;
}
