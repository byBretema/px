# Static libs copied into several shared libs (duplicate_archive*): state in
# a and b, fmt in a and c; b reaches fmt only through the shared a.
add_subdirectory(state)
add_subdirectory(a)
add_subdirectory(b)
add_subdirectory(c)
