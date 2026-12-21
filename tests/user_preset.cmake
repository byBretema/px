# cmake -D FILE=<cmake/presets/users/<name>.json> -D PX_DIR=<dir> -P user_preset.cmake
# Sets PX_DIR in the first configure preset's cacheVariables of a personal
# preset file `px user` wrote, as its owner would by hand.
cmake_minimum_required(VERSION 3.28)
file(READ "${FILE}" json)
string(JSON json SET "${json}" configurePresets 0 cacheVariables PX_DIR "\"${PX_DIR}\"")
file(WRITE "${FILE}" "${json}\n")
