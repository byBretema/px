# A nested px project (duplicate_nested): its SHARED x links fmt, as the
# parent's a does; only the outermost project's summary sees both. Its MODULE
# plug (module_clash) builds the parent's plug file. Its legacy dir
# (legacy_nested) is refused.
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
