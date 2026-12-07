cmake_minimum_required(VERSION 3.28)

find_package(px REQUIRED CONFIG PATHS "${CMAKE_CURRENT_LIST_DIR}/../../../framework" NO_DEFAULT_PATH)
px_pre_project(${DECLARED})
project(px_version_declared NONE)
