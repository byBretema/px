# A target includes only the headers of libs it links: unlinked doesn't link
# a, so "myproj/a/a.hpp" isn't found (EXCLUDE_FROM_ALL: `just build unlinked`
# shows it). The driver deletes a/old.hpp: its stub must go.
add_subdirectory(a)
add_subdirectory(linked)
add_subdirectory(unlinked)
