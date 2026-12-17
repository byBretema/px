#include "myproj/plug/export.hpp"

#include <dyn/dyn.hpp>

extern "C" MYPROJ_PLUG_API int plug_answer() {
    return dyn::answer() * 6;
}
