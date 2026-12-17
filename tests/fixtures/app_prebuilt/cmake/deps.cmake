include_guard(DIRECTORY)

# PX_TEST_SDK_DIR: the driver's install of fixtures/prebuilt_sdk.
# dyn: a DLL outside the build tree, so the app only runs if px copies it
# next to the exe (Windows) or installs it.
if(WIN32)
  set(sdk_lib lib/sdk.lib)
  set(dyn LIB lib/dyn.lib DLL bin/dyn.dll)
elseif(APPLE)
  set(sdk_lib lib/libsdk.a)
  set(dyn LIB lib/libdyn.dylib)
else()
  set(sdk_lib lib/libsdk.a)
  set(dyn LIB lib/libdyn.so)
endif()
px_import_prebuilt(sdk::sdk DIR "${PX_TEST_SDK_DIR}" LIB ${sdk_lib})
px_import_prebuilt(dyn::dyn DIR "${PX_TEST_SDK_DIR}" ${dyn})
px_import_prebuilt(missing::missing DIR sdk/missing OPTIONAL)
# Loaded at run time, linked by nothing; a dir goes as a whole.
px_runtime_files(runtime/plugin.txt runtime/samples)
