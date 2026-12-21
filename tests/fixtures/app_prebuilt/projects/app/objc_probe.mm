// Objective-C++: compiled on macOS only, where px enables OBJCXX for it;
// ignored elsewhere (main.cpp calls it on __APPLE__ only). __OBJC__ proves
// the compiler took it as Objective-C++, without the runtime (libobjc, which
// a real one links with its frameworks).
#ifndef __OBJC__
#error "objc_probe.mm was not compiled as Objective-C++"
#endif

extern "C" int objc_probe();

extern "C" int objc_probe() {
    return 5;
}
