# A nested px project (duplicate_nested): its SHARED x links fmt, as the
# parent's a does; only the outermost project's summary sees both. Its MODULE
# plug (module_clash) builds the parent's plug file. Its legacy dir
# (legacy_nested) is refused.
# (nested_options) Its own default differs from the tree's: logged, never
# written to the shared cache.
if(CASE STREQUAL "nested_options")
  set(PX_USE_LTO OFF)
endif()
px_pre_project(PX_VERSION 0.10)
project(child CXX)
px_post_project()
if(CASE STREQUAL "module_clash")
  add_subdirectory(plug)
elseif(CASE STREQUAL "legacy_nested")
  px_add_legacy(legacy_child)
else()
  add_subdirectory(x)
endif()
