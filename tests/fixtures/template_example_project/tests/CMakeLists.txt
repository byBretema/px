# One-file tests (each source here), sharing common/; then one dir per test.
px_make_tests(DEPS myproj::core)
add_subdirectory(test_app)
add_subdirectory(test_core)
