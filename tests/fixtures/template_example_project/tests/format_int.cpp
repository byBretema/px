// A one-file test: test_format_int (px_make_tests adds the prefix).
#include "common/check.hpp"
#include "myproj/core/logger.hpp"

int main() {
    check(y::format("{}", 42) == "42", "int");
}
