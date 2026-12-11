// a's LEGACY_INCLUDES: "<lib>/<path>", "<path>", and paths in its listed subdir.
#include "a.hpp"
#include "a/a.hpp"
#include "b.hpp"

int main() {
    return a::one() + a::two() - 3;
}
