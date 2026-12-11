#include "hidden.hpp"

namespace hidden {
int shown() {
    return 1;
}
int unexported() {
    return 2;
}
} // namespace hidden
