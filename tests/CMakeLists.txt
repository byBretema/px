# px setups, each a ctest test:
#   cmake -S tests -B .build/tests && ctest --test-dir .build/tests
cmake_minimum_required(VERSION 3.28)
# CXX: only to know the compiler the fixtures get (MSan is Clang only).
project(px_tests CXX)
enable_testing()

set(PX_TEST_PRESET debug CACHE STRING "Template preset template_example_project builds with")
set(PX_TEST_CHECKS -DPX_WARNINGS_AS_ERRORS=ON CACHE STRING "Configure args template_example_project also gets (checks)")

cmake_path(GET CMAKE_CURRENT_SOURCE_DIR PARENT_PATH repo)
set(fixtures "${CMAKE_CURRENT_SOURCE_DIR}/fixtures")

# The template's bootstrap fetches tag v<its version>, and the CLI makes
# projects from its own: both must be px's own.
include("${repo}/framework/version.cmake")
file(STRINGS "${repo}/template/cmake/px/px.cmake" line REGEX "^set\\(__px_version ")
string(REGEX MATCH "[0-9][0-9.]*" template_version "${line}")
if(NOT template_version VERSION_EQUAL PX_VERSION)
  message(FATAL_ERROR "template/cmake/px/px.cmake has px ${template_version}, framework/version.cmake ${PX_VERSION}: keep them equal")
endif()
file(STRINGS "${repo}/pyproject.toml" line REGEX "^version = ")
if(NOT line STREQUAL "version = \"${PX_VERSION}\"")
  message(FATAL_ERROR "pyproject.toml has '${line}', framework/version.cmake ${PX_VERSION}: keep them equal")
endif()
# New projects are written for this px: the template declares its major.minor.
string(REGEX MATCH "^[0-9]+\\.[0-9]+" px_major_minor "${PX_VERSION}")
file(STRINGS "${repo}/template/CMakeLists.txt" line REGEX "^px_pre_project\\(")
if(NOT line STREQUAL "px_pre_project(PX_VERSION ${px_major_minor})")
  message(FATAL_ERROR "template/CMakeLists.txt has '${line}', not 'px_pre_project(PX_VERSION ${px_major_minor})'")
endif()
# The compat window: in 0.x this minor, or the one before; from 1.0, the major.
string(REGEX MATCH "^[0-9]+" px_major "${PX_VERSION}")
string(REGEX MATCH "[0-9]+$" px_minor "${px_major_minor}")
string(REPLACE "." ";" oldest_parts "${PX_COMPAT_OLDEST}")
list(GET oldest_parts 0 oldest_major)
list(GET oldest_parts 1 oldest_minor)
math(EXPR px_minor_before "${px_minor} - 1")
if(PX_COMPAT_OLDEST VERSION_GREATER px_major_minor OR NOT oldest_major EQUAL px_major
    OR (px_major EQUAL 0 AND oldest_minor LESS px_minor_before))
  message(FATAL_ERROR "framework/version.cmake: PX_COMPAT_OLDEST ${PX_COMPAT_OLDEST} must be ${px_major_minor}"
    " or, in 0.x, the minor before it")
endif()
string(REPLACE "." "\\." px_version_regex "${PX_VERSION}")
set(deps_dir "${CMAKE_CURRENT_SOURCE_DIR}/.deps")
set(common -G Ninja -D CMAKE_BUILD_TYPE=Debug -D PX_WARNINGS_AS_ERRORS=ON -D PX_USE_COMPILE_COMMANDS=OFF
  -D "PX_DEPS_DIR=${deps_dir}" -D "PX_DIR=${repo}/framework" -D PX_DEPS_LOCK=)

# Template project fixtures (with projects/) are laid over copies of the
# template first, into <this build dir>/<name> (prepare.cmake); `just prepare`
# makes the same copies, for px (the CLI) in them.
add_test(NAME prepare COMMAND ${CMAKE_COMMAND} -D "OUT=${CMAKE_CURRENT_BINARY_DIR}"
  -P "${CMAKE_CURRENT_SOURCE_DIR}/prepare.cmake")
set_tests_properties(prepare PROPERTIES FIXTURES_SETUP prepared)
set(libs "${CMAKE_CURRENT_BINARY_DIR}/libs_with_deps")
set(nested "${CMAKE_CURRENT_BINARY_DIR}/nested_px_tsan_lock")

# px's CLI (cli/, pyproject.toml), installed editable into a venv of its own; then, in the
# libs_with_deps copy (PX_DIR, PX_DEPS_DIR in the environment), `px list` finds its targets.
find_program(uv_exe uv)
if(uv_exe)
  set(px_venv "${CMAKE_CURRENT_BINARY_DIR}/px_cli")
  if(WIN32)
    set(px_cli "${px_venv}/Scripts/px.exe")
    set(px_python "${px_venv}/Scripts/python.exe")
    set(px_test_packages pywinpty==3.1.2)  # a pseudoterminal (add_ask.py)
  else()
    set(px_cli "${px_venv}/bin/px")
    set(px_python "${px_venv}/bin/python")
    set(px_test_packages "")
  endif()
  add_test(NAME px_cli_venv COMMAND ${uv_exe} venv -q --allow-existing "${px_venv}")
  add_test(NAME px_cli_install COMMAND ${uv_exe} pip install -q --python "${px_venv}" -e "${repo}" ${px_test_packages})
  add_test(NAME px_cli_list COMMAND ${px_cli} list)
  # After a preset configure, from its px_targets.txt (lib kinds): one-file
  # tests (px_make_tests) by their test names.
  # (The template project configures on Linux and macOS only.)
  if(NOT WIN32)
    add_test(NAME px_cli_list_one_file_tests COMMAND ${px_cli} list)
    set_tests_properties(px_cli_list_one_file_tests PROPERTIES FIXTURES_REQUIRED "px_cli;template_example_project_configure_done"
      WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/template_example_project"
      PASS_REGULAR_EXPRESSION "core \\(header-only\\)\n\nTests[^\n]*\n +test_app\n +test_core\n +test_format_int\n +test_format_str\n"
      FAIL_REGULAR_EXPRESSION "No target list")
  endif()
  set_tests_properties(px_cli_venv PROPERTIES FIXTURES_SETUP px_cli_venv_done)
  set_tests_properties(px_cli_install PROPERTIES FIXTURES_REQUIRED px_cli_venv_done FIXTURES_SETUP px_cli)
  set(px_cli_env "PX_DIR=set:${repo}/framework;PX_DEPS_DIR=set:${deps_dir}")
  set_tests_properties(px_cli_list PROPERTIES FIXTURES_REQUIRED "px_cli;prepared" WORKING_DIRECTORY "${libs}"
    ENVIRONMENT_MODIFICATION "${px_cli_env}"
    PASS_REGULAR_EXPRESSION "Executables[^\n]*\n +tool\n")
  # Names as px list shows them: core is myproj_core, format_int test_format_int.
  if(NOT WIN32)
    add_test(NAME px_cli_build_lib_name COMMAND ${px_cli} build core)
    add_test(NAME px_cli_test_one_file_name COMMAND ${px_cli} test format_int)
    set_tests_properties(px_cli_build_lib_name px_cli_test_one_file_name PROPERTIES
      FIXTURES_REQUIRED "px_cli;template_example_project_build_done" RESOURCE_LOCK template_example_project
      WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/template_example_project"
      ENVIRONMENT_MODIFICATION "${px_cli_env}" FAIL_REGULAR_EXPRESSION "unknown target|No tests were found")
    set_tests_properties(px_cli_test_one_file_name PROPERTIES
      PASS_REGULAR_EXPRESSION "100% tests passed(, 0 tests failed)? out of 1\n")
  endif()
  # No command: the help (exit 0, outside any project).
  add_test(NAME px_cli_no_command COMMAND ${px_cli})
  set_tests_properties(px_cli_no_command PROPERTIES FIXTURES_REQUIRED px_cli WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
    PASS_REGULAR_EXPRESSION "^usage: px [^\n]*<command>.*  user ")
  # px docs, outside any project: the topics, then one (from the checkout,
  # editable); the built wheel ships them.
  add_test(NAME px_cli_docs_list COMMAND ${px_cli} docs)
  add_test(NAME px_cli_docs COMMAND ${px_cli} docs migrating)
  set_tests_properties(px_cli_docs_list PROPERTIES FIXTURES_REQUIRED px_cli WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
    PASS_REGULAR_EXPRESSION "^  start +Quick start \\(the README\\)\n.* migrating +Migrating a project\n")
  set_tests_properties(px_cli_docs PROPERTIES FIXTURES_REQUIRED px_cli WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
    PASS_REGULAR_EXPRESSION "^# Migrating a project\n")
  add_test(NAME px_cli_clean_readonly COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}" -D "TEMPLATE=${repo}/template"
    -D "DIR=${CMAKE_CURRENT_BINARY_DIR}/clean_readonly" -P "${CMAKE_CURRENT_SOURCE_DIR}/clean_readonly.cmake")
  set_tests_properties(px_cli_clean_readonly PROPERTIES FIXTURES_REQUIRED px_cli
    PASS_REGULAR_EXPRESSION "removed read-only files")
  # Args of the program without `--`: px says where they go.
  add_test(NAME px_cli_run_args_hint COMMAND ${px_cli} run tool --foo)
  set_tests_properties(px_cli_run_args_hint PROPERTIES FIXTURES_REQUIRED "px_cli;prepared" WORKING_DIRECTORY "${libs}"
    ENVIRONMENT_MODIFICATION "${px_cli_env}" PASS_REGULAR_EXPRESSION "go after `--` \\(px run tool -- --foo\\)")
  # px run without a name; the root compile_commands.json follows the preset
  # of a build of one target.
  add_test(NAME px_cli_run_only_exe COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}" -D "TEMPLATE=${repo}/template"
    -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/run_only_exe"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/run_only_exe.cmake")
  set_tests_properties(px_cli_run_only_exe PROPERTIES FIXTURES_REQUIRED px_cli
    PASS_REGULAR_EXPRESSION "px run without a name: checked")
  # px add, link, unlink, remove, with their questions.
  add_test(NAME px_cli_add COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}" -D "PYTHON=${px_python}"
    -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/add"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/add.cmake")
  set_tests_properties(px_cli_add PROPERTIES FIXTURES_REQUIRED px_cli PASS_REGULAR_EXPRESSION "px add, link, unlink, remove: checked")
  add_test(NAME px_cli_update COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}" -D "PYTHON=${px_python}"
    -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/update"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/update.cmake")
  set_tests_properties(px_cli_update PROPERTIES FIXTURES_REQUIRED px_cli PASS_REGULAR_EXPRESSION "px update: checked")
  # Pinned to another minor: that release's px from the project's checkout
  # of it (.deps/px-v<x>), with no uvx (offline); without one, the uvx note.
  add_test(NAME px_cli_delegate_offline COMMAND ${CMAKE_COMMAND} -D "PX_CLI=${px_cli}"
    -D "DIR=${CMAKE_CURRENT_BINARY_DIR}/delegate_offline" -P "${CMAKE_CURRENT_SOURCE_DIR}/delegate_offline.cmake")
  set_tests_properties(px_cli_delegate_offline PROPERTIES FIXTURES_REQUIRED px_cli)
  add_test(NAME px_cli_wheel COMMAND ${CMAKE_COMMAND} -D "UV=${uv_exe}" -D "REPO=${repo}"
    -D "OUT=${CMAKE_CURRENT_BINARY_DIR}/px_wheel" -P "${CMAKE_CURRENT_SOURCE_DIR}/wheel.cmake")
  # The fixture's CMakeUserPresets.json includes its personal preset file
  # (cmake/presets/users/kit.json, as `px user` writes): a configure preset
  # with no build or test preset of its name; px builds and tests its dir.
  add_test(NAME px_cli_user_preset COMMAND ${px_cli} test --preset user_kit)
  set_tests_properties(px_cli_user_preset PROPERTIES FIXTURES_REQUIRED "px_cli;prepared" WORKING_DIRECTORY "${libs}"
    ENVIRONMENT_MODIFICATION "${px_cli_env}"
    PASS_REGULAR_EXPRESSION "100% tests passed" FAIL_REGULAR_EXPRESSION "No such (build|test) preset")
  find_program(clangxx_exe clang++)
  find_program(gxx_exe g++)
  if(CMAKE_HOST_LINUX AND clangxx_exe AND gxx_exe)
    add_test(NAME px_cli_compiler_flags COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}" -D "TEMPLATE=${repo}/template"
      -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/compiler_flags"
      -P "${CMAKE_CURRENT_SOURCE_DIR}/compiler_flags.cmake")
    set_tests_properties(px_cli_compiler_flags PROPERTIES FIXTURES_REQUIRED px_cli
      PASS_REGULAR_EXPRESSION "compiler flags: a preset each")
  endif()
  # Its console's code page is shared with the other tests' on Windows.
  add_test(NAME px_cli_accents COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}" -D "TEMPLATE=${repo}/template"
    -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/accents"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/accents.cmake")
  set_tests_properties(px_cli_accents PROPERTIES FIXTURES_REQUIRED px_cli RUN_SERIAL "${WIN32}"
    PASS_REGULAR_EXPRESSION "accents: built once")
  # px migrate-check: the moved StateData.cpp pairs with its old path, the
  # stale copy and the dropped Gone.cpp are named, generated sources skipped
  # (old_build's too). Of the main.cpp files, Launcher's pairs by its dir; the
  # others share only the name, so they are listed, not paired. tests/ and
  # IOT/, each on one side only, print as one line.
  # new.json becomes the root compile_commands.json (ignored by git).
  set(migrate "${CMAKE_CURRENT_BINARY_DIR}/migrate_check")
  add_test(NAME px_cli_migrate_check_copy COMMAND ${CMAKE_COMMAND} -E copy_directory "${fixtures}/migrate_check" "${migrate}")
  add_test(NAME px_cli_migrate_check_new
    COMMAND ${CMAKE_COMMAND} -E copy "${migrate}/new.json" "${migrate}/compile_commands.json")
  add_test(NAME px_cli_migrate_check COMMAND ${px_cli} migrate-check old.json)
  set_tests_properties(px_cli_migrate_check_copy PROPERTIES FIXTURES_SETUP migrate_check_copied)
  set_tests_properties(px_cli_migrate_check_new PROPERTIES
    FIXTURES_REQUIRED migrate_check_copied FIXTURES_SETUP migrate_check_ready)
  set_tests_properties(px_cli_migrate_check PROPERTIES FIXTURES_REQUIRED "px_cli;migrate_check_ready"
    WORKING_DIRECTORY "${migrate}"
    PASS_REGULAR_EXPRESSION "3 sources in both builds\nOnly in the new build:\n  projects/Other/StateData\\.cpp \\(the old build has 1 [^\n]*\n  tests/ \\(2 sources\\)\nOnly in the old build[^\n]*\n  [^\n]*/old/POET/Gone\\.cpp\n  [^\n]*/old/POET/IOT/ \\(2 sources\\)\nOnly the name matches[^\n]*\n  main\\.cpp:\n    new: projects/LicenseGenerator/main\\.cpp\n    new: projects/poet-creator/main\\.cpp\n    old: [^\n]*/old/POET/main\\.cpp")
endif()

# <name>_configure and <name>_build tests of SOURCE into BIN (default
# <this build dir>/<name>); the build sets up fixture <name>.
function(add_fixture name)
  cmake_parse_arguments(ARG "" "SOURCE;BIN" "AFTER;ARGS" ${ARGN})
  if(NOT ARG_BIN)
    set(ARG_BIN "${CMAKE_CURRENT_BINARY_DIR}/${name}")
  endif()
  add_test(NAME ${name}_configure
    COMMAND ${CMAKE_COMMAND} --fresh -S "${ARG_SOURCE}" -B "${ARG_BIN}" ${common} ${ARG_ARGS})
  add_test(NAME ${name}_build COMMAND ${CMAKE_COMMAND} --build "${ARG_BIN}")
  set_tests_properties(${name}_configure PROPERTIES
    FIXTURES_SETUP ${name}_configured FIXTURES_REQUIRED "${ARG_AFTER}")
  set_tests_properties(${name}_build PROPERTIES
    FIXTURES_SETUP ${name} FIXTURES_REQUIRED ${name}_configured)
endfunction()

# libs_with_deps (shared, static and header-only libs with patched deps) built,
# tested and installed (libs_<variant>, in its copy's .build/<variant> and
# .install/<variant>), then used from a plain CMake project (consume_<variant>).
# Its tests check, where they apply: LSan reports test_leak, hardening aborts
# test_hardened (fortify in Release, STL assertions in Debug), MSan reports
# test_uninit.
# - release_lto_asan: Release (LTO, PCH) with ASan + UBSan, used from a plain
#   Release build, which has neither: installed archives must hold no LTO
#   objects, and libs must bring the sanitizer runtime;
# - multi_config: Ninja Multi-Config, every config built, tested and
#   installed, each into its own prefix (no debug postfix: configs share file
#   names), the Release one consumed;
# - debug_release_deps (Windows): Debug with Release deps, which must keep
#   the project's debug CRT (MSVC can't link two CRTs).
# Windows has no LSan, and cl no UBSan.
set(variants release_lto_asan multi_config)
if(WIN32)
  list(APPEND variants debug_release_deps)
endif()
foreach(variant IN LISTS variants)
  set(lib libs_${variant})
  set(bin "${libs}/.build/${variant}")
  set(args "")
  set(consumer_args "")
  set(configs "")
  if(variant STREQUAL "release_lto_asan")
    set(args -D CMAKE_BUILD_TYPE=Release -D PX_ENABLE_ASAN=ON -D PX_USE_PCH=ON)
    if(NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
      list(APPEND args -D PX_ENABLE_UBSAN=ON)
    endif()
    set(consumer_args -D CMAKE_BUILD_TYPE=Release)
  elseif(variant STREQUAL "multi_config")
    set(configs Debug Release)
    # The plain build (default target) builds every config.
    set(args -G "Ninja Multi-Config" "-DCMAKE_CONFIGURATION_TYPES=Debug$<SEMICOLON>Release"
      -D CMAKE_CROSS_CONFIGS=all -D CMAKE_DEFAULT_CONFIGS=all)
    set(consumer_args -D CMAKE_BUILD_TYPE=Release)
  elseif(variant STREQUAL "debug_release_deps")
    set(args -D PX_DEPS_BUILD_TYPE=Release)
    set(consumer_args -D CMAKE_BUILD_TYPE=Debug)
  endif()
  set(prefix "${libs}/.install/${variant}")
  add_fixture(${lib} SOURCE "${libs}" BIN "${bin}" AFTER prepared ARGS -D "CMAKE_INSTALL_PREFIX=${prefix}" ${args})
  set_tests_properties(${lib}_configure PROPERTIES FAIL_REGULAR_EXPRESSION "CMAKE_DEBUG_POSTFIX;plain[ \n]+variable;a dep's configure warning")
  # Each public header on its own, but not hdr's detail/length.inl (not
  # self-contained), which consume_* use from the install.
  if(variant STREQUAL "release_lto_asan")
    add_test(NAME ${lib}_verify_headers COMMAND ${CMAKE_COMMAND} --build "${bin}" --target verify_headers)
    set_tests_properties(${lib}_verify_headers PROPERTIES FIXTURES_REQUIRED ${lib}
      FAIL_REGULAR_EXPRESSION "length\\.inl")
  endif()
  set(installs ${lib}_install)
  set(consumer_prefix "${prefix}")
  if(configs)
    set(installs "")
    foreach(config IN LISTS configs)
      add_test(NAME ${lib}_install_${config}
        COMMAND ${CMAKE_COMMAND} --install "${bin}" --config ${config} --prefix "${prefix}/${config}")
      list(APPEND installs ${lib}_install_${config})
    endforeach()
    set(consumer_prefix "${prefix}/Release")
  else()
    add_test(NAME ${lib}_install COMMAND ${CMAKE_COMMAND} --install "${bin}")
    # A sanitizer build installs, warned (its libs carry the runtime).
    if(variant STREQUAL "release_lto_asan")
      set_tests_properties(${lib}_install PROPERTIES
        PASS_REGULAR_EXPRESSION "px: this build has asan[^\n]*on\.")
    endif()
  endif()
  set(tests ${installs})
  if(configs)
    foreach(config IN LISTS configs)
      add_test(NAME ${lib}_test_${config}
        COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${bin}" -C ${config} --output-on-failure)
      list(APPEND tests ${lib}_test_${config})
    endforeach()
    # `just run`'s path file: the default config's exe.
    if(NOT WIN32)
      add_test(NAME ${lib}_run_path COMMAND sh -c "\"$(cat \"$0/exe/tool\")\" && grep -q /Debug/ \"$0/exe/tool\"" "${bin}")
      list(APPEND tests ${lib}_run_path)
    endif()
  else()
    add_test(NAME ${lib}_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${bin}" --output-on-failure)
    list(APPEND tests ${lib}_test)
  endif()
  set_tests_properties(${tests} PROPERTIES FIXTURES_REQUIRED ${lib})
  set_tests_properties(${installs} PROPERTIES FIXTURES_SETUP ${lib}_installed)

  set(consumer consume_${variant})
  add_fixture(${consumer} SOURCE "${fixtures}/find_package_consumer" AFTER ${lib}_installed
    ARGS -D "CMAKE_PREFIX_PATH=${consumer_prefix}" ${consumer_args})
  add_test(NAME ${consumer}_run COMMAND ${consumer}/consumer)
  set_tests_properties(${consumer}_run PROPERTIES FIXTURES_REQUIRED ${consumer})
  if(WIN32)
    # No RPATH: the installed DLLs through PATH.
    cmake_path(NATIVE_PATH consumer_prefix native)
    set_tests_properties(${consumer}_run PROPERTIES ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:${native}\\bin")
  endif()
endforeach()

# The installed lib after another fmt version is loaded: configure must stop.
add_test(NAME dep_version_conflict
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/dep_version_conflict" -B dep_version_conflict -G Ninja
    -D "CMAKE_PREFIX_PATH=${libs}/.install/release_lto_asan"
    -D "fmt_DIR=${fixtures}/dep_version_conflict/fmt")
set_tests_properties(dep_version_conflict PROPERTIES
  FIXTURES_REQUIRED libs_release_lto_asan_installed
  PASS_REGULAR_EXPRESSION "lib was built with fmt 11\\.1\\.4, but fmt 10\\.0\\.0 is already loaded")

# A deps.lock of a newer format: configure must stop, not misread it.
file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/lock_format_newer.lock" "format 2\n")
add_test(NAME lock_format_newer_refused
  COMMAND ${CMAKE_COMMAND} --fresh -S "${libs}" -B "${libs}/.build/lock_format_newer" ${common}
    -D "PX_DEPS_LOCK=${CMAKE_CURRENT_BINARY_DIR}/lock_format_newer.lock")
set_tests_properties(lock_format_newer_refused PROPERTIES FIXTURES_REQUIRED prepared
  PASS_REGULAR_EXPRESSION "'format[ \n]+2'")

# Coverage (PX_ENABLE_COVERAGE) of libs_with_deps' tests, in its copy's
# .build/coverage, with the compiler's tool (configs/coverage.cmake): only
# where it's installed (CI installs it). The summary must name a lib source.
if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
  find_program(coverage_tool gcovr)
elseif(CMAKE_CXX_COMPILER_ID STREQUAL "AppleClang")
  execute_process(COMMAND xcrun -f llvm-cov OUTPUT_VARIABLE coverage_tool OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
elseif(CMAKE_CXX_COMPILER_ID MATCHES "Clang")
  file(REAL_PATH "${CMAKE_CXX_COMPILER}" cxx)
  cmake_path(GET cxx PARENT_PATH cxx_dir)
  string(REGEX MATCH "^[0-9]+" cxx_major "${CMAKE_CXX_COMPILER_VERSION}")
  find_program(coverage_tool NAMES llvm-cov-${cxx_major} llvm-cov HINTS "${cxx_dir}")
elseif(MSVC)
  find_program(coverage_tool OpenCppCoverage HINTS "$ENV{ProgramFiles}/OpenCppCoverage")
endif()
if(coverage_tool)
  add_fixture(libs_coverage SOURCE "${libs}" BIN "${libs}/.build/coverage" AFTER prepared ARGS -D PX_ENABLE_COVERAGE=ON)
  add_test(NAME libs_coverage_report COMMAND ${CMAKE_COMMAND} --build "${libs}/.build/coverage" --target coverage)
  set_tests_properties(libs_coverage_report PROPERTIES FIXTURES_REQUIRED libs_coverage
    PASS_REGULAR_EXPRESSION "stat\\.cpp" FAIL_REGULAR_EXPRESSION "CMake Error")
else()
  message(STATUS "No coverage tool for ${CMAKE_CXX_COMPILER_ID}: libs_coverage skipped")
endif()

# px versions find_package must reject: another major, and in 0.x another minor.
foreach(request 1.0 0.0)
  add_test(NAME px_version_rejected_${request}
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_rejected" -B px_version_rejected_${request}
      -D REQUEST=${request})
  set_tests_properties(px_version_rejected_${request} PROPERTIES
    PASS_REGULAR_EXPRESSION "compatible[ \n]+with requested version \"${request}\"")
endforeach()

# ... and accept the oldest release in the compat window (PX_COMPAT_OLDEST),
# rejecting the one before it (in 0.x).
add_test(NAME px_version_accepted_oldest
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_rejected" -B px_version_accepted_oldest
    -D REQUEST=${PX_COMPAT_OLDEST}.0)
if(oldest_major EQUAL 0 AND oldest_minor GREATER 0)
  math(EXPR below_oldest "${oldest_minor} - 1")
  set(below_oldest 0.${below_oldest})
  add_test(NAME px_version_rejected_below_oldest
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_rejected" -B px_version_rejected_below_oldest
      -D REQUEST=${below_oldest}.0)
  set_tests_properties(px_version_rejected_below_oldest PROPERTIES
    PASS_REGULAR_EXPRESSION "compatible[ \n]+with requested version \"${below_oldest}.0\"")
endif()

# A range's upper end (cmake/px/px.cmake asks an installed px for its own
# minor): this px is refused below it, accepted within it.
string(REGEX MATCH "^([0-9]+)\\.([0-9]+)" _ "${px_major_minor}")
math(EXPR next_minor "${CMAKE_MATCH_2} + 1")
add_test(NAME px_version_rejected_range
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_rejected" -B px_version_rejected_range
    "-DREQUEST=${PX_COMPAT_OLDEST}.0...<${px_major_minor}")
set_tests_properties(px_version_rejected_range PROPERTIES
  PASS_REGULAR_EXPRESSION "compatible[ \n]+with requested version range")
add_test(NAME px_version_accepted_range
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_rejected" -B px_version_accepted_range
    "-DREQUEST=${px_major_minor}.0...<${CMAKE_MATCH_1}.${next_minor}")

# px's macros leave only its state in the project's scope.
add_test(NAME scope_clean
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B scope_clean -G Ninja
    -D COMPAT=${px_major_minor} -D CASE=scope -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(scope_clean PROPERTIES PASS_REGULAR_EXPRESSION "px scope: clean")

# A static lib copied into several shared libs is warned, naming them; not
# past a shared lib (b reaches fmt through a), not with DUPLICATE_OK.
add_test(NAME duplicate_archive
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B duplicate_archive -G Ninja
    -D CASE=duplicate_archive -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(duplicate_archive PROPERTIES
  PASS_REGULAR_EXPRESSION "px warning: Static libs copied into several shared libs[^\n]*: api_misuse::state \\(in api_misuse::a, api_misuse::b\\), fmt::fmt \\(in api_misuse::a, api_misuse::c\\)\\."
  FAIL_REGULAR_EXPRESSION "CMake Error")
add_test(NAME duplicate_archive_ok
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B duplicate_archive_ok -G Ninja
    -D CASE=duplicate_archive -D DUP_OK=DUPLICATE_OK -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(duplicate_archive_ok PROPERTIES
  PASS_REGULAR_EXPRESSION "api_misuse::c -> " FAIL_REGULAR_EXPRESSION "CMake Error|copied into several")

# Across px projects: the outermost compares a nested one's shared libs too,
# once (the nested project's own pass doesn't repeat it).
# Also: the untyped -D PX_DEPS_DIR records no project default (its PATH
# probe turned absolute), so the nested project lists no option change.
add_test(NAME duplicate_archive_nested
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B duplicate_archive_nested -G Ninja
    -D CASE=duplicate_nested -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(duplicate_archive_nested PROPERTIES
  PASS_REGULAR_EXPRESSION "copied into several shared libs[^\n]*: fmt::fmt \\(in api_misuse::a, child::x\\)\\. "
  FAIL_REGULAR_EXPRESSION "CMake Error|api_misuse::state \\(in|copied into several[^\n]*\n(.*\n)*.*copied into several|defaults[ \n]+changed")

# A nested px project's option defaults don't fight the parent's: a second
# configure changes nothing and warns nothing.
add_test(NAME options_nested
  COMMAND sh -c "\"$0\" --fresh \"$@\" >/dev/null && \"$0\" \"$@\"" ${CMAKE_COMMAND}
    -S "${fixtures}/api_misuse" -B options_nested -G Ninja -D COMPAT=${px_major_minor}
    -D CASE=nested_options -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(options_nested PROPERTIES
  PASS_REGULAR_EXPRESSION "Options -> the parent px project's, not this one's defaults \\(PX_USE_LTO OFF\\)"
  FAIL_REGULAR_EXPRESSION "CMake Error|defaults[ \n]+changed|CMake Warning")

# End-of-configure warnings are a plain "px warning:" line, not a CMake
# Warning with px's call stack.
add_test(NAME warnings_late_plain_line
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B warnings_late_plain_line -G Ninja
    -D LATE_WARNINGS=baseline -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(warnings_late_plain_line PROPERTIES
  PASS_REGULAR_EXPRESSION "px warning: [^\n]*CMakeLists\\.txt sets PX_WARNINGS after px_post_project"
  FAIL_REGULAR_EXPRESSION "CMake Error|CMake Warning")
# A dep's configure says only its errors, not its warnings (noisy_dep/).
# Deps build as the project (_project), unless PX_DEPS_BUILD_TYPE (_option).
foreach(case_args_regex
    "project|-DCMAKE_BUILD_TYPE=Debug|Build type of deps -> the project's \\(Debug;.*fmt builds as: Debug\n"
    "option|-DCMAKE_BUILD_TYPE=Debug,-DPX_DEPS_BUILD_TYPE=Release|Build type of deps -> Release \\(PX_DEPS_BUILD_TYPE\\).*fmt builds as: Release\n")
  string(REPLACE "|" ";" case_args_regex "${case_args_regex}")
  list(GET case_args_regex 0 case)
  list(GET case_args_regex 1 args)
  list(GET case_args_regex 2 regex)
  string(REPLACE "," ";" args "${args}")
  add_test(NAME deps_build_type_${case}
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B deps_build_type_${case} -G Ninja
      -D CASE=deps_build_type ${args} -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
  set_tests_properties(deps_build_type_${case} PROPERTIES PASS_REGULAR_EXPRESSION "${regex}")
endforeach()

# PX_DEPS_MIRROR: a GITHUB dep fetched from a local mirror; its stamp (and
# so the lock) keeps the github URL.
set(mirror_bin "${CMAKE_CURRENT_BINARY_DIR}/deps_mirror")
add_test(NAME deps_mirror
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B "${mirror_bin}" -G Ninja
    -D CASE=mirror -D "PX_DEPS_DIR=${mirror_bin}/deps" -D PX_DEPS_LOCK=
    "-DPX_DEPS_MIRROR=https://gitlab.com/=https://px.invalid/;https://github.com/=${mirror_bin}/mirror/")
set_tests_properties(deps_mirror PROPERTIES PASS_REGULAR_EXPRESSION
  "From fetch -> noisy::noisy  \\(mirror: [^\n]*deps_mirror/mirror/org/noisy\\.git\\).*stamp: https://github\\.com/org/noisy\\.git@v1\n.*Build files have")
add_test(NAME deps_mirror_malformed
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B "${mirror_bin}_malformed" -G Ninja
    -D CASE=mirror -D "PX_DEPS_DIR=${mirror_bin}_malformed/deps" -D PX_DEPS_LOCK= -D "PX_DEPS_MIRROR=https://github.com/")
set_tests_properties(deps_mirror_malformed PROPERTIES PASS_REGULAR_EXPRESSION "isn't <url prefix>=<mirror prefix>")

add_test(NAME dep_messages_hidden
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B dep_messages_hidden -G Ninja
    -D CASE=dep_messages -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(dep_messages_hidden PROPERTIES
  PASS_REGULAR_EXPRESSION "-> noisy::noisy" FAIL_REGULAR_EXPRESSION "CMake Error|noisy dep's configure warning")
# A dep's global RULE_LAUNCH_* are undone, the project's own one kept: silently
# for a compiler cache, warned for another launcher.
set(launchers_kept "COMPILE launcher: ''.*LINK launcher: ''.*CUSTOM launcher: 'own_launcher'")
foreach(case_launcher "cache|/usr/bin/ccache" "other|distcc")
  string(REPLACE "|" ";" case_launcher "${case_launcher}")
  list(GET case_launcher 0 case)
  list(GET case_launcher 1 launcher)
  add_test(NAME dep_launcher_${case}
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B dep_launcher_${case} -G Ninja
      -D CASE=dep_launcher -D DEP_LAUNCHER:STRING=${launcher} -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
endforeach()
set_tests_properties(dep_launcher_cache PROPERTIES
  PASS_REGULAR_EXPRESSION "${launchers_kept}" FAIL_REGULAR_EXPRESSION "CMake Error|global[ \n]+launchers")
set_tests_properties(dep_launcher_other PROPERTIES
  PASS_REGULAR_EXPRESSION "global[ \n]+launchers.*RULE_LAUNCH_COMPILE[ \n]+'distcc'.*${launchers_kept}"
  FAIL_REGULAR_EXPRESSION "CMake Error")
# A dep's cache entries own targets would read are removed, INTERNAL ones too,
# as is its include(CTest)'s BUILD_TESTING; the project's -D ones are kept.
add_test(NAME dep_cache_undone
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B dep_cache_undone -G Ninja
    -D CASE=dep_cache -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(dep_cache_undone PROPERTIES
  PASS_REGULAR_EXPRESSION "px[ \n]+undid[ \n]+them.*CMAKE_CXX_COMPILER_LAUNCHER.*-> noisy::noisy"
  FAIL_REGULAR_EXPRESSION "CMake Error|still cached")
add_test(NAME dep_cache_kept
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B dep_cache_kept -G Ninja
    -D CASE=dep_cache -D BUILD_TESTING=ON -D CMAKE_JOB_POOL_LINK= -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(dep_cache_kept PROPERTIES
  PASS_REGULAR_EXPRESSION "still cached: CMAKE_JOB_POOL_LINK=\n.*still cached: BUILD_TESTING=ON"
  FAIL_REGULAR_EXPRESSION "CMake Error")
# Written for an older px (api_misuse declares 0.2 unless -D COMPAT): logged.
add_test(NAME compat_logged
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B compat_logged -G Ninja
    -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(compat_logged PROPERTIES
  PASS_REGULAR_EXPRESSION "Compat  -> written for px 0\\.2: the CHANGELOG lists what changed since"
  FAIL_REGULAR_EXPRESSION "CMake Error")

# A dep's submodules: all by default (recursive), completed in an older
# checkout, SUBMODULES <path>/OFF, a PATCH into one, the local-edit recipe.
add_test(NAME dep_submodules
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/dep_submodules" -P "${CMAKE_CURRENT_SOURCE_DIR}/submodules.cmake")
set_tests_properties(dep_submodules PROPERTIES PASS_REGULAR_EXPRESSION "submodules: all cases passed")

# The Runtime and Development install components, a dep's files in one of
# them, and SHARED libs' soname (ELF names).
if(CMAKE_HOST_LINUX)
  add_test(NAME install_components
    COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
      -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/install_components" -P "${CMAKE_CURRENT_SOURCE_DIR}/install_components.cmake")
  set_tests_properties(install_components PROPERTIES PASS_REGULAR_EXPRESSION "install components: all cases passed")
endif()

# add_test() under projects/ reaches ctest; in a px_make_* dir it's warned.
add_test(NAME stray_tests
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/stray_tests" -P "${CMAKE_CURRENT_SOURCE_DIR}/stray_tests.cmake")
set_tests_properties(stray_tests PROPERTIES PASS_REGULAR_EXPRESSION "add_test\\(\\) under projects/: in ctest")

add_test(NAME dep_cache_versions
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/dep_cache_versions" -P "${CMAKE_CURRENT_SOURCE_DIR}/dep_cache.cmake")
set_tests_properties(dep_cache_versions PROPERTIES PASS_REGULAR_EXPRESSION "gone with its version" FAIL_REGULAR_EXPRESSION "CMake Error")

add_test(NAME dep_quirks
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/dep_quirks" -P "${CMAKE_CURRENT_SOURCE_DIR}/dep_quirks.cmake")
set_tests_properties(dep_quirks PROPERTIES PASS_REGULAR_EXPRESSION "deps' own ways: handled")

# A lib of a nested px project in an installed lib's interface.
add_test(NAME nested_install
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/nested_install" -P "${CMAKE_CURRENT_SOURCE_DIR}/nested_install.cmake")
set_tests_properties(nested_install PROPERTIES PASS_REGULAR_EXPRESSION "nested px project: packaged")

# A dep installing more than the project uses.
add_test(NAME dep_install_unused
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/dep_install" -P "${CMAKE_CURRENT_SOURCE_DIR}/dep_install.cmake")
set_tests_properties(dep_install_unused PROPERTIES PASS_REGULAR_EXPRESSION "unused targets a dep installs: built")

# verify_headers' ../ include check (utils/check_includes.cmake).
add_test(NAME includes
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/includes" -P "${CMAKE_CURRENT_SOURCE_DIR}/includes.cmake")
set_tests_properties(includes PROPERTIES PASS_REGULAR_EXPRESSION "leaving their target: caught")

add_test(NAME glob
  COMMAND ${CMAKE_COMMAND} -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/glob"
    -P "${CMAKE_CURRENT_SOURCE_DIR}/glob.cmake")
set_tests_properties(glob PROPERTIES PASS_REGULAR_EXPRESSION "px_glob matched as documented")

# A dep's NASM sources. x86 ELF objects.
find_program(nasm_exe nasm)
if(CMAKE_HOST_LINUX AND nasm_exe AND CMAKE_HOST_SYSTEM_PROCESSOR STREQUAL "x86_64")
  add_test(NAME nasm
    COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
      -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/nasm" -P "${CMAKE_CURRENT_SOURCE_DIR}/nasm.cmake")
  set_tests_properties(nasm PROPERTIES PASS_REGULAR_EXPRESSION "nasm: built")
endif()

# A GUI exe's macOS bundle: built and run on macOS, only configured from Linux
# (needs Clang, a cross compiler).
find_program(clangxx_exe clang++)
if(APPLE OR (CMAKE_HOST_LINUX AND clangxx_exe))
  add_test(NAME bundle
    COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
      -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/bundle" -D "NATIVE=${APPLE}" -P "${CMAKE_CURRENT_SOURCE_DIR}/bundle.cmake")
  set_tests_properties(bundle PROPERTIES PASS_REGULAR_EXPRESSION "bundle icon and Info.plist in place")
endif()

add_test(NAME lto_cache
  COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
    -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/lto_cache" -P "${CMAKE_CURRENT_SOURCE_DIR}/lto_cache.cmake")
set_tests_properties(lto_cache PROPERTIES PASS_REGULAR_EXPRESSION "LTO cache checked|no LTO cache with this compiler")

# Linker and launcher are px's defaults (configs/linker.cmake, cache.cmake):
# the project's or environment's win. ELF only (px picks no linker elsewhere).
if(NOT WIN32 AND NOT APPLE)
  set(linker_args -G Ninja -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK= -D COMPAT=${px_major_minor})
  foreach(case_args_regex
      "user|-DCMAKE_EXE_LINKER_FLAGS=-fuse-ld=bfd|Linker +-> set by the project or toolchain \\(-fuse-ld=bfd in CMAKE_EXE_LINKER_FLAGS\\)"
      "user_ignores_px_linker|-DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=bfd,-DPX_LINKER=mold|PX_LINKER=mold[ \n]+is[ \n]+ignored"
      "default|-DPX_LINKER=default|Linker +-> the compiler's own \\(PX_LINKER=default\\)"
      "unknown_refused|-DPX_LINKER=gold|auto, default, wild, mold or lld, got 'gold'")
    string(REPLACE "|" ";" case_args_regex "${case_args_regex}")
    list(GET case_args_regex 0 case)
    list(GET case_args_regex 1 args)
    list(GET case_args_regex 2 regex)
    string(REPLACE "," ";" args "${args}")
    add_test(NAME linker_${case}
      COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B linker_${case} ${linker_args} ${args})
    set_tests_properties(linker_${case} PROPERTIES PASS_REGULAR_EXPRESSION "${regex}")
  endforeach()
  # Auto probes wild, mold, lld, in that order.
  add_test(NAME linker_auto
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B linker_auto ${linker_args})
  set_tests_properties(linker_auto PROPERTIES
    PASS_REGULAR_EXPRESSION "Linker +-> (wild \\(|mold \\([^\n]*over wild|lld \\([^\n]*over wild|the compiler's own \\(wild: [^\n]*mold: [^\n]*lld: )")
  # A path with a space reaches the linker as one argument.
  add_test(NAME linker_space
    COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
      -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/linker_space" -P "${CMAKE_CURRENT_SOURCE_DIR}/linker_space.cmake")
  set_tests_properties(linker_space PROPERTIES PASS_REGULAR_EXPRESSION "linked under a path with a space")
  # Checked together first: a compiler refusing one flag loses only that one.
  add_test(NAME hardening_probe
    COMMAND ${CMAKE_COMMAND} -D "PROJECT=${fixtures}/api_misuse" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/hardening_probe"
      -D "CXX=${CMAKE_CXX_COMPILER}" -D "ARGS=${linker_args}" -P "${CMAKE_CURRENT_SOURCE_DIR}/hardening_probe.cmake")
  set_tests_properties(hardening_probe PROPERTIES PASS_REGULAR_EXPRESSION "hardening checks notice each refused flag")
  # LTO is probed with the C++ compiler alone only if C's is of the same toolchain.
  add_test(NAME ipo_other_c_compiler
    COMMAND ${CMAKE_COMMAND} -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/ipo_other_c_compiler"
      -D "CXX=${CMAKE_CXX_COMPILER}" -D PX_VERSION=${px_major_minor} -P "${CMAKE_CURRENT_SOURCE_DIR}/ipo_other_c_compiler.cmake")
  set_tests_properties(ipo_other_c_compiler PROPERTIES PASS_REGULAR_EXPRESSION "IPO/LTO requested but not supported")
  add_test(NAME launcher_user
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B launcher_user ${linker_args}
      -D CMAKE_CXX_COMPILER_LAUNCHER=env)
  set_tests_properties(launcher_user PROPERTIES
    PASS_REGULAR_EXPRESSION "Launcher: set by the project or environment \\(CXX: env\\)"
    FAIL_REGULAR_EXPRESSION "Compiler cache -> [^\n]*CXX")
  # ccache's own cache dir, not one px picks.
  find_program(ccache_exe ccache)
  if(ccache_exe)
    add_test(NAME ccache_dir_own
      COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B ccache_dir_own ${linker_args})
    set_tests_properties(ccache_dir_own PROPERTIES
      PASS_REGULAR_EXPRESSION "Compiler cache -> ccache [^\n]*cache: ccache's own\\)")
    set(ccache_dir_tests ccache_dir_own)
    # Two worktrees of one project share it, debug info included, as the
    # docs set it up (ccache's base_dir, the user's prefix map); px adds none.
    execute_process(COMMAND "${ccache_exe}" --version OUTPUT_VARIABLE ccache_version)
    string(REGEX MATCH "[0-9]+\\.[0-9]+" ccache_version "${ccache_version}")
    if(ccache_version VERSION_GREATER_EQUAL 4.8)
      add_test(NAME ccache_worktrees
        COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
          -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/ccache_worktrees" -D "CCACHE=${ccache_exe}"
          -P "${CMAKE_CURRENT_SOURCE_DIR}/ccache_worktrees.cmake")
      set_tests_properties(ccache_worktrees PROPERTIES
        PASS_REGULAR_EXPRESSION "base_dir [^\n]*ccache_worktrees \\(ccache's config\\).*worktrees share ccache: [0-9]+ hits, 0 misses")
    endif()
  endif()
endif()

# The compiler cache (PX_COMPILER_CACHE, configs/cache.cmake): a name not
# found or unknown stops configure, none sets no launcher, sccache's remote
# storage in the environment makes auto take it, PX_USE_CCACHE=OFF (gone)
# warns and means none.
set(cache_args -G Ninja -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK= -D COMPAT=${px_major_minor})
find_program(sccache_exe sccache)
set(sccache_regex "PX_COMPILER_CACHE=sccache:[ \n]+not[ \n]+found")
set(sccache_remote_regex "Compiler cache -> ccache|Compiler cache -> none")
if(sccache_exe)
  set(sccache_regex "Compiler cache -> sccache for C, CXX \\([^\n]*cache: local")
  set(sccache_remote_regex "Compiler cache -> sccache for C, CXX \\([^\n]*cache: remote, SCCACHE_REDIS_ENDPOINT")
endif()
foreach(case_args_regex
    "none|-DPX_COMPILER_CACHE=none|Compiler cache -> none \\(PX_COMPILER_CACHE\\)"
    "unknown_refused|-DPX_COMPILER_CACHE=buildcache|auto, ccache, sccache or none, got 'buildcache'"
    "sccache|-DPX_COMPILER_CACHE=sccache|${sccache_regex}"
    "use_ccache_gone|-DPX_USE_CCACHE=OFF|PX_USE_CCACHE[ \n]+is[ \n]+gone:[^\n]*\\(taken[ \n]+as[ \n]+none\\).*Compiler cache -> none")
  string(REPLACE "|" ";" case_args_regex "${case_args_regex}")
  list(GET case_args_regex 0 case)
  list(GET case_args_regex 1 args)
  list(GET case_args_regex 2 regex)
  add_test(NAME compiler_cache_${case}
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B compiler_cache_${case} ${cache_args} ${args})
  set_tests_properties(compiler_cache_${case} PROPERTIES PASS_REGULAR_EXPRESSION "${regex}")
endforeach()
# auto with sccache's remote storage set: sccache (configure only, nothing
# reaches the endpoint); without sccache, still ccache or none.
add_test(NAME compiler_cache_auto_remote
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B compiler_cache_auto_remote ${cache_args})
set_tests_properties(compiler_cache_auto_remote PROPERTIES PASS_REGULAR_EXPRESSION "${sccache_remote_regex}")
set(compiler_cache_remote_tests compiler_cache_auto_remote)

# clang-tidy and clang-format by versioned names too (utils/llvm_tools.cmake):
# the wanted major's, the plain name, the newest. Stand-ins are sh scripts.
if(NOT WIN32)
  add_test(NAME llvm_tools_versioned
    COMMAND ${CMAKE_COMMAND} -D "PX_DIR=${repo}/framework" -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/llvm_tools"
      -P "${CMAKE_CURRENT_SOURCE_DIR}/llvm_tools.cmake")
  set_tests_properties(llvm_tools_versioned PROPERTIES PASS_REGULAR_EXPRESSION "versioned names found in order")
endif()

# Misused px calls stop configure (or warn: import_genex_option, moc_header_only, shared_plain). Messages wrap at any space (long paths
# on Windows), so regexes match spaces as [ \n]+.
foreach(case_regex
    "make_unknown|'DEP[ \n]+fmt::fmt'"
    "version_static|VERSION[ \n]+is[ \n]+for[ \n]+SHARED[ \n]+libs"
    "version_bad|VERSION[ \n]+OFF,[ \n]+got[ \n]+'v2'"
    "import_unknown|'OPTION[ \n]+FMT_TEST=OFF'"
    "import_two_sources|one[ \n]+source[ \n]+only"
    "export_unknown|'DEPS[ \n]+Qt6'"
    "export_header|export\\.hpp[ \n]+is[ \n]+the[ \n]+name"
    "source_dir_unknown|not[ \n]+imported[ \n]+with[ \n]+px_import_dependency"
    "internals_twice|INTERNALS_OF[ \n]+api_misuse::ishared:[ \n]+the[ \n]+test[ \n]+links[ \n]+api_misuse::ishared[ \n]+too"
    "internals_twice_late|INTERNALS_OF[ \n]+api_misuse::ishared:[ \n]+the[ \n]+test[ \n]+links[ \n]+api_misuse::ishared[ \n]+too"
    "internals_twice_prefixed|INTERNALS_OF[ \n]+api_misuse::ishared:[ \n]+the[ \n]+test[ \n]+links[ \n]+api_misuse::ishared[ \n]+too"
    "internals_twice_other|INTERNALS_OF[ \n]+api_misuse::ishared:[ \n]+the[ \n]+test[ \n]+links[ \n]+api_misuse::ishared[ \n]+too"
    "internals_static|INTERNALS_OF[ \n]+api_misuse::istatic:[ \n]+for[ \n]+SHARED[ \n]+libs"
    "import_missing|needs[ \n]+TAG"
    "target_include_dir_none|couldn't[ \n]+infer[ \n]+INCLUDE_DIR,[ \n]+the[ \n]+dep[ \n]+has[ \n]+no[ \n]+target"
    "target_include_dir_several|couldn't[ \n]+infer[ \n]+INCLUDE_DIR,[ \n]+its[ \n]+target[ \n]+mydep_extra[ \n]+declares[ \n]+several[ \n]+\\(a,[ \n]+b\\)"
    "target_include_dir_private|couldn't[ \n]+infer[ \n]+INCLUDE_DIR,[ \n]+its[ \n]+target[ \n]+mydep_plain[ \n]+declares[ \n]+no[ \n]+include[ \n]+dir"
    "import_genex_option|OPTIONS[ \n]+hold[ \n]+a[ \n]+generator"
    "no_install_needed|api_misuse_tool[ \n]+\\([^)]*no_install_tool/CMakeLists\\.txt:1\\)[ \n]+is[ \n]+NO_INSTALL,[ \n]+but[ \n]+installed"
    "lto_installed|lto_static/CMakeLists\\.txt:1\\):[ \n]+LTO[ \n]+ON[ \n]+in[ \n]+an[ \n]+installed[ \n]+STATIC"
    "lto_value|LTO[ \n]+ON[ \n]+or[ \n]+LTO[ \n]+OFF,[ \n]+got[ \n]+'yes'"
    "module_private_deps|a[ \n]+MODULE[ \n]+has[ \n]+no[ \n]+consumers"
    "install_kept|Export[ \n]+generated[ \n]+\\(api_misuse[ \n]+::[ \n]+kept\\)"
    "install_exe|INSTALL[ \n]+is[ \n]+for[ \n]+libs"
    "generated_unwritten|api_misuse/CMakeLists\\.txt:[0-9]+:[ \n]+nothing[ \n]+writes[ \n]+[^\n]*blit\\.spv"
    "vendor_public|api_misuse_vlib[ \n]+\\([^)]*vendor_public/CMakeLists\\.txt:1\\)[ \n]+is[ \n]+installed[ \n]+with[ \n]+api_misuse::vendor"
    "module_clash|api_misuse_plug[ \n]+\\([^)]*api_misuse/plug/CMakeLists\\.txt:1\\)[ \n]+and[ \n]+child_plug[ \n]+\\([^)]*dup_nested/plug/CMakeLists\\.txt:1\\)[ \n]+both[ \n]+build"
    "runtime_destination_outside|DESTINATION[ \n]+takes[ \n]+a[ \n]+dir[ \n]+in[ \n]+the[ \n]+exes'[ \n]+dir"
    "shared_plain|BUILD_SHARED_LIBS[ \n]+is[ \n]+set[ \n]+as[ \n]+a[ \n]+plain[ \n]+variable[ \n]+\\(OFF"
    "moc_header_only|Q_NAMESPACE[ \n]+in[ \n]+receiver\\.hpp"
    "system_dep|System[ \n]+->[ \n]+sysdep::alpha[ \n]+\\(sysdep[ \n]+1\\.4,.*Already[ \n]+found[ \n]+->[ \n]+sysdep::alpha.*config:[ \n]+find_dependency\\(sysdep[ \n]+1\\.2[ \n]+COMPONENTS[ \n]+alpha[ \n]+beta\\)"
    "reimport|fmt::fmt-header-only\\):[ \n]+its[ \n]+repo[ \n]+is[ \n]+already[ \n]+configured,[ \n]+by[ \n]+the[ \n]+import[ \n]+of[ \n]+fmt::fmt,[ \n]+so[ \n]+this[ \n]+one's[ \n]+OPTIONS[ \n]+FMT_REIMPORT_PROBE=ON,[ \n]+BUILD_TYPE[ \n]+'Debug'[ \n]+\\(it[ \n]+builds[ \n]+as[ \n]+the[ \n]+project's\\)[ \n]+can't[ \n]+apply.*Build[ \n]+files[ \n]+have"
    "target_own|-> mydep::core  \\(target mydep_core\\).*linked: [^\n]*mydep_core>?\n"
    "target_none|mydep::missing\\):[ \n]+the[ \n]+dep[ \n]+defines[ \n]+none[ \n]+of[ \n]+mydep::missing,[ \n]+missing,[ \n]+mydep_missing,[ \n]+mydep::mydep,[ \n]+mydep,.*Its[ \n]+library[ \n]+targets:[ \n]+mydep_core,[ \n]+mydep_extra,[ \n]+mydep_bundled,[ \n]+mydep_plain\\..*-> mydep::missing  \\(headers only\\).*Configuring[ \n]+done"
    "system_missing|nopkg[ \n]+not[ \n]+found\\.[ \n]+Install[ \n]+it"
    "system_optional|Not[ \n]+found,[ \n]+OPTIONAL[ \n]+->[ \n]+nopkg::x"
    "system_too_old|sysdep[ \n]+2\\.0\\+[ \n]+\\(alpha\\)[ \n]+not[ \n]+found\\.[ \n]+Found[ \n]+only[ \n]+1\\.4"
    "system_no_target|has[ \n]+no[ \n]+sysdep::gamma\\.[ \n]+Its[ \n]+sysdep::[ \n]+targets:[ \n]+sysdep::alpha"
    "legacy_interface|badlib[ \n]+\\(legacy[ \n]+legacy_bad[ \n]+INSTALL,[ \n]+[^)]*api_misuse/CMakeLists\\.txt:[0-9]+\\)[ \n]+is[ \n]+installed[ \n]+with[ \n]+include[ \n]+dirs[ \n]+in[ \n]+the[ \n]+source[ \n]+or[ \n]+build[ \n]+tree:[ \n]+[^\n]*legacy_bad/include\\."
    "legacy_not_installed|okl[ \n]+\\(legacy[ \n]+legacy_ok,[ \n]+[^)]*\\)[ \n]+isn't[ \n]+installed,[ \n]+but[ \n]+installed[ \n]+targets[ \n]+need[ \n]+it:[ \n]+px_add_legacy\\(legacy_ok[ \n]+INSTALL\\)"
    "legacy_unknown|px_add_legacy\\(legacy_ok\\):[ \n]+unknown[ \n]+arguments[ \n]+'INSTAL'"
    "cxx_modules_header_only|cxx_modules/header:[ \n]+C\\+\\+20[ \n]+module[ \n]+units[ \n]+\\(hm\\.cppm\\)[ \n]+are[ \n]+compiled:[ \n]+a[ \n]+STATIC[ \n]+or[ \n]+SHARED[ \n]+lib"
    "cxx_modules_standard|cxx_modules/lib:[ \n]+C\\+\\+20[ \n]+module[ \n]+units[ \n]+\\(ml\\.cppm\\)[ \n]+need[ \n]+C\\+\\+20[ \n]+or[ \n]+later,[ \n]+the[ \n]+project[ \n]+is[ \n]+on[ \n]+17"
    "cxx_modules_tests_stray|C\\+\\+20[ \n]+module[ \n]+units[ \n]+go[ \n]+in[ \n]+[^\n]*tests_stray/common/[ \n]+\\(a[ \n]+lib[ \n]+each[ \n]+test[ \n]+links\\),[ \n]+got[ \n]+[^\n]*stray\\.cppm"
    "legacy_nested|px_add_legacy\\(legacy_child\\)[ \n]+\\([^)]*dup_nested/CMakeLists\\.txt:[0-9]+\\):[ \n]+child[ \n]+is[ \n]+nested[ \n]+in[ \n]+api_misuse")
  string(REPLACE "|" ";" case_regex "${case_regex}")
  list(GET case_regex 0 case)
  list(GET case_regex 1 regex)
  add_test(NAME api_misuse_${case}
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B api_misuse_${case} -G Ninja
      -D CASE=${case} -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
  set_tests_properties(api_misuse_${case} PROPERTIES PASS_REGULAR_EXPRESSION "${regex}")
endforeach()

# LTO OFF targets linking LTO objects, warned in Release only (Debug has no
# LTO): both named with their calls.
set(lto_mixed_regex "LTO:[ \n]+lto_off[ \n]+\\([^)]*lto_off/CMakeLists\\.txt:1\\)[ \n]+links[ \n]+api_misuse::lto_static[ \n]+/[ \n]+itest[ \n]+\\([^)]*itest/CMakeLists\\.txt:1\\)[ \n]+links[ \n]+api_misuse::ishared\\.")
foreach(type Release Debug)
  add_test(NAME api_misuse_lto_mixed_${type}
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B api_misuse_lto_mixed_${type} -G Ninja
      -D CASE=lto_mixed -D CMAKE_BUILD_TYPE=${type} -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
endforeach()
set_tests_properties(api_misuse_lto_mixed_Release PROPERTIES PASS_REGULAR_EXPRESSION "${lto_mixed_regex}")
set_tests_properties(api_misuse_lto_mixed_Debug PROPERTIES FAIL_REGULAR_EXPRESSION "LTO OFF targets")

# The same with a multi-config generator: the step's path is still plain, so
# configure catches it too.
add_test(NAME api_misuse_generated_unwritten_multi_config
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B api_misuse_generated_unwritten_multi_config
    -G "Ninja Multi-Config" -D CASE=generated_unwritten -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(api_misuse_generated_unwritten_multi_config PROPERTIES
  PASS_REGULAR_EXPRESSION "nothing[ \n]+writes[ \n]+[^\n]*blit\\.spv")

# px_add_legacy, in the legacy_migration copy's .build/test: projects/old/,
# plain CMake (writes into its sources: WRITES_SOURCES), builds with px's
# toolchain but none of its warnings (its unused parameter and C cast pass
# PX_WARNINGS_AS_ERRORS) or visibility (oldshared has no export macros), its
# fmt::fmt through px's wrapper; px's app and test link its libs by alias. The
# log names its targets, warns WRITES_SOURCES, counts it (`Legacy ->`) and
# finds fmt in its oldshared and px's pxshared. Installed (INSTALL), it is in
# the package a plain project uses (legacy_consume).
set(legacy "${CMAKE_CURRENT_BINARY_DIR}/legacy_migration")
set(legacy_bin "${legacy}/.build/test")
add_fixture(legacy_migration SOURCE "${legacy}" BIN "${legacy_bin}" AFTER prepared
  ARGS "-DCMAKE_INSTALL_PREFIX=${legacy}/.install/test")
set_tests_properties(legacy_migration_configure PROPERTIES PASS_REGULAR_EXPRESSION
  "px_add_legacy\\(old WRITES_SOURCES\\): its configure may write.*Legacy old -> oldcore, oldshared, oldtool \\(plain CMake: no px warnings, checks, hardening or layout, INSTALL, WRITES_SOURCES\\).*myproj::oldshared -> [^\n]*oldshared[^\n]* \\(legacy\\)\n.*copied into several shared libs[^\n]*: fmt::fmt \\(in myproj::oldshared, myproj::pxshared\\).*Legacy -> 1 dir, 3 targets outside px \\(px migrate-check"
  FAIL_REGULAR_EXPRESSION "CMake Error|Visibility ->")
add_test(NAME legacy_migration_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${legacy_bin}")
add_test(NAME legacy_migration_run
  COMMAND ${CMAKE_COMMAND} -D "EXE_FILE=${legacy_bin}/exe/app" -P "${CMAKE_CURRENT_SOURCE_DIR}/run_exe.cmake")
add_test(NAME legacy_migration_install COMMAND ${CMAKE_COMMAND} --install "${legacy_bin}")
set_tests_properties(legacy_migration_test PROPERTIES FIXTURES_REQUIRED legacy_migration
  PASS_REGULAR_EXPRESSION "100% tests passed")
set_tests_properties(legacy_migration_run PROPERTIES FIXTURES_REQUIRED legacy_migration)
set_tests_properties(legacy_migration_install PROPERTIES FIXTURES_REQUIRED legacy_migration
  FIXTURES_SETUP legacy_migration_installed)
set(legacy_consumer_bin "${CMAKE_CURRENT_BINARY_DIR}/legacy_consume")
add_test(NAME legacy_consume_configure COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/legacy_consumer"
  -B "${legacy_consumer_bin}" -G Ninja -D CMAKE_BUILD_TYPE=Debug "-DCMAKE_PREFIX_PATH=${legacy}/.install/test")
add_test(NAME legacy_consume_build COMMAND ${CMAKE_COMMAND} --build "${legacy_consumer_bin}")
add_test(NAME legacy_consume_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${legacy_consumer_bin}")
set_tests_properties(legacy_consume_configure PROPERTIES FIXTURES_REQUIRED legacy_migration_installed
  FIXTURES_SETUP legacy_consume_configured)
set_tests_properties(legacy_consume_build PROPERTIES FIXTURES_REQUIRED legacy_consume_configured
  FIXTURES_SETUP legacy_consume_built)
set_tests_properties(legacy_consume_test PROPERTIES FIXTURES_REQUIRED legacy_consume_built
  PASS_REGULAR_EXPRESSION "100% tests passed")
if(WIN32)
  file(TO_NATIVE_PATH "${legacy}/.install/test/bin" legacy_dlls)
  set_tests_properties(legacy_consume_test PROPERTIES ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:${legacy_dlls}")
endif()

# C++20 modules, in the cxx_modules copy's .build/test, where CMake scans with
# this compiler (Clang 16+ with clang-scan-deps, GCC 14+, MSVC; Ninja 1.11+;
# else the refusal, api_misuse_cxx_modules_unsupported): SHARED mathm (an
# interface unit re-exporting a partition, an implementation unit), STATIC
# shapes whose module imports mathm's, plain (no modules: not scanned), app
# (a module unit of its own), test_shapes importing tests/common/'s module.
# Installed (CMake 3.29+; 3.28 can't export modules: install stops), a plain
# project imports them (cxx_modules_consume).
set(cxx_modules OFF)
if(DEFINED CMAKE_CXX_SCANDEP_SOURCE AND NOT (CMAKE_CXX_COMPILER_ID MATCHES "Clang" AND NOT CMAKE_CXX_COMPILER_CLANG_SCAN_DEPS))
  find_program(ninja_exe ninja NO_CACHE)
  if(ninja_exe)
    execute_process(COMMAND "${ninja_exe}" --version OUTPUT_VARIABLE ninja_version OUTPUT_STRIP_TRAILING_WHITESPACE)
    if(ninja_version VERSION_GREATER_EQUAL 1.11)
      set(cxx_modules ON)
    endif()
  endif()
endif()
if(NOT cxx_modules)
  message(STATUS "No C++20 module scanning with ${CMAKE_CXX_COMPILER_ID} ${CMAKE_CXX_COMPILER_VERSION}: cxx_modules_* skipped, api_misuse_cxx_modules_unsupported instead")
  add_test(NAME api_misuse_cxx_modules_unsupported
    COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B api_misuse_cxx_modules_unsupported -G Ninja
      -D CASE=cxx_modules_unsupported -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
  set_tests_properties(api_misuse_cxx_modules_unsupported PROPERTIES PASS_REGULAR_EXPRESSION
    "cxx_modules/lib:[ \n]+C\\+\\+20[ \n]+module[ \n]+units[ \n]+\\(ml\\.cppm\\),[ \n]+but[ \n]+")
else()
  set(cxx "${CMAKE_CURRENT_BINARY_DIR}/cxx_modules")
  set(cxx_bin "${cxx}/.build/test")
  add_fixture(cxx_modules SOURCE "${cxx}" BIN "${cxx_bin}" AFTER prepared
    ARGS "-DCMAKE_INSTALL_PREFIX=${cxx}/.install/test")
  set_tests_properties(cxx_modules_configure PROPERTIES PASS_REGULAR_EXPRESSION
    "C\\+\\+20 modules -> myproj::mathm, myproj::shapes, app, myproj_tests_common, test_shapes \\(scanned"
    FAIL_REGULAR_EXPRESSION "CMake Error")
  add_test(NAME cxx_modules_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${cxx_bin}")
  add_test(NAME cxx_modules_run
    COMMAND ${CMAKE_COMMAND} -D "EXE_FILE=${cxx_bin}/exe/app" -P "${CMAKE_CURRENT_SOURCE_DIR}/run_exe.cmake")
  # shapes imports mathm, of its DEPS: px can't tell whether it is used.
  # Said once: a run of the suite before this one had it said.
  set(cxx_stamp "${cxx_bin}/projects/shapes/px_verify/myproj_shapes.stamp")
  add_test(NAME cxx_modules_verify_headers_unsaid COMMAND ${CMAKE_COMMAND} -E rm -f "${cxx_stamp}" "${cxx_stamp}.maybe")
  set_tests_properties(cxx_modules_verify_headers_unsaid PROPERTIES FIXTURES_REQUIRED cxx_modules FIXTURES_SETUP cxx_modules_unsaid)
  add_test(NAME cxx_modules_verify_headers COMMAND ${CMAKE_COMMAND} --build "${cxx_bin}" --target verify_headers)
  set_tests_properties(cxx_modules_verify_headers PROPERTIES FIXTURES_REQUIRED "cxx_modules;cxx_modules_unsaid" PASS_REGULAR_EXPRESSION
    "px: maybe: shapes: none of its headers seems to include [a-z_]+::mathm, which is in DEPS, but shapes[.]cppm imports modules"
    FAIL_REGULAR_EXPRESSION "error:;error C;FAILED:")
  add_test(NAME cxx_modules_install COMMAND ${CMAKE_COMMAND} --install "${cxx_bin}")
  set_tests_properties(cxx_modules_test PROPERTIES FIXTURES_REQUIRED cxx_modules
    PASS_REGULAR_EXPRESSION "100% tests passed")
  set_tests_properties(cxx_modules_run PROPERTIES FIXTURES_REQUIRED cxx_modules)
  if(CMAKE_VERSION VERSION_LESS 3.29)
    set_tests_properties(cxx_modules_install PROPERTIES FIXTURES_REQUIRED cxx_modules PASS_REGULAR_EXPRESSION
      "myproj::mathm,[ \n]+myproj::shapes[ \n]+export[ \n]+C\\+\\+20[ \n]+modules,[ \n]+and[ \n]+installing[ \n]+them[ \n]+needs[ \n]+CMake[ \n]+3\\.29\\+")
  else()
    set_tests_properties(cxx_modules_install PROPERTIES FIXTURES_REQUIRED cxx_modules
      FIXTURES_SETUP cxx_modules_installed)
    set(cxx_consumer_bin "${CMAKE_CURRENT_BINARY_DIR}/cxx_modules_consume")
    add_test(NAME cxx_modules_consume_configure COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/cxx_modules_consumer"
      -B "${cxx_consumer_bin}" -G Ninja -D CMAKE_BUILD_TYPE=Debug "-DCMAKE_PREFIX_PATH=${cxx}/.install/test")
    add_test(NAME cxx_modules_consume_build COMMAND ${CMAKE_COMMAND} --build "${cxx_consumer_bin}")
    add_test(NAME cxx_modules_consume_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${cxx_consumer_bin}")
    set_tests_properties(cxx_modules_consume_configure PROPERTIES FIXTURES_REQUIRED cxx_modules_installed
      FIXTURES_SETUP cxx_modules_consume_configured)
    set_tests_properties(cxx_modules_consume_build PROPERTIES FIXTURES_REQUIRED cxx_modules_consume_configured
      FIXTURES_SETUP cxx_modules_consume_built)
    set_tests_properties(cxx_modules_consume_test PROPERTIES FIXTURES_REQUIRED cxx_modules_consume_built
      PASS_REGULAR_EXPRESSION "100% tests passed")
    if(WIN32)
      file(TO_NATIVE_PATH "${cxx}/.install/test/bin" cxx_dlls)
      set_tests_properties(cxx_modules_consume_test PROPERTIES ENVIRONMENT_MODIFICATION "PATH=path_list_prepend:${cxx_dlls}")
    endif()
  endif()
endif()

# px in the copy: a preset build, then px list and px migrate-check (against
# itself: no differences) name the legacy targets in conversion order (oldtool,
# which nothing links, first; oldcore, which oldshared links, last). After the
# driver's build: both write the root compile_commands.json.
if(uv_exe)
  add_test(NAME px_cli_legacy_build COMMAND ${px_cli} build)
  add_test(NAME px_cli_legacy_list COMMAND ${px_cli} list)
  add_test(NAME px_cli_legacy_migrate_check COMMAND ${px_cli} migrate-check compile_commands.json)
  set_tests_properties(px_cli_legacy_build PROPERTIES WORKING_DIRECTORY "${legacy}"
    FIXTURES_REQUIRED "px_cli;legacy_migration" FIXTURES_SETUP px_cli_legacy_built
    ENVIRONMENT_MODIFICATION "${px_cli_env}" FAIL_REGULAR_EXPRESSION "CMake Error")
  set_tests_properties(px_cli_legacy_list PROPERTIES WORKING_DIRECTORY "${legacy}"
    FIXTURES_REQUIRED px_cli_legacy_built ENVIRONMENT_MODIFICATION "${px_cli_env}"
    PASS_REGULAR_EXPRESSION "Executables[^\n]*\n +app\n.*Legacy, plain CMake \\(px_add_legacy\\): convert in this order:\n +1\\. oldtool \\(exe, old\\)\n +2\\. oldshared \\(shared, old\\)\n +3\\. oldcore \\(static, old\\)\n")
  set_tests_properties(px_cli_legacy_migrate_check PROPERTIES WORKING_DIRECTORY "${legacy}"
    FIXTURES_REQUIRED px_cli_legacy_built ENVIRONMENT_MODIFICATION "${px_cli_env}"
    PASS_REGULAR_EXPRESSION "sources in both builds\nLegacy, plain CMake \\(px_add_legacy\\), 3 targets not px yet[^\n]*\n  1\\. oldtool \\(exe, old\\)\n  2\\. oldshared")
endif()

# Lib headers, in the header_visibility copy's .build/test: a target finds
# only those of the libs it links (_unlinked fails on the include), and a
# deleted header's stub is removed (_stale_gone), an EXCLUDEd one never made
# (_excluded). A SHARED lib calling a symbol another doesn't export fails its
# own link (_hidden_symbol), not the first program loading it.
set(visibility "${CMAKE_CURRENT_BINARY_DIR}/header_visibility")
set(visibility_bin "${visibility}/.build/test")
add_fixture(header_visibility SOURCE "${visibility}" BIN "${visibility_bin}" AFTER prepared)
# The configure log names each lib's file, as built (noheaders: PREFIX "").
# LEGACY_INCLUDES' warning in full on a fresh configure, stackless (raised
# at the end of configure), then one line (_stale_reconfigure).
set_tests_properties(header_visibility_configure PROPERTIES
  PASS_REGULAR_EXPRESSION "myproj::noheaders -> myproj_noheaders\\."
  FAIL_REGULAR_EXPRESSION "CMake Error|LEGACY_INCLUDES on a \\(in full|CMake Warning[^\n]*\n[^\n]*LEGACY_INCLUDES")
add_test(NAME header_visibility_unlinked COMMAND ${CMAKE_COMMAND} --build "${visibility_bin}" --target unlinked)
add_test(NAME header_visibility_stale COMMAND ${CMAKE_COMMAND} -E rm "${visibility}/projects/a/old.hpp")
add_test(NAME header_visibility_stale_reconfigure COMMAND ${CMAKE_COMMAND} "${visibility_bin}")
add_test(NAME header_visibility_stale_gone
  COMMAND ${CMAKE_COMMAND} -E cat "${visibility_bin}/projects/a/px_include/myproj/a/old.hpp")
set_tests_properties(header_visibility_unlinked PROPERTIES
  FIXTURES_REQUIRED header_visibility PASS_REGULAR_EXPRESSION "myproj/a/a\\.hpp")
set_tests_properties(header_visibility_stale PROPERTIES
  FIXTURES_REQUIRED header_visibility FIXTURES_SETUP header_visibility_deleted
  DEPENDS header_visibility_unlinked)
set_tests_properties(header_visibility_stale_reconfigure PROPERTIES
  FIXTURES_REQUIRED header_visibility_deleted FIXTURES_SETUP header_visibility_reconfigured
  PASS_REGULAR_EXPRESSION "px warning: LEGACY_INCLUDES on a \\(in full after --fresh\\)\n")
set_tests_properties(header_visibility_stale_gone PROPERTIES
  FIXTURES_REQUIRED header_visibility_reconfigured WILL_FAIL TRUE)
add_test(NAME header_visibility_excluded
  COMMAND ${CMAKE_COMMAND} -E cat "${visibility_bin}/projects/a/px_include/myproj/a/other_os/broken.hpp")
add_test(NAME header_visibility_hidden_symbol COMMAND ${CMAKE_COMMAND} --build "${visibility_bin}" --target myproj_hidden_user)
set_tests_properties(header_visibility_excluded PROPERTIES FIXTURES_REQUIRED header_visibility WILL_FAIL TRUE)
set_tests_properties(header_visibility_hidden_symbol PROPERTIES FIXTURES_REQUIRED header_visibility
  PASS_REGULAR_EXPRESSION "undefined reference|[Uu]ndefined symbol|unresolved external")

# An app (px_setup_export(NO_PACKAGE)) using a prebuilt library
# (px_import_prebuilt; from fixtures/prebuilt_sdk, installed first), and an
# OPTIONAL missing one: install rules but no find_package package, and the exe
# runs, from the build and from the install tree (its prebuilt DLL copied, then
# installed; its own SHARED lib installed, without headers). Its GUI exe (a
# bundle on macOS) runs from the path px run reads, and installs.
set(sdk_bin "${CMAKE_CURRENT_BINARY_DIR}/prebuilt_sdk")
add_fixture(prebuilt_sdk SOURCE "${fixtures}/prebuilt_sdk" BIN "${sdk_bin}")
add_test(NAME prebuilt_sdk_install COMMAND ${CMAKE_COMMAND} --install "${sdk_bin}" --prefix "${sdk_bin}/install")
set_tests_properties(prebuilt_sdk_install PROPERTIES FIXTURES_REQUIRED prebuilt_sdk FIXTURES_SETUP prebuilt_sdk_installed)
set(app "${CMAKE_CURRENT_BINARY_DIR}/app_prebuilt")
add_fixture(app_prebuilt SOURCE "${app}" BIN "${app}/.build/test" AFTER "prepared;prebuilt_sdk_installed"
  ARGS -D "PX_TEST_SDK_DIR=${sdk_bin}/install")
set_tests_properties(app_prebuilt_configure PROPERTIES
  PASS_REGULAR_EXPRESSION "only NO_INSTALL targets link them: INSTALL keeps one\\) -> myproj_helper.*NO_PACKAGE: linked into what uses them\\) -> myproj_consts.*NO_PACKAGE: no package for find_package"
  FAIL_REGULAR_EXPRESSION "CMake Error")
add_test(NAME app_prebuilt_run COMMAND "${app}/.build/test/bin/app${CMAKE_EXECUTABLE_SUFFIX}")
add_test(NAME app_prebuilt_gui_run
  COMMAND ${CMAKE_COMMAND} -D "EXE_FILE=${app}/.build/test/exe/gui" -P "${CMAKE_CURRENT_SOURCE_DIR}/run_exe.cmake")
add_test(NAME app_prebuilt_install COMMAND ${CMAKE_COMMAND} --install "${app}/.build/test" --prefix "${app}/.install/test")
set_tests_properties(app_prebuilt_run app_prebuilt_gui_run app_prebuilt_install PROPERTIES FIXTURES_REQUIRED app_prebuilt)
set_tests_properties(app_prebuilt_install PROPERTIES FIXTURES_SETUP app_prebuilt_installed)
# Windows: the app's app.rc, globbed, gives the exe its version info.
if(WIN32)
  # Ninja + cl from a shell without VS's environment (configs/msvc_env.cmake).
  add_test(NAME msvc_env
    COMMAND ${CMAKE_COMMAND} -D "TEMPLATE=${repo}/template" -D "PX_DIR=${repo}/framework"
      -D "WORK=${CMAKE_CURRENT_BINARY_DIR}/msvc_env" -P "${CMAKE_CURRENT_SOURCE_DIR}/msvc_env.cmake")
  set_tests_properties(msvc_env PROPERTIES PASS_REGULAR_EXPRESSION "built and ran without VS's environment")
  add_test(NAME app_prebuilt_rc COMMAND powershell -NoProfile -Command
    "(Get-Item '${app}/.build/test/bin/app.exe').VersionInfo.FileDescription")
  set_tests_properties(app_prebuilt_rc PROPERTIES FIXTURES_REQUIRED app_prebuilt PASS_REGULAR_EXPRESSION "px fixture app")
endif()
# Its NO_INSTALL exe: built, but not in the install tree, which has the app.
add_test(NAME app_prebuilt_no_install_built COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.build/test/bin/tool${CMAKE_EXECUTABLE_SUFFIX}")
add_test(NAME app_prebuilt_installed_app COMMAND "${app}/.install/test/bin/app${CMAKE_EXECUTABLE_SUFFIX}")
add_test(NAME app_prebuilt_no_install COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.install/test/bin/tool${CMAKE_EXECUTABLE_SUFFIX}")
set_tests_properties(app_prebuilt_no_install_built PROPERTIES FIXTURES_REQUIRED app_prebuilt)
set_tests_properties(app_prebuilt_installed_app app_prebuilt_no_install PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
set_tests_properties(app_prebuilt_no_install PROPERTIES WILL_FAIL TRUE)
# NO_PACKAGE: neither headers nor a package config installed.
add_test(NAME app_prebuilt_no_headers COMMAND ${CMAKE_COMMAND} -D "DIR=${app}/.install/test" -D NAME=engine.hpp
  -P "${CMAKE_CURRENT_SOURCE_DIR}/absent.cmake")
add_test(NAME app_prebuilt_no_package COMMAND ${CMAKE_COMMAND} -D "DIR=${app}/.install/test" -D NAME=myprojConfig.cmake
  -P "${CMAKE_CURRENT_SOURCE_DIR}/absent.cmake")
set_tests_properties(app_prebuilt_no_headers app_prebuilt_no_package PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
# px_runtime_files: copied next to the exes, installed with them.
add_test(NAME app_prebuilt_runtime_file COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.build/test/bin/plugin.txt")
add_test(NAME app_prebuilt_runtime_file_installed COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.install/test/bin/plugin.txt")
set_tests_properties(app_prebuilt_runtime_file PROPERTIES FIXTURES_REQUIRED app_prebuilt)
set_tests_properties(app_prebuilt_runtime_file_installed PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
# One in a dir with a target: built with it, as GENERATED ones.
add_test(NAME app_prebuilt_runtime_file_with_target
  COMMAND ${CMAKE_COMMAND} -D "BIN=${app}/.build/test" -D "FILE=${app}/.build/test/bin/app.cfg"
    -D TARGET=app -P "${CMAKE_CURRENT_SOURCE_DIR}/built_with_target.cmake")
set_tests_properties(app_prebuilt_runtime_file_with_target PROPERTIES FIXTURES_REQUIRED app_prebuilt
  RESOURCE_LOCK app_prebuilt_greeting)
add_test(NAME app_prebuilt_runtime_dir COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.build/test/bin/samples/scene/sample.txt")
add_test(NAME app_prebuilt_runtime_dir_installed
  COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.install/test/bin/samples/scene/sample.txt")
set_tests_properties(app_prebuilt_runtime_dir PROPERTIES FIXTURES_REQUIRED app_prebuilt)
set_tests_properties(app_prebuilt_runtime_dir_installed PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
# DESTINATION: under bin/extra/data/ in both trees.
foreach(tree build install)
  add_test(NAME app_prebuilt_runtime_destination_${tree} COMMAND ${CMAKE_COMMAND} -E md5sum
    "${app}/.${tree}/test/bin/extra/data/plugin.txt" "${app}/.${tree}/test/bin/extra/data/samples/scene/sample.txt")
endforeach()
set_tests_properties(app_prebuilt_runtime_destination_build PROPERTIES FIXTURES_REQUIRED app_prebuilt)
set_tests_properties(app_prebuilt_runtime_destination_install PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
# A MODULE: loaded from its subdir of bin/ in both trees (its RPATH reaching
# lib/ when installed), and not in the export (no package, above).
add_test(NAME app_prebuilt_module COMMAND "${app}/.build/test/bin/app${CMAKE_EXECUTABLE_SUFFIX}" "${app}/.build/test/bin/plugins")
add_test(NAME app_prebuilt_module_installed
  COMMAND "${app}/.install/test/bin/app${CMAKE_EXECUTABLE_SUFFIX}" "${app}/.install/test/bin/plugins")
set_tests_properties(app_prebuilt_module PROPERTIES FIXTURES_REQUIRED app_prebuilt)
set_tests_properties(app_prebuilt_module_installed PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
# px_runtime_files(GENERATED): a file a build step writes, built with its
# dir's target (app), next to the exes, and installed.
add_test(NAME app_prebuilt_runtime_generated_with_target
  COMMAND ${CMAKE_COMMAND} -D "BIN=${app}/.build/test" -D "FILE=${app}/.build/test/bin/generated/greeting.txt"
    -D TARGET=app -P "${CMAKE_CURRENT_SOURCE_DIR}/built_with_target.cmake")
add_test(NAME app_prebuilt_runtime_path COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.build/test/bin/generated/greeting.txt")
add_test(NAME app_prebuilt_runtime_path_installed
  COMMAND ${CMAKE_COMMAND} -E md5sum "${app}/.install/test/bin/generated/greeting.txt")
set_tests_properties(app_prebuilt_runtime_generated_with_target app_prebuilt_runtime_path PROPERTIES FIXTURES_REQUIRED app_prebuilt)
# Not while it rebuilds the file: the install and the checks read it.
set_tests_properties(app_prebuilt_runtime_generated_with_target PROPERTIES RESOURCE_LOCK app_prebuilt_greeting)
set_tests_properties(app_prebuilt_runtime_path app_prebuilt_install PROPERTIES RESOURCE_LOCK app_prebuilt_greeting)
set_tests_properties(app_prebuilt_runtime_path_installed PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
# Multi-config (Ninja Multi-Config): exes in bin/<config>/, and the runtime
# files, the generated one and the module's subdir with them; installed alike.
set(app_multi "${app}/.build/multi_config")
add_fixture(app_prebuilt_multi_config SOURCE "${app}" BIN "${app_multi}" AFTER "prepared;prebuilt_sdk_installed"
  ARGS -G "Ninja Multi-Config" "-DCMAKE_CONFIGURATION_TYPES=Debug$<SEMICOLON>Release"
    -D CMAKE_CROSS_CONFIGS=all -D CMAKE_DEFAULT_CONFIGS=all -D "PX_TEST_SDK_DIR=${sdk_bin}/install")
add_test(NAME app_prebuilt_multi_config_install
  COMMAND ${CMAKE_COMMAND} --install "${app_multi}" --config Debug --prefix "${app}/.install/multi_config")
add_test(NAME app_prebuilt_multi_config_files COMMAND ${CMAKE_COMMAND} -E md5sum
  "${app_multi}/bin/Debug/plugin.txt" "${app_multi}/bin/Debug/samples/scene/sample.txt"
  "${app_multi}/bin/Debug/generated/greeting.txt" "${app_multi}/bin/Release/generated/greeting.txt")
add_test(NAME app_prebuilt_multi_config_module
  COMMAND "${app_multi}/bin/Debug/app${CMAKE_EXECUTABLE_SUFFIX}" "${app_multi}/bin/Debug/plugins")
add_test(NAME app_prebuilt_multi_config_installed COMMAND ${CMAKE_COMMAND} -E md5sum
  "${app}/.install/multi_config/bin/generated/greeting.txt" "${app}/.install/multi_config/bin/plugin.txt")
add_test(NAME app_prebuilt_multi_config_module_installed
  COMMAND "${app}/.install/multi_config/bin/app${CMAKE_EXECUTABLE_SUFFIX}" "${app}/.install/multi_config/bin/plugins")
set_tests_properties(app_prebuilt_multi_config_install app_prebuilt_multi_config_files app_prebuilt_multi_config_module
  PROPERTIES FIXTURES_REQUIRED app_prebuilt_multi_config)
set_tests_properties(app_prebuilt_multi_config_install PROPERTIES FIXTURES_SETUP app_prebuilt_multi_config_installed)
set_tests_properties(app_prebuilt_multi_config_installed app_prebuilt_multi_config_module_installed
  PROPERTIES FIXTURES_REQUIRED app_prebuilt_multi_config_installed)
# macOS: also in the GUI exe's bundle, Contents/PlugIns/<its bin/ subdir>.
if(APPLE)
  add_test(NAME app_prebuilt_module_bundle
    COMMAND "${app}/.build/test/bin/app" "${app}/.build/test/bin/gui.app/Contents/PlugIns/plugins")
  add_test(NAME app_prebuilt_module_bundle_installed
    COMMAND "${app}/.install/test/bin/app" "${app}/.install/test/bin/gui.app/Contents/PlugIns/plugins")
  set_tests_properties(app_prebuilt_module_bundle PROPERTIES FIXTURES_REQUIRED app_prebuilt)
  set_tests_properties(app_prebuilt_module_bundle_installed PROPERTIES FIXTURES_REQUIRED app_prebuilt_installed)
endif()

# PX_WARNINGS: a level px knows, shown in the configure log.
add_test(NAME warnings_baseline
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B warnings_baseline -G Ninja
    -D PX_WARNINGS=baseline -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
add_test(NAME warnings_unknown_refused
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B warnings_unknown -G Ninja
    -D PX_WARNINGS=loud -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(warnings_baseline PROPERTIES
  PASS_REGULAR_EXPRESSION "Warnings +-> baseline" FAIL_REGULAR_EXPRESSION "CMake Error")
set_tests_properties(warnings_unknown_refused PROPERTIES PASS_REGULAR_EXPRESSION "PX_WARNINGS: strict or baseline")
# A project's plain set(PX_WARNINGS baseline) is its default: the first
# configure takes it, and a later -D (px build --warnings strict) wins.
add_test(NAME warnings_project_default
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B warnings_project_default -G Ninja
    -D PROJECT_WARNINGS=baseline -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
add_test(NAME warnings_project_default_overridden
  COMMAND ${CMAKE_COMMAND} -S "${fixtures}/api_misuse" -B warnings_project_default -D PX_WARNINGS=strict)
set_tests_properties(warnings_project_default PROPERTIES FIXTURES_SETUP warnings_project_default
  PASS_REGULAR_EXPRESSION "Warnings +-> baseline" FAIL_REGULAR_EXPRESSION "CMake Error")
set_tests_properties(warnings_project_default_overridden PROPERTIES FIXTURES_REQUIRED warnings_project_default
  PASS_REGULAR_EXPRESSION "Warnings +-> strict" FAIL_REGULAR_EXPRESSION "CMake Error|after[ \n]+px_post_project")
# A changed project default reaches a build dir still holding the old one;
# one set by -D stays: one warning lists both, naming the px versions when
# px changed (the cache's __px_configured_version).
add_test(NAME options_default_followed_seed
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B options_default_followed -G Ninja
    -D PROJECT_WARNINGS=baseline -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
add_test(NAME options_default_followed
  COMMAND ${CMAKE_COMMAND} -S "${fixtures}/api_misuse" -B options_default_followed -U PROJECT_WARNINGS
    -D __px_configured_version:INTERNAL=0.9.0)
set_tests_properties(options_default_followed_seed PROPERTIES FIXTURES_SETUP options_default_followed
  PASS_REGULAR_EXPRESSION "Warnings +-> baseline" FAIL_REGULAR_EXPRESSION "CMake Error")
set_tests_properties(options_default_followed PROPERTIES FIXTURES_REQUIRED options_default_followed
  PASS_REGULAR_EXPRESSION "px[ \n]+0\\.9\\.0[ \n]+->[ \n]+[0-9.]+,[ \n]+option[ \n]+defaults[ \n]+changed.*\n +PX_WARNINGS -> 'strict' \\(its default changed from 'baseline': followed\\).*Warnings +-> strict"
  FAIL_REGULAR_EXPRESSION "CMake Error")
add_test(NAME options_default_kept_seed
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B options_default_kept -G Ninja
    -D PROJECT_DEPS_BUILD_TYPE=Debug -D PX_DEPS_BUILD_TYPE=MinSizeRel -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
add_test(NAME options_default_kept
  COMMAND ${CMAKE_COMMAND} -S "${fixtures}/api_misuse" -B options_default_kept -D PROJECT_DEPS_BUILD_TYPE=RelWithDebInfo)
set_tests_properties(options_default_kept_seed PROPERTIES FIXTURES_SETUP options_default_kept
  FAIL_REGULAR_EXPRESSION "CMake Error|defaults changed")
set_tests_properties(options_default_kept PROPERTIES FIXTURES_REQUIRED options_default_kept
  PASS_REGULAR_EXPRESSION "Option[ \n]+defaults[ \n]+changed[ \n]+for[ \n]+this[ \n]+build[ \n]+dir[ \n]+\\(px's.*\n +PX_DEPS_BUILD_TYPE -> 'MinSizeRel' \\(yours, kept: its default is now 'RelWithDebInfo'"
  FAIL_REGULAR_EXPRESSION "CMake Error")
# No build type given: RelWithDebInfo (profile's), logged. MSVC: CMake's
# own Debug (its platform files set one), kept.
set(expected "RelWithDebInfo: none given, profile's")
if(MSVC)
  set(expected "Debug")
endif()
add_test(NAME build_type_default
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B build_type_default -G Ninja
    -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(build_type_default PROPERTIES
  PASS_REGULAR_EXPRESSION "Preset  -> none \\(${expected}\\)"
  FAIL_REGULAR_EXPRESSION "CMake Error")
# One set after px_post_project() is warned.
add_test(NAME warnings_set_late_warned
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/api_misuse" -B warnings_set_late -G Ninja
    -D LATE_WARNINGS=baseline -D "PX_DEPS_DIR=${deps_dir}" -D PX_DEPS_LOCK=)
set_tests_properties(warnings_set_late_warned PROPERTIES
  PASS_REGULAR_EXPRESSION "sets[ \n]+PX_WARNINGS[ \n]+after[ \n]+px_post_project" FAIL_REGULAR_EXPRESSION "CMake Error")

# px_pre_project() must refuse a project without PX_VERSION, or written for
# a newer px.
add_test(NAME px_version_undeclared_refused
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_declared" -B px_version_undeclared)
add_test(NAME px_version_declared_newer_refused
  COMMAND ${CMAKE_COMMAND} --fresh -S "${fixtures}/px_version_declared" -B px_version_declared_newer
    "-D DECLARED=PX_VERSION;99.0")
set_tests_properties(px_version_undeclared_refused PROPERTIES PASS_REGULAR_EXPRESSION "got ''")
set_tests_properties(px_version_declared_newer_refused PROPERTIES PASS_REGULAR_EXPRESSION "written for a newer px")

# Not on Windows: TSan, MSan, the lock repo; the template project (cpr needs
# a system curl) and new_project (sh).
if(NOT WIN32)
  # libs_with_deps nested in another px project (shared deps, prefixed exe),
  # with TSan, in the nested_px_tsan_lock copy's .build/tsan:
  # - its cmake/deps.lock (prepare.cmake) pins a dep to its commit, not to the
  #   one its tag names now (_build static_asserts it), and the configure
  #   keeps it (_kept);
  # - TSan reports test_race (_test);
  # - its root compile_commands.json has the nested project's sources, none
  #   of the deps' (_compile_commands).
  add_fixture(nested_px_tsan_lock SOURCE "${nested}" BIN "${nested}/.build/tsan" AFTER prepared
    ARGS -D PX_ENABLE_TSAN=ON -D "PX_DEPS_LOCK=${nested}/cmake/deps.lock" -D PX_USE_COMPILE_COMMANDS=ON)
  add_test(NAME nested_px_tsan_lock_compile_commands
    COMMAND ${CMAKE_COMMAND} -E cat "${nested}/.build/tsan/compile_commands.json")
  set_tests_properties(nested_px_tsan_lock_compile_commands PROPERTIES FIXTURES_REQUIRED nested_px_tsan_lock
    PASS_REGULAR_EXPRESSION "libs_with_deps/projects/" FAIL_REGULAR_EXPRESSION "\"file\": \"[^\"]*-src/")
  # Editing deps.lock or a PATCH file reconfigures (a pull brings the new deps).
  add_test(NAME nested_px_tsan_lock_reconfigures COMMAND ${CMAKE_COMMAND} -D "BUILD=${nested}/.build/tsan"
    -D "FILES=cmake/deps.lock;argparse.patch;utfcpp.cmake;utfcpp_cache.cmake" -P "${CMAKE_CURRENT_SOURCE_DIR}/configure_depends.cmake")
  set_tests_properties(nested_px_tsan_lock_reconfigures PROPERTIES FIXTURES_REQUIRED nested_px_tsan_lock)
  # Nested, libs_with_deps installs its runtime only: the SHARED lib, no
  # headers or package.
  add_test(NAME nested_px_tsan_lock_install
    COMMAND ${CMAKE_COMMAND} --install "${nested}/.build/tsan" --prefix "${nested}/.install/tsan")
  set_tests_properties(nested_px_tsan_lock_install PROPERTIES FIXTURES_REQUIRED nested_px_tsan_lock
    PASS_REGULAR_EXPRESSION "(Installing|Up-to-date): [^\n]*/lib/liblib_shl\\${CMAKE_SHARED_LIBRARY_SUFFIX}\n"
    FAIL_REGULAR_EXPRESSION "include/|cmake/lib/|Error")
  add_test(NAME nested_px_tsan_lock_kept COMMAND ${CMAKE_COMMAND} -D MODE=check -D "DIR=${nested}" -P "${CMAKE_CURRENT_SOURCE_DIR}/lock.cmake")
  add_test(NAME nested_px_tsan_lock_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${nested}/.build/tsan" --output-on-failure)
  set_tests_properties(nested_px_tsan_lock_kept nested_px_tsan_lock_test PROPERTIES FIXTURES_REQUIRED nested_px_tsan_lock)

  # A server that won't send a deps.lock commit by SHA (git protocol v0 here):
  # the dep comes through its tag's history (_v0: the locked commit is the
  # tag's parent); a locked commit that isn't in it stops configure
  # (_v0_stale). Configure only, each with deps dir of its own.
  set(v0_env "GIT_CONFIG_COUNT=1;GIT_CONFIG_KEY_0=protocol.version;GIT_CONFIG_VALUE_0=0")
  foreach(case v0 v0_stale)
    if(case STREQUAL "v0")
      set(commit v1~1)
    else()
      set(commit 0123456789abcdef0123456789abcdef01234567)
    endif()
    set(lock_file "${CMAKE_CURRENT_BINARY_DIR}/lock_${case}.lock")
    add_test(NAME lock_${case}_write COMMAND ${CMAKE_COMMAND} -D MODE=write -D "DIR=${nested}"
      -D "OUT=${lock_file}" -D COMMIT=${commit} -P "${CMAKE_CURRENT_SOURCE_DIR}/lock.cmake")
    set_tests_properties(lock_${case}_write PROPERTIES FIXTURES_REQUIRED prepared FIXTURES_SETUP lock_${case}_written)
    add_test(NAME lock_${case}_configure
      COMMAND ${CMAKE_COMMAND} --fresh -S "${nested}" -B "${nested}/.build/lock_${case}" ${common}
        -D "PX_DEPS_DIR=${nested}/.build/lock_${case}_deps" -D "PX_DEPS_LOCK=${lock_file}")
    set_tests_properties(lock_${case}_configure PROPERTIES FIXTURES_REQUIRED lock_${case}_written
      ENVIRONMENT "${v0_env}")
  endforeach()
  set_tests_properties(lock_v0_configure PROPERTIES FAIL_REGULAR_EXPRESSION "lock is stale")
  set_tests_properties(lock_v0_stale_configure PROPERTIES PASS_REGULAR_EXPRESSION "lock is stale")

  # MSan (Clang only: other compilers must refuse it) reports test_uninit.
  # TSan can't be combined with ASan.
  if(CMAKE_CXX_COMPILER_ID STREQUAL "Clang")
    add_fixture(libs_msan SOURCE "${libs}" BIN "${libs}/.build/msan" AFTER prepared ARGS -D PX_ENABLE_MSAN=ON)
    add_test(NAME libs_msan_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${libs}/.build/msan" --output-on-failure)
    set_tests_properties(libs_msan_test PROPERTIES FIXTURES_REQUIRED libs_msan)
  else()
    add_test(NAME msan_refused_without_clang
      COMMAND ${CMAKE_COMMAND} --fresh -S "${libs}" -B "${libs}/.build/msan_refused" ${common} -D PX_ENABLE_MSAN=ON)
    set_tests_properties(msan_refused_without_clang PROPERTIES FIXTURES_REQUIRED prepared
      PASS_REGULAR_EXPRESSION "MSan needs Clang")
  endif()
  add_test(NAME tsan_with_asan_refused
    COMMAND ${CMAKE_COMMAND} --fresh -S "${libs}" -B "${libs}/.build/tsan_asan_refused" ${common}
      -D PX_ENABLE_TSAN=ON -D PX_ENABLE_ASAN=ON)
  set_tests_properties(tsan_with_asan_refused PROPERTIES FIXTURES_REQUIRED prepared
    PASS_REGULAR_EXPRESSION "TSan can't be combined with ASan")

  # The template project copy, built with the template's presets:
  # <name>_{configure,build,test,format}. Deps go to the copy's own .deps: the
  # same dep patched differently in a shared deps dir would be re-fetched back
  # and forth.
  function(add_full_project name)
    set(dir "${CMAKE_CURRENT_BINARY_DIR}/${name}")
    set(steps configure build test)
    add_test(NAME ${name}_configure
      COMMAND ${CMAKE_COMMAND} --fresh --preset ${PX_TEST_PRESET} ${PX_TEST_CHECKS} -D "PX_DIR=${repo}/framework")
    # Each public header must also compile on its own.
    add_test(NAME ${name}_build
      COMMAND ${CMAKE_COMMAND} --build --preset ${PX_TEST_PRESET} --target all verify_headers)
    add_test(NAME ${name}_test COMMAND ${CMAKE_CTEST_COMMAND} --preset ${PX_TEST_PRESET} --output-on-failure)
    add_test(NAME ${name}_format COMMAND ${CMAKE_COMMAND} -D CHECK=ON -P "${repo}/framework/utils/format.cmake")
    list(TRANSFORM steps PREPEND ${name}_ OUTPUT_VARIABLE step_tests)
    set_tests_properties(${step_tests} ${name}_format PROPERTIES WORKING_DIRECTORY "${dir}")

    set(required prepared)
    foreach(step IN LISTS steps)
      set_tests_properties(${name}_${step} PROPERTIES
        FIXTURES_REQUIRED ${required} FIXTURES_SETUP ${name}_${step}_done)
      set(required ${name}_${step}_done)
    endforeach()
    set_tests_properties(${name}_format PROPERTIES FIXTURES_REQUIRED prepared)
  endfunction()

  add_full_project(template_example_project)

  # px_make_tests: tests/format_int.cpp is test_format_int, test_format_str.cpp
  # keeps its name; both link the common/ lib (run by _test above).
  add_test(NAME template_example_project_one_file_tests COMMAND ${CMAKE_CTEST_COMMAND} --preset ${PX_TEST_PRESET} -N)
  set_tests_properties(template_example_project_one_file_tests PROPERTIES
    WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/template_example_project"
    FIXTURES_REQUIRED template_example_project_build_done
    PASS_REGULAR_EXPRESSION "test_format_int\n[^\n]*test_format_str\n" FAIL_REGULAR_EXPRESSION "test_test_")

  # The root compile_commands.json: own sources only, none of a dep's (fmt).
  add_test(NAME template_example_project_compile_commands COMMAND ${CMAKE_COMMAND} -E cat compile_commands.json)
  set_tests_properties(template_example_project_compile_commands PROPERTIES
    WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/template_example_project"
    FIXTURES_REQUIRED template_example_project_build_done
    PASS_REGULAR_EXPRESSION "projects[/\\\\]" FAIL_REGULAR_EXPRESSION "\"file\": \"[^\"]*fmtlib_fmt-src")

  # With clang-tidy on (tidy=true), the template's .clang-tidy must report
  # the tidy_finding exe: an error when strict, else a warning.
  if(PX_TEST_CHECKS MATCHES "PX_USE_CLANG_TIDY=([^;]*)" AND CMAKE_MATCH_1)
    # Touched: an up-to-date tidy_finding isn't rebuilt, so tidy wouldn't run.
    add_test(NAME template_example_project_tidy_touch
      COMMAND ${CMAKE_COMMAND} -E touch "${CMAKE_CURRENT_BINARY_DIR}/template_example_project/projects/tidy_finding/main.cpp")
    set_tests_properties(template_example_project_tidy_touch PROPERTIES
      FIXTURES_REQUIRED template_example_project_build_done FIXTURES_SETUP template_example_project_tidy_touched)
    add_test(NAME template_example_project_tidy
      COMMAND ${CMAKE_COMMAND} --build --preset ${PX_TEST_PRESET} --target tidy_finding)
    set_tests_properties(template_example_project_tidy PROPERTIES
      WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/template_example_project"
      FIXTURES_REQUIRED "template_example_project_build_done;template_example_project_tidy_touched"
      PASS_REGULAR_EXPRESSION "main\\.cpp:[0-9]+:[0-9]+: [^\n]*\\[bugprone-integer-division")
  endif()

  # A git repo of this checkout's framework/ and template/, which the
  # template's bootstrap fetches px from.
  set(px_repo "${CMAKE_CURRENT_BINARY_DIR}/px_repo")
  add_test(NAME new_project_px_repo
    COMMAND ${CMAKE_COMMAND} -D "OUT=${px_repo}" -D "REPO=${repo}" -P "${CMAKE_CURRENT_SOURCE_DIR}/px_repo.cmake")
  set_tests_properties(new_project_px_repo PROPERTIES FIXTURES_SETUP new_project_px_repo_done)

  if(uv_exe)
    # `px init <name>` (the checkout's template) into <name>/, named after it;
    # px new's script adds libs, then a first configure (no PX_DIR) whose
    # bootstrap fetches px from the local px repo at its tag, and a build.
    set(new_project_dir "${CMAKE_CURRENT_BINARY_DIR}/newproj")
    add_test(NAME new_project_clean COMMAND ${CMAKE_COMMAND} -E rm -rf "${new_project_dir}")
    add_test(NAME new_project_create COMMAND ${px_cli} init newproj)
    set_tests_properties(new_project_create PROPERTIES PASS_REGULAR_EXPRESSION
      "Created newproj \\(px v${px_version_regex}\\) in [^\n]*/newproj\\.")
    add_test(NAME new_project_init_existing COMMAND ${CMAKE_COMMAND} -D "PX=${px_cli}"
      -D "DIR=${CMAKE_CURRENT_BINARY_DIR}/init_existing" -P "${CMAKE_CURRENT_SOURCE_DIR}/init_existing.cmake")
    set_tests_properties(new_project_init_existing PROPERTIES FIXTURES_REQUIRED px_cli
      PASS_REGULAR_EXPRESSION "merged an existing project")
    # Outside any repo (git stops at this build dir), px init makes one on
    # main, the template CI's branch, whatever git's default.
    set(branch_dir "${CMAKE_CURRENT_BINARY_DIR}/branchproj")
    add_test(NAME new_project_branch
      COMMAND sh -c "rm -rf \"$1\" && \"$0\" init \"$1\" >/dev/null && git -C \"$1\" symbolic-ref HEAD" ${px_cli} "${branch_dir}")
    set_tests_properties(new_project_branch PROPERTIES FIXTURES_REQUIRED px_cli
      ENVIRONMENT_MODIFICATION "GIT_CEILING_DIRECTORIES=set:${CMAKE_CURRENT_BINARY_DIR}"
      PASS_REGULAR_EXPRESSION "^refs/heads/main\n$")
    # Again, now that the dir isn't empty and there's no terminal to ask on: refused.
    add_test(NAME new_project_not_empty COMMAND ${px_cli} init)
    set_tests_properties(new_project_not_empty PROPERTIES WORKING_DIRECTORY "${new_project_dir}"
      FIXTURES_REQUIRED new_project_created PASS_REGULAR_EXPRESSION "isn't empty: --force")
    # A '-' in the dir's name is a '_' in the project's.
    add_test(NAME new_project_hyphen
      COMMAND sh -c "\"$0\" -E rm -rf new-proj && \"$1\" init new-proj" ${CMAKE_COMMAND} ${px_cli})
    set_tests_properties(new_project_hyphen PROPERTIES FIXTURES_REQUIRED px_cli
      PASS_REGULAR_EXPRESSION "Created new_proj \\(px")
    # --name: the current dir, under another name.
    add_test(NAME new_project_named
      COMMAND sh -c "\"$0\" -E rm -rf named-dir && mkdir named-dir && cd named-dir && \"$1\" init --name poet && grep -q 'project(poet' CMakeLists.txt"
        ${CMAKE_COMMAND} ${px_cli})
    set_tests_properties(new_project_named PROPERTIES FIXTURES_REQUIRED px_cli)
    # Inside px's own checkout: its origin isn't the project's to set.
    add_test(NAME new_project_set_remote_refused COMMAND ${px_cli} set-remote https://example.com/newproj.git)
    set_tests_properties(new_project_set_remote_refused PROPERTIES WORKING_DIRECTORY "${new_project_dir}"
      FIXTURES_REQUIRED new_project_created PASS_REGULAR_EXPRESSION "part of the repo at")
    # px new's script: the lib's header includes
    # "newproj/util/export.hpp"; a test in tests/test_vec.
    add_test(NAME new_project_add_lib
      COMMAND sh -c "\"$0\" -D NAME=util -D TYPE=SHARED -P \"$1\" && \"$0\" -D NAME=app -D TYPE=EXE -P \"$1\" && \"$0\" -D NAME=vec -D TYPE=TEST -P \"$1\""
        ${CMAKE_COMMAND} "${repo}/framework/utils/new_target.cmake")
    set_tests_properties(new_project_add_lib PROPERTIES WORKING_DIRECTORY "${new_project_dir}"
      FIXTURES_REQUIRED new_project_created FIXTURES_SETUP new_project_lib_added)
    add_test(NAME new_project_configure
      COMMAND ${CMAKE_COMMAND} --fresh -S "${new_project_dir}" -B "${new_project_dir}/.build" -G Ninja -D "PX_GIT_REPOSITORY=${px_repo}")
    set_tests_properties(new_project_clean PROPERTIES FIXTURES_SETUP new_project_cleaned)
    set_tests_properties(new_project_create PROPERTIES
      FIXTURES_REQUIRED "px_cli;new_project_cleaned" FIXTURES_SETUP new_project_created)
    add_test(NAME new_project_build COMMAND ${CMAKE_COMMAND} --build "${new_project_dir}/.build" --target all verify_headers)
    set_tests_properties(new_project_build PROPERTIES FIXTURES_REQUIRED new_project_configured ENVIRONMENT_MODIFICATION PX_DIR=unset:
      FIXTURES_SETUP new_project_built)
    # px new --test's test_vec (tests/test_vec.cpp, the test_ prefix added).
    add_test(NAME new_project_test COMMAND ${CMAKE_CTEST_COMMAND} --test-dir "${new_project_dir}/.build" -R "^test_vec$")
    set_tests_properties(new_project_test PROPERTIES FIXTURES_REQUIRED new_project_built
      PASS_REGULAR_EXPRESSION "100% tests passed")
    # No preset configure (no .build/active_preset): px list reads the
    # CMakeLists.txt files, and says so.
    add_test(NAME new_project_list COMMAND ${px_cli} list)
    set_tests_properties(new_project_list PROPERTIES WORKING_DIRECTORY "${new_project_dir}" FIXTURES_REQUIRED new_project_built
      PASS_REGULAR_EXPRESSION "app\n.*util\n.*test_vec\n.*No target list from a configure yet")
    # px user: a personal preset file (committed) and this machine's
    # CMakeUserPresets.json including it; again, both kept. With PX_DIR set in
    # the file (and not in the environment), px builds with its preset: plain
    # CMake reads it through the stub (and px's presets through the file's own
    # include of CMakePresets.json).
    add_test(NAME new_project_user
      COMMAND sh -c "\"$0\" user ana && \"$0\" user ana && \"$1\" -D FILE=cmake/presets/users/ana.json -D \"PX_DIR=$2\" -P \"$3\""
        ${px_cli} ${CMAKE_COMMAND} "${repo}/framework" "${CMAKE_CURRENT_SOURCE_DIR}/user_preset.cmake")
    set_tests_properties(new_project_list PROPERTIES FIXTURES_SETUP new_project_listed)
    set_tests_properties(new_project_user PROPERTIES WORKING_DIRECTORY "${new_project_dir}"
      FIXTURES_REQUIRED new_project_listed FIXTURES_SETUP new_project_user_done
      PASS_REGULAR_EXPRESSION "wrote cmake/presets/users/ana\\.json.*includes cmake/presets/users/ana\\.json.*is there: kept.*already includes it")
    add_test(NAME new_project_user_build COMMAND ${px_cli} build --preset ana)
    set_tests_properties(new_project_user_build PROPERTIES WORKING_DIRECTORY "${new_project_dir}"
      FIXTURES_REQUIRED new_project_user_done ENVIRONMENT_MODIFICATION PX_DIR=unset:
      PASS_REGULAR_EXPRESSION "px +-> ${px_version_regex} \\(${repo}/framework\\)\n[^\n]*Project +-> newproj\n[^\n]*Preset +-> ana \\(Debug"
      FAIL_REGULAR_EXPRESSION "CMake Error")
    # px user's build and test presets: plain cmake and ctest take them.
    add_test(NAME new_project_user_cmake_build COMMAND ${CMAKE_COMMAND} --build --preset ana)
    add_test(NAME new_project_user_ctest COMMAND ${CMAKE_CTEST_COMMAND} --preset ana)
    set_tests_properties(new_project_user_build PROPERTIES FIXTURES_SETUP new_project_user_built)
    set_tests_properties(new_project_user_cmake_build new_project_user_ctest PROPERTIES
      WORKING_DIRECTORY "${new_project_dir}" FIXTURES_REQUIRED new_project_user_built RESOURCE_LOCK new_project)
    set_tests_properties(new_project_configure PROPERTIES
      FIXTURES_REQUIRED "new_project_px_repo_done;new_project_created;new_project_lib_added" FIXTURES_SETUP new_project_configured
      ENVIRONMENT_MODIFICATION PX_DIR=unset:
      PASS_REGULAR_EXPRESSION "px +-> ${px_version_regex} \\([^)]*/\\.deps/px-v${px_version_regex}/framework\\)\n[^\n]*Project +-> newproj\n"
      FAIL_REGULAR_EXPRESSION "CMake Error")

    # px installed by uv from the px repo's tag, as install.sh does: `px init`
    # copies its own framework/ into the project's .deps, so `px config`
    # fetches nothing.
    set(seed_tools "${CMAKE_CURRENT_BINARY_DIR}/px_seed_tools")
    set(seed_dir "${CMAKE_CURRENT_BINARY_DIR}/seedproj")
    if(WIN32)
      set(px_repo_url "file:///${px_repo}")
      set(seed_px "${seed_tools}/bin/px.exe")
    else()
      set(px_repo_url "file://${px_repo}")
      set(seed_px "${seed_tools}/bin/px")
    endif()
    add_test(NAME new_project_seed_install COMMAND ${CMAKE_COMMAND} -E env
      "UV_TOOL_DIR=${seed_tools}/tools" "UV_TOOL_BIN_DIR=${seed_tools}/bin"
      ${uv_exe} tool install -q --force "git+${px_repo_url}@v${PX_VERSION}")
    add_test(NAME new_project_seed_clean COMMAND ${CMAKE_COMMAND} -E rm -rf "${seed_dir}")
    add_test(NAME new_project_seed_create COMMAND ${seed_px} init seedproj)
    add_test(NAME new_project_seed_configure COMMAND ${seed_px} config)
    set_tests_properties(new_project_seed_install PROPERTIES
      FIXTURES_REQUIRED new_project_px_repo_done FIXTURES_SETUP new_project_seed_installed)
    set_tests_properties(new_project_seed_clean PROPERTIES FIXTURES_SETUP new_project_seed_cleaned)
    set_tests_properties(new_project_seed_create PROPERTIES WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
      FIXTURES_REQUIRED "new_project_seed_installed;new_project_seed_cleaned" FIXTURES_SETUP new_project_seed_created
      ENVIRONMENT_MODIFICATION "PX_DIR=unset:;PX_GIT_REPOSITORY=set:${px_repo_url}")
    set_tests_properties(new_project_seed_configure PROPERTIES WORKING_DIRECTORY "${seed_dir}"
      FIXTURES_REQUIRED new_project_seed_created
      ENVIRONMENT_MODIFICATION "PX_DIR=unset:;PX_GIT_REPOSITORY=set:${px_repo_url}"
      PASS_REGULAR_EXPRESSION "px +-> ${px_version_regex} \\([^)]*/seedproj/\\.deps/px-v${px_version_regex}/framework\\)\n"
      FAIL_REGULAR_EXPRESSION "Fetching px|CMake Error")

    # A project from the latest released template of this major (minor in
    # 0.x), upgraded by `px upgrade` to this checkout, then used through px:
    # what the Stability promise covers.
    add_test(NAME template_compat COMMAND ${CMAKE_COMMAND} -D "OUT=${CMAKE_CURRENT_BINARY_DIR}"
      -D "REPO=${repo}" -D "DEPS=${deps_dir}" -D "PX=${px_cli}"
      -P "${CMAKE_CURRENT_SOURCE_DIR}/template_compat.cmake")
    set_tests_properties(template_compat PROPERTIES FIXTURES_REQUIRED px_cli FIXTURES_SETUP template_compat_done)
    add_test(NAME template_compat_format COMMAND ${px_cli} format --check)
    set_tests_properties(template_compat_format PROPERTIES FIXTURES_REQUIRED template_compat_done
      WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/compat" ENVIRONMENT_MODIFICATION "PX_DIR=set:${repo}/framework")
  endif()
endif()

# One ccache for all, outside the fixture sources.
get_property(tests DIRECTORY PROPERTY TESTS)
set_tests_properties(${tests} PROPERTIES ENVIRONMENT "CCACHE_DIR=${CMAKE_CURRENT_BINARY_DIR}/ccache")
# These check where ccache's cache goes without it.
if(ccache_dir_tests)
  set_tests_properties(${ccache_dir_tests} PROPERTIES ENVIRONMENT_MODIFICATION "CCACHE_DIR=unset:")
endif()
set_tests_properties(${compiler_cache_remote_tests} PROPERTIES
  ENVIRONMENT_MODIFICATION "SCCACHE_REDIS_ENDPOINT=set:tcp://127.0.0.1:1")
