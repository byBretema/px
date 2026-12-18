#pragma once

#include <source_location>
#include <string_view>

// Shared by the one-file tests: common/ is compiled once and linked by each.
void check(bool                 ok,
           std::string_view     what,
           std::source_location at = std::source_location::current());
