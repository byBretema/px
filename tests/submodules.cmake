# cmake -D TEMPLATE=<dir> -D PX_DIR=<dir> -D WORK=<dir> -P submodules.cmake
# A dep with submodules (third/mid, which has its own leaf/, and docs/), local
# repos made here: fetched by default, recursively; a checkout lacking them
# (a px before SUBMODULES) gets them on the next configure; SUBMODULES <path>
# fetches only that one, OFF none; a PATCH may edit a submodule's file; local
# edits in a submodule block the re-fetch with a recipe covering them.
cmake_minimum_required(VERSION 3.28)
file(REMOVE_RECURSE "${WORK}")
# Local submodule URLs: git refuses the file protocol for them by default.
set(ENV{GIT_CONFIG_COUNT} 1)
set(ENV{GIT_CONFIG_KEY_0} protocol.file.allow)
set(ENV{GIT_CONFIG_VALUE_0} always)

function(git dir)
  execute_process(COMMAND git -c user.name=px -c user.email=px@localhost ${ARGN}
    WORKING_DIRECTORY "${dir}" OUTPUT_QUIET COMMAND_ERROR_IS_FATAL ANY)
endfunction()

function(make_repo name)
  set(dir "${WORK}/repos/${name}")
  file(MAKE_DIRECTORY "${dir}")
  git("${dir}" init -q)
  set(rest "${ARGN}")
  while(rest)
    list(POP_FRONT rest path content)
    if(path MATCHES "^submodule:(.*)$")
      git("${dir}" submodule add -q "../${content}" "${CMAKE_MATCH_1}")
    else()
      file(WRITE "${dir}/${path}" "${content}")
    endif()
  endwhile()
  git("${dir}" add -A)
  git("${dir}" commit -q -m "${name}")
  git("${dir}" tag v1)
endfunction()

make_repo(leaf leaf.hpp "#pragma once\n#define LEAF 7\n")
make_repo(mid mid.hpp "#pragma once\n#include \"leaf/leaf.hpp\"\n" submodule:leaf leaf)
make_repo(docs README "docs\n")
make_repo(dep
  CMakeLists.txt "cmake_minimum_required(VERSION 3.28)\nproject(dep LANGUAGES CXX)\nadd_library(dep INTERFACE)\n"
  submodule:third/mid mid
  submodule:docs docs)

set(src "${WORK}/project")
file(COPY "${TEMPLATE}/" DESTINATION "${src}")
file(WRITE "${src}/projects/CMakeLists.txt" "add_subdirectory(app)\n")
file(WRITE "${src}/projects/app/CMakeLists.txt" "px_make_exe(app DEPS dep::dep)\n")
file(WRITE "${src}/projects/app/main.cpp" "#include \"mid.hpp\"\nint main() { return LEAF; }\n")
file(WRITE "${src}/tests/CMakeLists.txt" "")
set(deps "${WORK}/deps")
string(REGEX REPLACE "^https?://[^/]+/|\\.git$" "" id "${WORK}/repos/dep")
string(REGEX REPLACE "[/:\\\\]" "_" id "${id}")
string(TOLOWER "${id}" id)
set(checkout "${deps}/${id}-src")
set(build "${src}/.build/debug")

# configure(<args after INCLUDE_DIR> EXPECT <regex> [BUILD <exit code>])
function(configure)
  cmake_parse_arguments(ARG "" "EXPECT;BUILD" "ARGS;PATCH" ${ARGN})
  set(patch "")
  if(ARG_PATCH)
    set(patch "PATCH \"\${CMAKE_CURRENT_LIST_DIR}/patches/dep.patch\"")
    file(MAKE_DIRECTORY "${src}/cmake/patches")
    file(WRITE "${src}/cmake/patches/dep.patch" "${ARG_PATCH}")
  endif()
  file(WRITE "${src}/cmake/deps.cmake"
    "px_import_dependency(dep::dep REPOSITORY \"${WORK}/repos/dep\" TAG v1 INCLUDE_DIR third/mid ${ARG_ARGS} ${patch})\n")
  execute_process(COMMAND "${CMAKE_COMMAND}" -S "${src}" -B "${build}" -G Ninja
      -D CMAKE_BUILD_TYPE=Debug -D "PX_DIR=${PX_DIR}" -D "PX_DEPS_DIR=${deps}" -D PX_DEPS_LOCK=
    OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
  if(NOT out MATCHES "${ARG_EXPECT}")
    message(FATAL_ERROR "configure (${ARG_ARGS}) didn't say '${ARG_EXPECT}':\n${out}")
  endif()
  if(out MATCHES "differ from the fetched commit")
    message(FATAL_ERROR "configure (${ARG_ARGS}) found the checkout dirty:\n${out}")
  endif()
  if(DEFINED ARG_BUILD)
    if(rc)
      message(FATAL_ERROR "configure (${ARG_ARGS}) failed:\n${out}")
    endif()
    execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}"
      OUTPUT_VARIABLE out ERROR_VARIABLE out RESULT_VARIABLE rc)
    if(rc)
      message(FATAL_ERROR "build failed:\n${out}")
    endif()
    execute_process(COMMAND "${build}/bin/app" RESULT_VARIABLE rc)
    if(NOT rc EQUAL ARG_BUILD)
      file(GLOB_RECURSE rules "${build}/CMakeFiles/rules.ninja")
      file(STRINGS "${rules}" rule_lines REGEX "deps|DEP_FILE|showIncludes")
      list(JOIN rule_lines "\n" rule_lines)
      execute_process(COMMAND ninja -C "${build}" -t deps OUTPUT_VARIABLE deps_out ERROR_QUIET)
      string(REGEX MATCHALL "[^\n]*leaf[^\n]*" leaf_deps "${deps_out}")
      message(FATAL_ERROR "app returned ${rc}, not ${ARG_BUILD}\nrules:\n${rule_lines}\nleaf in ninja deps: ${leaf_deps}")
    endif()
  endif()
endfunction()

configure(EXPECT "From fetch -> dep::dep +\\(submodules: 3\\)" BUILD 7)
configure(EXPECT "From cache -> dep::dep +\\(submodules: 3\\)")

# A checkout from a px that fetched none: completed in place.
git("${checkout}" submodule deinit -q --all -f)
configure(EXPECT "Submodules fetched -> dep::dep +\\(submodules: 3\\)" BUILD 7)

configure(ARGS SUBMODULES third/mid EXPECT "Updated [^\n]*submodules:third/mid\\) -> dep::dep +\\(submodules: 2\\)" BUILD 7)
file(GLOB docs_files "${checkout}/docs/*")
if(docs_files)
  message(FATAL_ERROR "SUBMODULES third/mid fetched docs/ too: ${docs_files}")
endif()
configure(ARGS SUBMODULES OFF EXPECT "-> dep::dep +\\(submodules: off\\)")
configure(ARGS SUBMODULES OFF third/mid EXPECT "SUBMODULES takes OFF or paths, not both")
configure(ARGS SUBMODULES nope EXPECT "fetching the submodules of.*pathspec .nope. did not match")

# A patch editing the nested submodule's file: applied, committed, clean.
configure(EXPECT "Updated .*patch:[0-9a-f]+\\) -> dep::dep +\\(submodules: 3\\)" BUILD 9
  PATCH "--- a/third/mid/leaf/leaf.hpp\n+++ b/third/mid/leaf/leaf.hpp\n@@ -1,2 +1,2 @@\n #pragma once\n-#define LEAF 7\n+#define LEAF 9\n")
configure(EXPECT "From cache -> dep::dep +\\(submodules: 3\\) +\\(patched\\)"
  PATCH "--- a/third/mid/leaf/leaf.hpp\n+++ b/third/mid/leaf/leaf.hpp\n@@ -1,2 +1,2 @@\n #pragma once\n-#define LEAF 7\n+#define LEAF 9\n")

# A local edit in a submodule blocks the re-fetch; the recipe stages it.
file(APPEND "${checkout}/third/mid/mid.hpp" "#define EDITED 1\n")
configure(EXPECT "local changes in.*would be lost by re-fetch.*submodule foreach --recursive git add -A.*--submodule=diff px-base")
# The recipe's patch (the earlier PATCH plus the edit) rebuilds the checkout.
git("${checkout}" add -A)
git("${checkout}" submodule foreach -q --recursive git add -A)
execute_process(COMMAND git diff --binary --submodule=diff px-base
  WORKING_DIRECTORY "${checkout}" OUTPUT_VARIABLE saved COMMAND_ERROR_IS_FATAL ANY)
file(REMOVE_RECURSE "${checkout}")
configure(EXPECT "From fetch -> dep::dep +\\(submodules: 3\\) +\\(patched\\)" BUILD 9 PATCH "${saved}")
file(STRINGS "${checkout}/third/mid/mid.hpp" edited REGEX "EDITED")
if(NOT edited)
  message(FATAL_ERROR "the saved patch lost the edit in third/mid/mid.hpp:\n${saved}")
endif()
message(STATUS "submodules: all cases passed")
