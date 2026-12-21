# px on a project pinned to another minor runs that release's px from the
# checkout the project's first configure fetched (.deps/px-v<version>),
# without uvx or the network, as that version (its package metadata). A
# stand-in checkout prints what it was given.
#   cmake -D PX_CLI=<px> -D DIR=<scratch dir> -P delegate_offline.cmake
set(version 0.8.0)
file(REMOVE_RECURSE "${DIR}")
file(WRITE "${DIR}/cmake/px/px.cmake" "# pinned\nset(__px_version ${version})\n")
set(checkout "${DIR}/.deps/px-v${version}")
file(WRITE "${checkout}/pyproject.toml" "[project]\nname = \"px-cli\"\nversion = \"${version}\"\n")
file(WRITE "${checkout}/cli/px_cli/__init__.py"
  "import os, sys\n"
  "from importlib.metadata import distribution\n"
  "def main():\n"
  "    print('px', distribution('px-cli').version, 'from the checkout:', ' '.join(sys.argv[1:]),\n"
  "          os.environ.get('PX_CLI_DELEGATED'))\n"
  "    sys.exit(3)\n")
unset(ENV{PX_DIR})
unset(ENV{PX_DEPS_DIR})
unset(ENV{PX_CLI_DELEGATED})
# A stand-in uvx first on PATH (one may sit beside cmake: Homebrew).
set(bin "${DIR}/bin")
if(WIN32)
  file(WRITE "${bin}/uvx.cmd" "@echo uvx %*\r\n@exit /b 4\r\n")
  set(ENV{PATH} "${bin};$ENV{PATH}")
else()
  file(WRITE "${bin}/uvx" "#!/bin/sh\necho uvx \"$@\"\nexit 4\n")
  file(CHMOD "${bin}/uvx" PERMISSIONS OWNER_READ OWNER_WRITE OWNER_EXECUTE)
  set(ENV{PATH} "${bin}:$ENV{PATH}")
endif()
execute_process(COMMAND "${PX_CLI}" build --preset debug WORKING_DIRECTORY "${DIR}"
  OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 3 OR NOT out MATCHES "px ${version} from the checkout: build --preset debug 1")
  message(FATAL_ERROR "expected the checkout's px (exit 3), got ${rc}:\n${out}\n${err}")
endif()
# A copy seed made (framework/ only) is no checkout: uvx runs that release.
file(REMOVE_RECURSE "${checkout}/cli")
execute_process(COMMAND "${PX_CLI}" build --preset debug WORKING_DIRECTORY "${DIR}"
  OUTPUT_VARIABLE out ERROR_VARIABLE err RESULT_VARIABLE rc)
if(NOT rc EQUAL 4 OR NOT out MATCHES "uvx --from git\\+[^ ]+@v${version} px build --preset debug")
  message(FATAL_ERROR "expected uvx without a checkout (exit 4), got ${rc}:\n${out}\n${err}")
endif()
message(STATUS "delegated to the checkout, offline, else to uvx")
