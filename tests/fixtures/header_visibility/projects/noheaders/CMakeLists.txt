# No headers, and a file name of its own: the configure log must show it.
px_make_lib(noheaders STATIC)
set_target_properties(myproj_noheaders PROPERTIES PREFIX "")
