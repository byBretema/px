# Hardening checks (configs/hardening.cmake) with a compiler that refuses one
# flag: that check fails, the others keep passing.
# -D PROJECT=<source dir> -D WORK=<dir> -D CXX=<compiler> -D "ARGS=<configure args>"

function(check name flag action)
  set(cxx "${WORK}/${name}/c++")
  file(WRITE "${cxx}" "#!/bin/sh\nfor a in \"$@\"; do case \"$a\" in ${flag}) ${action};; esac; done\nexec \"${CXX}\" \"$@\"\n")
  file(CHMOD "${cxx}" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE)
  execute_process(COMMAND ${CMAKE_COMMAND} --fresh -S "${PROJECT}" -B "${WORK}/${name}/build" ${ARGS}
    -D "CMAKE_CXX_COMPILER=${cxx}" OUTPUT_VARIABLE log ERROR_VARIABLE log COMMAND_ERROR_IS_FATAL ANY)
  file(STRINGS "${WORK}/${name}/build/CMakeCache.txt" passed REGEX "^__px_(cxx_werror|link_relro|fortify).*=1$")
  list(TRANSFORM passed REPLACE ":.*" "")
  set(passed_${name} ${passed} PARENT_SCOPE)
endfunction()

check(all -none ":")
check(protector -fstack-protector-strong "echo 'error: not supported' >&2; exit 1")
check(fortify -D_FORTIFY_SOURCE=3 "echo 'error: treated like 2' >&2; exit 1")
check(relro "-Wl,-z,relro*|relro" "echo 'error: unknown -z option' >&2; exit 1")
foreach(name_entry protector=__px_cxx_werror_fstack_protector_strong fortify=__px_fortify_3 relro=__px_link_relro_now)
  string(REPLACE "=" ";" name_entry "${name_entry}")
  list(GET name_entry 0 name)
  list(GET name_entry 1 entry)
  set(expected ${passed_all})
  list(REMOVE_ITEM expected ${entry})
  if(NOT "${passed_${name}}" STREQUAL "${expected}")
    message(FATAL_ERROR "${name} refused: passed ${passed_${name}}, expected ${expected}")
  endif()
endforeach()
message(STATUS "hardening checks notice each refused flag")
