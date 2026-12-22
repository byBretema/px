#include "detail.hpp"

namespace shl::detail {
int& made() {
    static int count = 0;
    return count;
}
} // namespace shl::detail
