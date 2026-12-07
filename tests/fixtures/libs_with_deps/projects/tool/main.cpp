#include <lib/shl/shl.hpp>

int main() {
    return shl::make(1) == "shl 1" ? 0 : 1;
}
