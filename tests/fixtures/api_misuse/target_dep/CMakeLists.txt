# A dep whose targets are named neither <ns>::<name> nor <name>
# (api_misuse CASE=target_*).
cmake_minimum_required(VERSION 3.28)
project(mydep NONE)
add_library(mydep_core INTERFACE)
add_library(mydep_extra INTERFACE)
