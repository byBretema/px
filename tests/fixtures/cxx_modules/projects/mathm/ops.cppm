// A partition: templates, compiled where they're used.
export module myproj.math:ops;

export namespace myproj::math {
template <class T> constexpr T twice(T value) { return value + value; }
} // namespace myproj::math
