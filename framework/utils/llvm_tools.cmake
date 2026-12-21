# LLVM tools as distros install them: versioned names (clang-tidy-18) where
# packages for several releases sit side by side (Debian, Ubuntu, apt.llvm.org),
# often without the plain name.

include_guard(DIRECTORY)

# <tool> for <major> (empty: any): <tool>-<major>, then <tool>, then the
# newest <tool>-<n>. A NO_CACHE find: a later install is found next time.
function(__px_find_llvm_tool out tool major)
  set(names "")
  if(major)
    list(APPEND names ${tool}-${major})
  endif()
  list(APPEND names ${tool})
  foreach(n RANGE 40 10 -1)
    list(APPEND names ${tool}-${n})
  endforeach()
  find_program(found NAMES ${names} NO_CACHE)
  set(${out} "${found}" PARENT_SCOPE)
endfunction()
