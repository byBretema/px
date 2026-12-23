#pragma once

namespace shl::detail {
// Not exported: test_internals (INTERNALS_OF) calls it.
int& made();

struct Sized {
    int first = 1;
#ifdef SHL_PRIVATE
    int second = 2;
#endif
};
// The lib's own view of it: a test must see the same.
int size_of_sized();
}
