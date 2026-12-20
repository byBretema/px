# A dep whose configure warns (api_misuse CASE=dep_messages).
cmake_minimum_required(VERSION 3.28)
project(noisy NONE)
message(WARNING "px fixture: noisy dep's configure warning")
add_library(noisy INTERFACE)
