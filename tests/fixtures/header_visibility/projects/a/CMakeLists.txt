# other_os/ doesn't compile: only EXCLUDE keeps the build going. Its tool/
# has a CMakeLists.txt of its own: EXCLUDE also keeps it from being a nested
# target. LEGACY_INCLUDES ** puts sub/ (it holds a header) on the path.
px_make_lib(a STATIC EXCLUDE other_os LEGACY_INCLUDES **)
