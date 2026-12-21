#include "stat.hpp"

#include <fmt/format.h>
#include <prefix.h>

namespace st {
std::string make(int x) {
    return fmt::format("{} {}", vendor_prefix(), x);
}
} // namespace st
