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
list(JOIN __px_inline_exts "|" __px_inline_ext_regex)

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


# Files of ARGN whose extension is (INCLUDE), or isn't (EXCLUDE), one of
# `exts` (a list). A target dir is globbed once, then filtered here:
# CONFIGURE_DEPENDS re-checks one pattern a target, not one an extension.
# Case-insensitive where file(GLOB) is (Windows and macOS hosts), as the
# globs of each extension were.
function(__px_filter_exts out mode exts)
  list(JOIN exts "|" regex)
  set(regex "\\.(${regex})$")
  if(NOT (CMAKE_HOST_WIN32 OR CMAKE_HOST_APPLE))
    set(kept ${ARGN})
    list(FILTER kept ${mode} REGEX "${regex}")
    set(${out} ${kept} PARENT_SCOPE)
    return()
  endif()
  set(kept "")
  foreach(file IN LISTS ARGN)
    string(TOLOWER "${file}" name)
    if(name MATCHES "${regex}")
      if(mode STREQUAL "INCLUDE")
        list(APPEND kept "${file}")
      endif()
    elseif(mode STREQUAL "EXCLUDE")
      list(APPEND kept "${file}")
    endif()
  endforeach()
  set(${out} ${kept} PARENT_SCOPE)
endfunction()


# px_glob(<var> <patterns>... [EXCLUDE <patterns>...] [DIRS])
# Files matching the patterns, relative to the current dir as the results are
# (what qt_add_qml_module, target_sources take), sorted; DIRS: dirs instead.
# * and ? stop at a /, ** spans dirs (qml/**/*.qml: any depth, qml/ itself
# too). EXCLUDE takes the same patterns; a dir leaves out its tree. A file
# added or removed reconfigures at the next build.
function(px_glob var)
  cmake_parse_arguments(PARSE_ARGV 1 ARG "DIRS" "" "EXCLUDE")
  if(NOT ARG_UNPARSED_ARGUMENTS)
    px_log_fatal("px_glob(${var}): needs a pattern (*.qml, shaders/**/*.frag)")
  endif()
  set(found "")
  foreach(pattern IN LISTS ARG_UNPARSED_ARGUMENTS)
    if(IS_ABSOLUTE "${pattern}")
      px_log_fatal("px_glob(${var}): patterns are relative to ${CMAKE_CURRENT_SOURCE_DIR}, got '${pattern}'")
    endif()
    if(pattern MATCHES "\\*\\*")
      # CMake has no **: its recursive glob from the last plain dir, filtered.
      string(REGEX REPLACE "[^/]*[*?].*$" "" base "${pattern}")
      string(REGEX REPLACE "^.*/" "" last "${pattern}")
      file(GLOB_RECURSE matches LIST_DIRECTORIES true RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/${base}${last}")
      __px_glob_regex(regex "${pattern}")
      list(FILTER matches INCLUDE REGEX "${regex}$")
    else()
      file(GLOB matches LIST_DIRECTORIES true RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}" CONFIGURE_DEPENDS
        "${CMAKE_CURRENT_SOURCE_DIR}/${pattern}")
    endif()
    set(kept "")
    foreach(match IN LISTS matches)
      if(IS_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/${match}")
        if(ARG_DIRS)
          list(APPEND kept "${match}")
        endif()
      elseif(NOT ARG_DIRS)
        list(APPEND kept "${match}")
      endif()
    endforeach()
    if(NOT kept)
      px_log_warning("px_glob(${var}): ${pattern} matches nothing in ${CMAKE_CURRENT_SOURCE_DIR}")
    endif()
    list(APPEND found ${kept})
  endforeach()
  set(all ${found})
  foreach(pattern IN LISTS ARG_EXCLUDE)
    string(REGEX REPLACE "/+$" "" dir "${pattern}")
    __px_glob_regex(regex "${dir}")
    set(matches ${all})
    list(FILTER matches INCLUDE REGEX "${regex}(/|$)")
    if(NOT matches)
      px_log_warning("px_glob(${var}): EXCLUDE ${pattern} leaves nothing out")
      continue()
    endif()
    list(REMOVE_ITEM found ${matches})
  endforeach()
  list(REMOVE_DUPLICATES found)
  list(SORT found)
  set(${var} "${found}" PARENT_SCOPE)
endfunction()


# A px_glob pattern as a regex, anchored at the start only.
function(__px_glob_regex out pattern)
  string(REGEX REPLACE "([][+.()^$|\\])" "\\\\\\1" regex "${pattern}")
  # Placeholders first: the replacements hold * and ? themselves.
  string(REPLACE "**/" "<tree>" regex "${regex}")
  string(REPLACE "**" "<all>" regex "${regex}")
  string(REPLACE "*" "[^/]*" regex "${regex}")
  string(REPLACE "?" "[^/]" regex "${regex}")
  string(REPLACE "<tree>" "(.*/)?" regex "${regex}")
  string(REPLACE "<all>" ".*" regex "${regex}")
  set(${out} "^${regex}" PARENT_SCOPE)
endfunction()
