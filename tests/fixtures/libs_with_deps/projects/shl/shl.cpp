#include "shl.hpp"
#include "detail.hpp"

#include <fmt/format.h>

namespace shl {
std::string make(int x) {
    ++detail::made();
    return fmt::format("shl {}", x);
}
} // namespace shl
