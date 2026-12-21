#include "myproj/pxshared/pxshared.hpp"

#include <fmt/format.h>

int px_shared() {
    return static_cast<int>(fmt::formatted_size("{}", 10));
}
