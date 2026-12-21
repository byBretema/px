#include "oldshared/shared.h"
#include "oldcore/core.h"

#include <fmt/format.h>

int old_shared() {
    return old_core(0) + static_cast<int>(fmt::formatted_size("{}", 1));
}
