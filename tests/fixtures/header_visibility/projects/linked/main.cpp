#include "myproj/a/a.hpp"
#include "myproj/version.hpp"

static_assert(MYPROJ_VERSION_MAJOR == 0, "generated header not found");

int main() {
    return a::one() - 1;
}
