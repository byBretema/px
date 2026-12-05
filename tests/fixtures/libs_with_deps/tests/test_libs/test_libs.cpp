// The libs at work, for coverage (each lib's sources in the report).
#include <hdr.hpp>
#include <shl.hpp>
#include <stat.hpp>

int main() {
    const bool ok = hdr::valid("px") && shl::make(1) == "shl 1" && st::make(2) == "stat 2";
    return ok ? 0 : 1;
}
