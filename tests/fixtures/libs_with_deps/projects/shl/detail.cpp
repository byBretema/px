#include "detail.hpp"

namespace shl::detail {
int& made() {
    static int count = 0;
    return count;
}

int size_of_sized() {
    return static_cast<int>(sizeof(Sized));
}
} // namespace shl::detail
