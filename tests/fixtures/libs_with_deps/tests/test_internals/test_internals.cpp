#include <lib/shl/detail.hpp>
#include <lib/shl/shl.hpp>

#include <cstddef>

int main() {
    const bool made = shl::make(1) == "shl 1" && shl::make(2) == "shl 2";
    const bool same = sizeof(shl::detail::Sized) == static_cast<std::size_t>(shl::detail::size_of_sized());
    return made && same && shl::detail::made() == 2 ? 0 : 1;
}
