#include <lib/hdr/hdr.hpp>
#include <lib/shl/shl.hpp>
#include <lib/stat/stat.hpp>

#ifndef PX_PATCHED_UTFCPP
#error the patched utfcpp headers were not used
#endif

int main() {
    const auto s = shl::make(1) + st::make(2);
    return hdr::valid(s) && hdr::length(s) == s.size() ? 0 : 1;
}
