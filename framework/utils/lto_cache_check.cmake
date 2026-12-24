# cmake -P lto_cache_check.cmake <dir>: before a link with GCC's LTO cache
# (__px_lto_cache). GCC reuses the numbers of parts its index (cachedata) lost
# (a full disk, a crash while writing it), and its make takes the old
# machine code found there as up to date: stale code, silently. So code the
# index doesn't name (NUL-terminated) goes.
set(index "")
if(EXISTS "${CMAKE_ARGV3}/cachedata")
  file(READ "${CMAKE_ARGV3}/cachedata" index HEX)
endif()
file(GLOB parts RELATIVE "${CMAKE_ARGV3}" "${CMAKE_ARGV3}/*.ltrans.o")
foreach(part IN LISTS parts)
  string(HEX "${part}" name)
  string(FIND "${index}" "${name}00" at)
  if(at EQUAL -1)
    file(REMOVE "${CMAKE_ARGV3}/${part}")
  endif()
endforeach()
