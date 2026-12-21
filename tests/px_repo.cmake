# cmake -D OUT=<dir> -D REPO=<px checkout> -P px_repo.cmake
# Makes OUT a one-commit git repo of the checkout as it is on disk
# (uncommitted changes included), tagged v<px version>: the template's
# bootstrap fetches px from it, and uv installs the px command from it.
cmake_minimum_required(VERSION 3.28)

file(REMOVE_RECURSE "${OUT}")

foreach(dir framework template cli docs)
  set(DEST "${OUT}/${dir}")
  set(SOURCES "${REPO}/${dir}")
  include("${CMAKE_CURRENT_LIST_DIR}/instantiate.cmake")
endforeach()
file(COPY "${REPO}/pyproject.toml" "${REPO}/CHANGELOG.md" "${REPO}/README.md" DESTINATION "${OUT}")
include("${REPO}/framework/version.cmake")
foreach(args "init -q" "add -A" "-c user.name=px -c user.email=px@localhost commit -q -m px" "tag v${PX_VERSION}")
  separate_arguments(args)
  execute_process(COMMAND git ${args} WORKING_DIRECTORY "${OUT}" COMMAND_ERROR_IS_FATAL ANY)
endforeach()
