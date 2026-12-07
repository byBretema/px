#include <fmt/format.h>
#include <lib/hdr/hdr.hpp>
#include <lib/shl/shl.hpp>

int main() {
    return hdr::valid(fmt::format("{}", shl::make(1))) ? 0 : 1;
}
