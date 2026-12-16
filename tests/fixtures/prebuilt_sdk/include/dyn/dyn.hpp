#pragma once

#if defined(_WIN32) && defined(DYN_BUILDING)
#define DYN_API __declspec(dllexport)
#elif defined(_WIN32)
#define DYN_API __declspec(dllimport)
#else
#define DYN_API
#endif

namespace dyn {
DYN_API int answer();
}
