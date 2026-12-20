# C/C++ file extensions, shared by targets, format and dep header installs.

include_guard(DIRECTORY)

set(__px_source_exts cpp cc cxx c)
set(__px_header_exts hpp hh hxx h)
list(JOIN __px_source_exts "|" __px_source_ext_regex)

# file(GLOB_RECURSE) patterns: every extension of ARGN under each of `dirs`.
function(__px_ext_patterns out dirs)
  set(patterns "")
  foreach(dir IN LISTS dirs)
    foreach(ext IN LISTS ARGN)
      list(APPEND patterns "${dir}/*.${ext}")
    endforeach()
  endforeach()
  set(${out} ${patterns} PARENT_SCOPE)
endfunction()
