px_make_lib(hidden_user SHARED DEPS myproj::hidden)
set_target_properties(myproj_hidden_user PROPERTIES EXCLUDE_FROM_ALL ON)
