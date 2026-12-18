// A one-file test whose name already starts with test_: kept as it is.
#include "common/check.hpp"
#include "myproj/core/logger.hpp"

int main() {
    check(y::format("{}-{}", "a", "b") == "a-b", "strings");
}
