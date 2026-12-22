#include <lib/shl/detail.hpp>
#include <lib/shl/shl.hpp>

int main() {
    const bool made = shl::make(1) == "shl 1" && shl::make(2) == "shl 2";
    return made && shl::detail::made() == 2 ? 0 : 1;
}
