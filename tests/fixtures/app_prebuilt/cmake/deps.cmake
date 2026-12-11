include_guard(DIRECTORY)

# PX_TEST_SDK_DIR: the driver's install of fixtures/prebuilt_sdk.
if(WIN32)
  set(sdk_lib lib/sdk.lib)
else()
  set(sdk_lib lib/libsdk.a)
endif()
px_import_prebuilt(sdk::sdk DIR "${PX_TEST_SDK_DIR}" LIB ${sdk_lib})
px_import_prebuilt(missing::missing DIR sdk/missing OPTIONAL)
