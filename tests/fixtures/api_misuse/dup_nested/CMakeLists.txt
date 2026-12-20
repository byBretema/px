# A nested px project (duplicate_nested): its SHARED x links fmt, as the
# parent's a does; only the outermost project's summary sees both.
px_pre_project(PX_VERSION 0.10)
project(child CXX)
px_post_project()
add_subdirectory(x)
