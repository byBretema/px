#include "myproj/engine/engine.hpp"

#include <dyn/dyn.hpp>
#include <sdk/sdk.hpp>

#include <string>

#ifdef _WIN32
#include <windows.h>
#else
#include <dlfcn.h>
#endif

#ifdef __APPLE__
extern "C" int objc_probe(); // objc_probe.mm, globbed on macOS only
#endif

// With a dir argument: loads the plug module from it, as a plugin loader would.
static bool plug_ok(const std::string& dir) {
#ifdef _WIN32
    HMODULE lib = LoadLibraryA((dir + "/plug.dll").c_str());
    auto answer = lib ? reinterpret_cast<int (*)()>(GetProcAddress(lib, "plug_answer")) : nullptr;
#else
    void* lib = dlopen((dir + "/libplug.so").c_str(), RTLD_NOW);
    auto answer = lib ? reinterpret_cast<int (*)()>(dlsym(lib, "plug_answer")) : nullptr;
#endif
    return answer && answer() == 42;
}

int main(int argc, char** argv) {
    if (argc > 1) {
        return plug_ok(argv[1]) ? 0 : 1;
    }
#ifdef __APPLE__
    if (objc_probe() != 5) {
        return 1;
    }
#endif
    return sdk::answer() == 42 && dyn::answer() == 7 && engine_answer() == 3 ? 0 : 1;
}
