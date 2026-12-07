#include <lib/hdr/hdr.hpp>
#include <lib/shl/shl.hpp>
#include <lib/stat/stat.hpp>

#ifndef PX_PATCHED_UTFCPP
#error the patched utfcpp headers were not used
#endif

int main() {
    return hdr::valid(shl::make(1) + st::make(2)) ? 0 : 1;
}
