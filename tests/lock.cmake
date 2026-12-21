# cmake -D MODE=repo|check|write -D DIR=<nested_px_tsan_lock copy> -P lock.cmake
# repo: makes DIR/lock_repo (once), a git repo whose tag v1 is one commit past
# the commit DIR/cmake/deps.lock holds for it. check: the configure kept that
# commit in the lock. write (-D OUT=<file> -D COMMIT=<rev>): OUT locks the
# dep to COMMIT (a full SHA is taken as is, even one the repo lacks).
cmake_minimum_required(VERSION 3.28)

set(repo "${DIR}/lock_repo")
set(lock "${DIR}/cmake/deps.lock")

function(git)
  execute_process(COMMAND git -c user.name=px -c user.email=px@localhost ${ARGN}
    WORKING_DIRECTORY "${repo}"
    OUTPUT_VARIABLE out
    OUTPUT_STRIP_TRAILING_WHITESPACE
    COMMAND_ERROR_IS_FATAL ANY)
  set(out "${out}" PARENT_SCOPE)
endfunction()

if(MODE STREQUAL "repo" AND NOT EXISTS "${repo}/.git")
  file(MAKE_DIRECTORY "${repo}")
  git(init -q)
  foreach(value 1 2)
    file(WRITE "${repo}/value.hpp" "#define LOCKED_VALUE ${value}\n")
    git(add -A)
    git(commit -q -m "value ${value}")
  endforeach()
  git(tag v1)
endif()

if(MODE STREQUAL "write")
  git(rev-parse ${COMMIT})
  file(WRITE "${OUT}" "locked::dep ${repo}@v1 ${out}\n")
  return()
endif()

git(rev-parse v1~1)
set(line "locked::dep ${repo}@v1 ${out}")
set(lines "")
if(EXISTS "${lock}")
  file(STRINGS "${lock}" lines)
endif()
if(NOT line IN_LIST lines)
  if(MODE STREQUAL "repo")
    file(WRITE "${lock}" "${line}\n")
  else()
    message(FATAL_ERROR "deps.lock lost '${line}':\n${lines}")
  endif()
endif()
