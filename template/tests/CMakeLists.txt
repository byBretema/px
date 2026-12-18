# Each source file here is a test of its own (test_<stem>), linking DEPS
# (px_make_tests(DEPS <project>::<lib> ...)); common/ is shared by them; px new
# <name> --test writes one. A test needing other deps gets its own dir
# (px_make_test), with its add_subdirectory(<name>) below.
px_make_tests()
