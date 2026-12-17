# A plugin in a subdir of the exes' dir, which the install keeps (bin/plugins),
# with a SHARED dep found through its RPATH there.
px_make_lib(plug MODULE DEPS dyn::dyn)
set_target_properties(${PX_TARGET} PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_RUNTIME_OUTPUT_DIRECTORY}/plugins")
