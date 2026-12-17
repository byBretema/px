px_make_lib(hidden_user SHARED DEPS myproj::hidden)
set_target_properties(${PX_TARGET} PROPERTIES EXCLUDE_FROM_ALL ON)
