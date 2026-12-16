#include <dyn/dyn.hpp>
#include <sdk/sdk.hpp>

int main() {
    return sdk::answer() == 42 && dyn::answer() == 7 ? 0 : 1;
}
