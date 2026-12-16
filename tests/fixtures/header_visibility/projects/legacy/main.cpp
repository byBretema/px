// a's LEGACY_INCLUDES **: "<lib>/<path>", "<path>", and paths in sub/, a header dir.
#include "a.hpp"
#include "a/a.hpp"
#include "b.hpp"

int main() {
    return a::one() + a::two() - 3;
}
