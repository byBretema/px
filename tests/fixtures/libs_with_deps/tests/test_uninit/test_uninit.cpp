// MSan: branches on a heap value nothing initialized. Exits 0 without MSan.
#include <cstdio>

namespace {
// The allocation escapes: optimizers can't elide it and leave an undefined
// read (Clang's Release build crashed on that).
int* volatile sink = nullptr;
} // namespace

int main(int argc, char**) {
    sink = new int[4];
    const int value = sink[argc];
    delete[] sink;
    if (value == 42) {
        std::puts("42");
    }
    return 0;
}
