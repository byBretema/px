// Copied-in code (vendor/): reached through lib::vendor, which stat lists
// in PRIVATE_DEPS. A STATIC lib keeps it in its interface as $<LINK_ONLY>,
// so the installed package carries an empty lib::vendor.
#pragma once

inline const char* vendor_prefix() { return "stat"; }
