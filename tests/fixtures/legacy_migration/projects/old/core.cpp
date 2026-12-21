#include "oldcore/core.h"
#include "oldcore/version.h"

int old_core(int unused) {
    double d = 35.9;
    return (int)d + OLDCORE_VERSION;
}
