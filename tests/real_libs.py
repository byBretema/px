#!/usr/bin/env python3
"""Real, popular libraries through px, as a user has them (CONTRIBUTING.md
"Real libraries"). Not in ctest nor CI: it needs the network and takes minutes.

    just test_real [<name>...]         # python3 tests/real_libs.py [<name>...]
    just test_real fmt curl@curl-8_11_0

Each one: px init, px add (its latest release, or the version after @), a lib
that has it in its headers, px install, then a plain CMake project that finds the
package, builds and runs. The latest release on purpose: a library that changes
how it installs is what this finds. One dir per library in .build/real/<name>,
with a log.txt; only the fetched sources are kept between runs."""
import argparse
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OUT = REPO / ".build/real"
BIN = OUT / "venv" / ("Scripts" if os.name == "nt" else "bin")
PX = BIN / ("px.exe" if os.name == "nt" else "px")  # this checkout's, not the installed one

# name: (what px add takes, target in DEPS, include, an int expression that is 0,
#        OPTIONS). --system ones are skipped when they aren't installed.
LIBS = {
    "fmt": ("fmtlib/fmt", "fmt::fmt", "fmt/format.h", 'fmt::format("{}", 42) != "42"', "FMT_INSTALL=ON"),
    "spdlog": ("gabime/spdlog", "spdlog::spdlog", "spdlog/spdlog.h", "SPDLOG_VER_MAJOR < 1", "SPDLOG_INSTALL=ON"),
    "json": ("nlohmann/json", "nlohmann_json::nlohmann_json", "nlohmann/json.hpp",
             'nlohmann::json::parse("[1,2]").size() != 2', ""),
    "eigen": ("gl:libeigen/eigen", "Eigen3::Eigen", "Eigen/Dense", "Eigen::Vector3d(1, 2, 2).norm() != 3", ""),
    "glm": ("g-truc/glm", "glm::glm", "glm/glm.hpp", "glm::dot(glm::vec2(1, 2), glm::vec2(2, 1)) != 4.0f", "GLM_BUILD_INSTALL=ON"),
    "zlib": ("madler/zlib", "ZLIB::ZLIB", "zlib.h", "zlibVersion()[0] != ZLIB_VERSION[0]", ""),
    "libpng": ("pnggroup/libpng", "libpng::png_shared", "png.h",
               "png_access_version_number() != PNG_LIBPNG_VER", ""),
    "curl": ("curl/curl", "CURL::libcurl", "curl/curl.h",
             "curl_version_info(CURLVERSION_NOW)->version_num != LIBCURL_VERSION_NUM",
             "CURL_USE_LIBPSL=OFF CURL_USE_LIBSSH2=OFF"),
    "mbedtls": ("Mbed-TLS/mbedtls@v3.6.2", "MbedTLS::mbedtls", "mbedtls/ssl.h",
                "[] { mbedtls_ssl_config c; mbedtls_ssl_config_init(&c); mbedtls_ssl_config_free(&c); return 0; }()",
                "DISABLE_PACKAGE_CONFIG_AND_INSTALL=OFF"),
    "abseil": ("abseil/abseil-cpp", "absl::strings", "absl/strings/str_cat.h",
               'absl::StrCat("a", 1) != "a1"', "ABSL_ENABLE_INSTALL=ON"),
    "yaml-cpp": ("jbeder/yaml-cpp", "yaml-cpp::yaml-cpp", "yaml-cpp/yaml.h",
                 'YAML::Load("[1, 2]").size() != 2', "YAML_CPP_INSTALL=ON"),
    "pugixml": ("zeux/pugixml", "pugixml::pugixml", "pugixml.hpp",
                '!pugi::xml_document().load_string("<a/>")', ""),
    "sdl": ("libsdl-org/SDL", "SDL3::SDL3", "SDL3/SDL.h", "SDL_GetVersion() != SDL_VERSION",
            "SDL_X11=OFF SDL_WAYLAND=OFF SDL_UNIX_CONSOLE_BUILD=ON SDL_INSTALL=ON"),
    "cli11": ("CLIUtils/CLI11", "CLI11::CLI11", "CLI/CLI.hpp", 'CLI::App("a").get_description() != "a"', "CLI11_INSTALL=ON"),
    "stb": ("nothings/stb@master", "stb::stb", "stb_easy_font.h", "stb_easy_font_height(const_cast<char*>(\"\")) != 0", ""),
    "openssl-system": ("--system OpenSSL::SSL", "OpenSSL::SSL", "openssl/ssl.h",
                       "OPENSSL_VERSION_MAJOR < 1", ""),
    "boost-system": ("--system Boost::filesystem", "Boost::filesystem", "boost/filesystem.hpp",
                     'boost::filesystem::path("/a/b").filename() != "b"', ""),
    "glfw-system": ("--system glfw3", "glfw", "GLFW/glfw3.h", "glfwGetVersionString() == nullptr", ""),
    "qt-system": ("--system Qt6::Network", "Qt6::Network", "QtNetwork/QHostAddress",
                  'QHostAddress("1.2.3.4").isNull()', ""),
}


class Failed(Exception):
    pass


def check(name, jobs):
    """'ok', or why it was skipped; raises Failed with the end of the log."""
    name, _, version = name.partition("@")
    source, target, include, wrong, options = LIBS[name]
    system = source.startswith("--system")
    if version:
        source = f"{source.partition('@')[0]}@{version}"
    work = OUT / name
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    log = work / "log.txt"
    env = {**os.environ, "PX_DIR": (REPO / "framework").as_posix(), "PX_DEPS_DIR": (OUT / "deps").as_posix(),
           "CMAKE_BUILD_PARALLEL_LEVEL": str(jobs)}
    if not system:
        env.pop("CMAKE_PREFIX_PATH", None)

    def run(*command, cwd, may_fail=False):
        with log.open("a", encoding="utf-8") as out:
            out.write(f"\n$ {' '.join(map(str, command))}\n")
            out.flush()
            rc = subprocess.run([str(c) for c in command], cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                stdout=out, stderr=subprocess.STDOUT).returncode
        if rc and not may_fail:
            tail = log.read_text(encoding="utf-8", errors="replace").splitlines()[-25:]
            raise Failed("\n".join([f"exit {rc}: {' '.join(map(str, command))}", *tail]))
        return rc

    def px(*args, **kw):
        return run(PX, *args, **kw)

    px("init", "own", cwd=work)
    own = work / "own"
    px("new", "--lib", "wrap", cwd=own)
    deps = own / "cmake/deps.cmake"
    failed = px("add", *source.split(), *([] if system or name == "stb" else ["--target", target]), cwd=own,
                may_fail=system or options)
    if failed and system:
        return "skipped, not installed"
    if failed:
        # It doesn't configure without its OPTIONS: by hand, as px add says.
        found = re.search(r"^px: \S+ (\S+): fetching", log.read_text(encoding="utf-8"), re.M)
        if not found or source.startswith("gl:"):
            raise Failed(f"px add failed: {log}")
        with deps.open("a", encoding="utf-8") as text:
            text.write(f"\npx_import_dependency({target}\n  GITHUB  {source.partition('@')[0]}\n  TAG     {found[1]}\n)\n")
    if options:
        text = deps.read_text(encoding="utf-8")
        end = text.rindex(")")
        deps.write_text(f"{text[:end]}  OPTIONS {options}\n)\n", encoding="utf-8")
    px("link", target, "wrap", cwd=own)
    (own / "projects/wrap/wrap.hpp").write_text(
        f"#pragma once\n#include <own/wrap/export.hpp>\n#include <{include}>\nOWN_WRAP_API int wrap();\n",
        encoding="utf-8")
    (own / "projects/wrap/wrap.cpp").write_text(
        f'#include "wrap.hpp"\nint wrap() {{ return ({wrong}) ? 1 : 0; }}\n', encoding="utf-8")
    px("install", cwd=own)

    use = work / "use"
    use.mkdir()
    (use / "CMakeLists.txt").write_text(f"""cmake_minimum_required(VERSION 3.28)
project(use LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 23)
find_package(own REQUIRED)
add_executable(use main.cpp)
target_link_libraries(use PRIVATE own::wrap)
""", encoding="utf-8")
    (use / "main.cpp").write_text(
        f"#include <own/wrap/wrap.hpp>\nint main() {{ return wrap() + (({wrong}) ? 2 : 0); }}\n", encoding="utf-8")
    prefix = own / ".install/debug"
    env["PATH"] = f"{prefix / 'bin'}{os.pathsep}{env['PATH']}"
    run("cmake", "-S", use, "-B", use / "build", "-G", "Ninja", "-D", "CMAKE_BUILD_TYPE=Debug",
        "-D", f"CMAKE_PREFIX_PATH={prefix.as_posix()}", cwd=use)
    leaked = [f for f in (prefix / "lib/cmake/own").glob("*.cmake")
              if (OUT / "deps").as_posix() in f.read_text(encoding="utf-8")]
    if leaked:
        raise Failed(f"the package points at the sources: {leaked}")
    run("cmake", "--build", use / "build", cwd=use)
    run(use / "build" / ("use.exe" if os.name == "nt" else "use"), cwd=use)
    text = log.read_text(encoding="utf-8", errors="replace")
    return next((line.partition(" to cmake")[0] for line in text.splitlines() if line.startswith("Added ")),
                "declared by hand, with its OPTIONS") + \
        (" (with warnings: see the log)" if "CMake Warning" in text else "")


def main():
    parser = argparse.ArgumentParser(description="Real libraries through px: add, install, use from plain CMake.")
    parser.add_argument("names", nargs="*", metavar="<name>[@<version>]", help=f"default all: {', '.join(LIBS)}")
    parser.add_argument("-j", type=int, default=2, help="libraries at once (default 2)")
    args = parser.parse_args()
    unknown = [n for n in args.names if n.partition("@")[0] not in LIBS]
    if unknown:
        parser.error(f"unknown {', '.join(unknown)}; there are {', '.join(LIBS)}")
    names = args.names or list(LIBS)
    if not PX.is_file():
        subprocess.run([sys.executable, "-m", "venv", str(OUT / "venv")], check=True)
        subprocess.run([str(BIN / "python"), "-m", "pip", "install", "-q", "--disable-pip-version-check",
                        "-e", str(REPO)], check=True)
    jobs = max(1, (os.cpu_count() or 2) // args.j)
    failed = []

    def one(name):
        start = time.monotonic()
        try:
            result, ok = check(name, jobs), True
        except Failed as error:
            result, ok = str(error), False
        return name, ok, result, time.monotonic() - start

    with concurrent.futures.ThreadPoolExecutor(args.j) as pool:
        for future in concurrent.futures.as_completed([pool.submit(one, n) for n in names]):
            name, ok, result, seconds = future.result()
            print(f"{'ok  ' if ok else 'FAIL'} {name:15} {seconds:4.0f}s  {result}", flush=True)
            if not ok:
                failed.append(name)
    print(f"\n{len(names) - len(failed)} of {len(names)} fine" + (f"; failed: {', '.join(failed)}" if failed else "")
          + f". Logs: {OUT}/<name>/log.txt")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())
