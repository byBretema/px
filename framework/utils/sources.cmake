# C/C++ file extensions, shared by targets, format and dep header installs.

include_guard(DIRECTORY)

set(__px_source_exts cpp cc cxx c)
# Objective-C++/C: sources on Apple only (px_post_project enables OBJCXX/OBJC
# when the project has some), ignored elsewhere, as .rc files off Windows.
set(__px_objc_exts mm m)
if(APPLE)
  list(APPEND __px_source_exts ${__px_objc_exts})
endif()
# Included by headers, not compiled on their own (no verify_headers check):
# inline and template definitions.
set(__px_inline_exts inl ipp tpp tcc)
set(__px_header_exts hpp hh hxx h ${__px_inline_exts})
# C++20 module interface units (and partitions): a target's CXX_MODULES file
# set, scanned for import order. Implementation units (module x;) are plain
# sources. The extensions CMake knows as C++, but c++m (a glob's +).
set(__px_module_exts cppm ixx ccm cxxm)
list(JOIN __px_source_exts "|" __px_source_ext_regex)
list(JOIN __px_inline_exts "|" __px_inline_ext_regex)
list(JOIN __px_module_exts "|" __px_module_ext_regex)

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
