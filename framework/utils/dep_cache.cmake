# The cache entries a dep's own configure makes (options, finds, checks) belong
# to one version of it: kept, an option's old default would win over the new
# one's, and this build dir would differ from a clean one (fmt 12 turned
# FMT_INSTALL off). So each configure starts without them (px_pre_project), as
# a clean one would, and its import puts them back while its sources and
# OPTIONS are the same: finds and checks don't run again.
# What the user set stays: given with -D or by a preset, changed since, or
# there before the dep's configure.
#
# INTERNAL __px_dep_cache_<id>: stamp;<name>=<hash of the value>;...
# INTERNAL __px_dep_before_<id>: stamp;<names before its configure>, there only
# if that configure didn't end.
#-------------------------------------------------------------------------------

# Its sources (URL@TAG, patches, commit) and OPTIONS (ARGN), hashed.
function(__px_dep_cache_stamp out fetch_id)
  set(sources "")
  if(EXISTS "${PX_DEPS_DIR}/${fetch_id}.stamp")
    file(READ "${PX_DEPS_DIR}/${fetch_id}.stamp" sources)
  endif()
  string(SHA1 hash "${sources}\n${ARGN}")
  set(${out} ${hash} PARENT_SCOPE)
endfunction()


# Drops from <list> what isn't a dep's: languages', px's, project()'s, and the
# two px keeps per dep itself.
function(__px_filter_dep_cache list)
  set(kept "")
  foreach(var IN LISTS ${list})
    get_property(type CACHE "${var}" PROPERTY TYPE)
    if(NOT var MATCHES "^(CMAKE_|PX_|px_|__px_|FETCHCONTENT_|BUILD_SHARED_LIBS$|BUILD_TESTING$)" AND NOT type STREQUAL "STATIC")
      list(APPEND kept "${var}")
    endif()
  endforeach()
  set(${list} "${kept}" PARENT_SCOPE)
endfunction()


# On this command line, or its preset's.
function(__px_given_now out var)
  get_property(type CACHE "${var}" PROPERTY TYPE)
  get_property(help CACHE "${var}" PROPERTY HELPSTRING)
  set(given OFF)
  if(type STREQUAL "UNINITIALIZED" OR help MATCHES "variable specified on the command line")
    set(given ON)
  endif()
  set(${out} ${given} PARENT_SCOPE)
endfunction()


# Before anything else of the project runs, so the only new entries since the
# last configure are the user's.
function(__px_stash_dep_caches)
  get_property(done GLOBAL PROPERTY __px_dep_caches_stashed)
  if(done)
    return()
  endif()
  set_property(GLOBAL PROPERTY __px_dep_caches_stashed ON)

  get_cmake_property(all CACHE_VARIABLES)
  set(failed "${all}")
  list(FILTER failed INCLUDE REGEX "^__px_dep_before_")
  set(records "${all}")
  list(FILTER records INCLUDE REGEX "^__px_dep_cache_")
  set(owned "")
  foreach(record IN LISTS records)
    foreach(entry IN LISTS ${record})
      string(REGEX REPLACE "=[^=]*$" "" entry "${entry}")
      list(APPEND owned "${entry}")
    endforeach()
  endforeach()

  foreach(var IN LISTS failed)
    string(REPLACE "__px_dep_before_" "__px_dep_cache_" record "${var}")
    set(before "$CACHE{${var}}")
    unset(${var} CACHE)
    list(POP_FRONT before stamp)
    set(made "${all}")
    list(REMOVE_ITEM made ${before} ${owned})
    __px_filter_dep_cache(made)
    set(entries "")
    foreach(name IN LISTS made)
      string(SHA1 hash "$CACHE{${name}}")
      list(APPEND entries "${name}=${hash}")
    endforeach()
    set(${record} "${stamp};${entries}" CACHE INTERNAL "")
    list(APPEND records ${record})
  endforeach()

  list(REMOVE_DUPLICATES records)
  foreach(record IN LISTS records)
    set(entries "$CACHE{${record}}")
    unset(${record} CACHE)
    list(POP_FRONT entries stamp)
    set(stashed "")
    foreach(entry IN LISTS entries)
      string(REGEX MATCH "^(.*)=([^=]*)$" entry "${entry}")
      set(name "${CMAKE_MATCH_1}")
      set(was "${CMAKE_MATCH_2}")
      if(NOT DEFINED CACHE{${name}})
        continue()
      endif()
      string(SHA1 hash "$CACHE{${name}}")
      __px_given_now(given "${name}")
      if(given OR NOT hash STREQUAL was)
        continue()
      endif()
      set_property(GLOBAL PROPERTY "__px_stash_${name}" "$CACHE{${name}}")
      foreach(property TYPE HELPSTRING ADVANCED STRINGS)
        get_property(value CACHE "${name}" PROPERTY ${property})
        set_property(GLOBAL PROPERTY "__px_stash_${name}_${property}" "${value}")
      endforeach()
      unset(${name} CACHE)
      list(APPEND stashed "${name}")
    endforeach()
    set_property(GLOBAL PROPERTY ${record} "${stamp};${stashed}")
  endforeach()
endfunction()


# For a dep's import, when its stamp is the one they were made with.
function(__px_restore_dep_cache fetch_id stamp)
  get_property(names GLOBAL PROPERTY __px_dep_cache_${fetch_id})
  list(POP_FRONT names was)
  if(NOT was STREQUAL stamp)
    return()
  endif()
  foreach(name IN LISTS names)
    if(name MATCHES "^CPACK_")
      continue() # recorded by an older px (__px_guard_cache drops them)
    endif()
    if(DEFINED CACHE{${name}})
      continue() # the project declares it now, as in a clean build dir
    endif()
    get_property(value GLOBAL PROPERTY "__px_stash_${name}")
    get_property(type GLOBAL PROPERTY "__px_stash_${name}_TYPE")
    get_property(help GLOBAL PROPERTY "__px_stash_${name}_HELPSTRING")
    set(${name} "${value}" CACHE ${type} "${help}")
    foreach(property ADVANCED STRINGS)
      get_property(value GLOBAL PROPERTY "__px_stash_${name}_${property}")
      if(NOT value STREQUAL "")
        set_property(CACHE "${name}" PROPERTY ${property} "${value}")
      endif()
    endforeach()
  endforeach()
endfunction()


# After its configure. before: the names there before its OPTIONS and what was
# put back. Not those of a dep it imported itself (a px project).
function(__px_record_dep_cache fetch_id stamp before)
  unset(__px_dep_before_${fetch_id} CACHE)
  get_cmake_property(made CACHE_VARIABLES)
  get_property(owned GLOBAL PROPERTY __px_dep_cache_owned)
  list(REMOVE_ITEM made ${before} ${owned})
  __px_filter_dep_cache(made)
  set(entries "")
  foreach(name IN LISTS made)
    string(SHA1 hash "$CACHE{${name}}")
    list(APPEND entries "${name}=${hash}")
  endforeach()
  set(__px_dep_cache_${fetch_id} "${stamp};${entries}" CACHE INTERNAL "")
  set_property(GLOBAL APPEND PROPERTY __px_dep_cache_owned ${made})
endfunction()
