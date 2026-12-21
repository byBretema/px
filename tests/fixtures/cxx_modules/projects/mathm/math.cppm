// The primary interface unit: myproj.math, re-exporting its partition.
module;
#include "myproj/mathm/export.hpp"
export module myproj.math;
export import :ops;

export namespace myproj::math {
// Defined in impl.cpp: exported from the shared lib by its API macro.
MYPROJ_MATHM_API int add(int a, int b);
} // namespace myproj::math
