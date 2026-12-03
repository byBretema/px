// Hardening must abort on the bug of each check that applies (EXPECT_*, set
// by CMake): an abort is a pass, running on a failure. None applies: skipped.
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <vector>

namespace {
// Volatile: the compiler can't see the overflow and warn.
volatile std::size_t size = 16;
} // namespace

int main(int, char** argv) {
    std::signal(SIGABRT, [](int) { std::_Exit(0); });
    const std::size_t n = size;
    if (EXPECT_FORTIFY) {
        char dst[4];
        std::memcpy(dst, argv[0], n);
        return dst[0];
    }
    if (EXPECT_STL) {
        std::vector<int> v(1);
        return v[n] == 0 ? 1 : 2;
    }
    return 77;
}
