// Objective-C++ (@autoreleasepool): compiled on macOS only, where px enables
// OBJCXX for it; ignored elsewhere (main.cpp calls it on __APPLE__ only).
extern "C" int objc_probe();

extern "C" int objc_probe() {
    @autoreleasepool {
        return 5;
    }
}
