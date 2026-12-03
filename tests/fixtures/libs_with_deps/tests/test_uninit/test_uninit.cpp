// MSan: branches on a heap value nothing initialized. Exits 0 without MSan.
#include <cstdio>

int main(int argc, char**) {
    int* values = new int[4];
    const int value = values[argc];
    delete[] values;
    if (value == 42) {
        std::puts("42");
    }
    return 0;
}
