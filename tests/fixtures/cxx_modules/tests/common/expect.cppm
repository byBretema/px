export module myproj.tests.expect;

export namespace myproj::tests {
constexpr int expect(bool ok) { return ok ? 0 : 1; }
} // namespace myproj::tests
