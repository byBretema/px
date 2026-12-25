# Run at install time (export.cmake, __px_install_dep_script), not part of the
# configure: a dep's install script without its man and info pages, which those
# who use the project's libs don't need. Left out of the script and not removed
# after it: the pages may not be built. share/doc stays: licenses are there.

# The script with those of its subdirs in place of their include().
function(__px_dep_install_code out script)
  file(READ "${script}" text)
  set(rest "${text}")
  set(code "")
  while(rest MATCHES "include\\(\"([^\"]*/cmake_install\\.cmake)\"\\)")
    set(call "${CMAKE_MATCH_0}")
    set(sub "${CMAKE_MATCH_1}")
    string(FIND "${rest}" "${call}" pos)
    string(LENGTH "${call}" length)
    string(SUBSTRING "${rest}" 0 ${pos} before)
    math(EXPR pos "${pos} + ${length}")
    string(SUBSTRING "${rest}" ${pos} -1 rest)
    __px_dep_install_code(below "${sub}")
    string(APPEND code "${before}" "${below}")
  endwhile()
  string(APPEND code "${rest}")
  string(REGEX REPLACE
    "file\\(INSTALL DESTINATION \"[^\"]*/(share/man|share/info|man/man[0-9])(/[^\"]*)?\"(\"[^\"]*\"|[^\")])*\\)"
    "" code "${code}")
  set(${out} "${code}" PARENT_SCOPE)
endfunction()
