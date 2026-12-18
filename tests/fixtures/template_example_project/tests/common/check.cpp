#include "common/check.hpp"

#include <cstdlib>

#include "myproj/core/logger.hpp"

void check(bool ok, std::string_view what, std::source_location at) {
    if (!ok) {
        y::err("{}:{}: CHECK failed: {}", at.file_name(), at.line(), what);
        std::exit(1);
    }
}
