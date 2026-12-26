"""px's command line: `px init` and `px upgrade` copy the template shipped
with it; the rest drive a project's CMake build. Those only trigger: the logic
lives in px's CMake code and presets, so plain `cmake --preset` works without it."""

import argparse
import atexit
import contextlib
import difflib
import json
import math
import os
import re
import shutil
import signal
import subprocess
import sys
from collections import Counter
from pathlib import Path
from typing import NoReturn

UPSTREAM = "https://github.com/byBretema/px.git"
# template/, docs/, framework/, CHANGELOG.md and README.md, copied into the package when
# it's built (pyproject.toml); an editable install uses the checkout's.
HERE = Path(__file__).parent
SHIPPED = HERE if (HERE / "template").is_dir() else HERE.parents[1]
TEMPLATE = SHIPPED / "template"
DOCS = SHIPPED / "docs"
README = SHIPPED / "README.md"
FRAMEWORK = SHIPPED / "framework"
# Not the package metadata's (the same): importlib.metadata is slow to import.
VERSION = re.search(r"^set\(PX_VERSION (.+)\)", (FRAMEWORK / "version.cmake").read_text(encoding="utf-8"), re.M)[1]
# Source files px globs (framework/utils/sources.cmake): .mm/.m on macOS only.
SOURCE_SUFFIXES = (".cpp", ".cc", ".cxx", ".c") + ((".mm", ".m") if sys.platform == "darwin" else ())

# Flag -> cache option. Given ones reconfigure; the build dir's cache keeps
# them until given again. CMake rejects bad combinations.
CHECKS = {
    "strict": ("PX_WARNINGS_AS_ERRORS", "warnings as errors"),
    "asan": ("PX_ENABLE_ASAN", "AddressSanitizer"),
    "ubsan": ("PX_ENABLE_UBSAN", "UndefinedBehaviorSanitizer"),
    "tsan": ("PX_ENABLE_TSAN", "ThreadSanitizer"),
    "msan": ("PX_ENABLE_MSAN", "MemorySanitizer (Clang only)"),
    "lsan": ("PX_ENABLE_LSAN", "LeakSanitizer"),
    "hardening": ("PX_ENABLE_HARDENING", "hardening (on by default)"),
    "stl_assertions": ("PX_ENABLE_STL_ASSERTIONS", "STL assertions beyond Debug"),
    "tidy": ("PX_USE_CLANG_TIDY", "clang-tidy while building (.clang-tidy)"),
    "lto": ("PX_USE_LTO", "LTO in release and profile (on by default)"),
    "pch": ("PX_USE_PCH", "precompiled headers of targets with PCH (cold builds: CI)"),
    "deps_warnings": ("PX_DEPS_WARNINGS", "deps' own compiler warnings and configure messages"),
}

# --<compiler>: C and C++ compiler. A versioned one (clang-19, g++-14) stands in
# where the plain name isn't on PATH.
COMPILERS = {
    "clang": ("clang-cl", "clang-cl") if sys.platform == "win32" else ("clang", "clang++"),
    "gcc": ("gcc", "g++"),
    "msvc": ("cl", "cl"),
}


def die(msg) -> NoReturn:
    print(f"px: {msg}", file=sys.stderr)
    sys.exit(1)


def banner(title):
    print(f"\n{'- ' * 16}[ {title} ]{' -' * 16}\n", flush=True)


def remove_tree(path):
    """shutil.rmtree, read-only files too (git's objects on Windows)."""
    def writable(func, failed, _exc):
        os.chmod(failed, 0o700)
        func(failed)
    if sys.version_info >= (3, 12):
        shutil.rmtree(path, onexc=writable)
    else:
        shutil.rmtree(path, onerror=writable)


def call(cmd, cwd=None):
    """Runs cmd on this terminal; exits with its code if it fails."""
    rc = subprocess.run([str(c) for c in cmd], cwd=cwd).returncode
    if rc:
        sys.exit(rc)


def utf8_console(build_dir):
    """Windows: this console in UTF-8 until px exits. cl prints the headers it
    read in the console's code page and Ninja takes them as UTF-8: in another
    one, a header under a non-ASCII path is never found, so every build
    rebuilds. Not if the build dir was generated in another one with a
    translated cl: its /showIncludes prefix would no longer match, and header
    edits would rebuild nothing."""
    try:
        (Path(build_dir) / "CMakeFiles/rules.ninja").read_text(encoding="utf-8")
    except UnicodeDecodeError:
        return
    except OSError:
        pass
    import ctypes
    kernel32 = ctypes.windll.kernel32  # type: ignore[attr-defined]
    before = kernel32.GetConsoleOutputCP()
    if before not in (0, 65001):
        # First the way back. Ctrl+Break would end px without its exit
        # handlers: as Ctrl+C. Only a killed px leaves the console in UTF-8.
        atexit.register(kernel32.SetConsoleOutputCP, before)
        signal.signal(signal.SIGBREAK, signal.default_int_handler)  # type: ignore[attr-defined]
        kernel32.SetConsoleOutputCP(65001)


def compat(version):
    """The part of a version a project needs the same: major, and minor in 0.x."""
    parts = [int(p) for p in re.findall(r"\d+", version)[:2]]
    return tuple(parts) if parts[0] == 0 else (parts[0],)


def numbers(version):
    return tuple(int(p) for p in version.split("."))


def pinned(loader):
    """The px release a cmake/px/px.cmake is for."""
    m = re.search(r"\nset\(__px_version (\d+\.\d+\.\d+)\)", loader)
    return m.group(1) if m else None


def find_compiler(kind):
    """(CC, CXX) for --clang, --gcc or --msvc."""
    cc, cxx = COMPILERS[kind]
    if kind == "msvc":
        # Off PATH in a plain terminal: px's CMake code finds VS's (configs/msvc_env.cmake).
        return (cc, cxx) if sys.platform == "win32" else die("--msvc: Windows only")
    # macOS's /usr/bin/gcc is Apple's clang.
    if shutil.which(cc) and shutil.which(cxx) and not (kind == "gcc" and sys.platform == "darwin"):
        return cc, cxx
    versions = set()
    for d in os.environ.get("PATH", "").split(os.pathsep):
        try:
            files = os.listdir(d) if d else []
        except OSError:  # missing, or not readable
            continue
        versions |= {int(m[1]) for f in files if (m := re.fullmatch(rf"{re.escape(cc)}-(\d+)", f))}
    for v in sorted(versions, reverse=True):
        if shutil.which(f"{cxx}-{v}"):
            return f"{cc}-{v}", f"{cxx}-{v}"
    if kind == "clang" and sys.platform == "win32":
        return cc, cxx  # VS's, as for msvc
    die(f"--{kind}: no {cxx} on PATH")


def git():
    return shutil.which("git") or die("git not found: px needs it")


def origin():
    """PEP 610's record of where uv installed px from: a git repo at a tag."""
    from importlib.metadata import distribution
    try:
        return json.loads(distribution("px-cli").read_text("direct_url.json") or "{}")
    except ValueError:
        return {}


def repository(loader):
    """The git repo a project's cmake/px/px.cmake fetches px from."""
    repo = os.environ.get("PX_GIT_REPOSITORY")
    if not repo:
        m = re.search(r"\n  set\(PX_GIT_REPOSITORY ([^)\n]+)\)", loader)
        repo = m.group(1) if m else UPSTREAM
    return repo


def checked_out(path, version):
    """A full px checkout of that release (cmake/px/px.cmake fetches the
    repo; a copy `seed` made holds framework/ only)."""
    try:
        meta = (path / "pyproject.toml").read_text(encoding="utf-8")
    except OSError:
        return False
    return (path / "cli/px_cli/__init__.py").is_file() and f'\nversion = "{version}"\n' in meta


def repo_key(url):
    return re.sub(r"(\.git)?/*$", "", url.removeprefix("git+"))


def seed(root, loader, setting=lambda name: os.environ.get(name, "")):
    """A project's first configure loads px from <deps>/px-v<version>, fetched
    there if missing (cmake/px/px.cmake). Installed from that tag of that repo,
    this px ships the same framework/: copied there, nothing is fetched, and
    plain `cmake --preset` finds it too."""
    if pinned(loader) != VERSION or not (FRAMEWORK / "pxConfig.cmake").is_file():
        return
    installed = origin()
    if (installed.get("vcs_info", {}).get("requested_revision") != f"v{VERSION}"
            or repo_key(installed.get("url", "")) != repo_key(repository(loader)) or setting("PX_DIR")):
        return
    dest = Path(root, setting("PX_DEPS_DIR") or ".deps") / f"px-v{VERSION}"
    if (dest / "framework/pxConfig.cmake").is_file():
        return
    # Made here: ignored by git, as cmake/px/px.cmake does.
    if not dest.parent.is_dir():
        dest.parent.mkdir(parents=True)
        (dest.parent / ".gitignore").write_text("*\n", encoding="utf-8")
    # Beside it first: a configure never finds half a copy.
    tmp = dest.with_name(dest.name + ".seed")
    shutil.rmtree(tmp, ignore_errors=True)
    shutil.copytree(FRAMEWORK, tmp / "framework")
    shutil.rmtree(dest, ignore_errors=True)
    tmp.rename(dest)


def generated(build_dir):
    """A configure of it got to the end once: a failed first one leaves its
    cache, but nothing `cmake --build` can run, or re-run CMake from."""
    # A failed --fresh leaves build.ninja without the files it includes.
    return all((build_dir / f).is_file() for f in ("CMakeCache.txt", "CMakeFiles/TargetDirectories.txt")) and any(
        any(build_dir.glob(name)) for name in ("build.ninja", "Makefile", "*.sln", "*.slnx", "*.xcodeproj"))


class Project:
    def __init__(self, args):
        self.args = args
        here = Path.cwd().resolve()
        root = next((d for d in [here, *here.parents] if (d / "cmake/px/px.cmake").is_file()), None)
        if not root:
            die("not in a px project: `px init` creates one")
        self.root = root
        self.loader = (root / "cmake/px/px.cmake").read_text(encoding="utf-8")
        self._settings = {}

    def setting(self, name):
        """name as the configure of the chosen preset sees it: its
        cacheVariables, else its environment, else this process's environment
        (as cmake/px/px.cmake reads PX_DIR and PX_DEPS_DIR). CMake resolves the
        preset (includes, inherits, macros): `cmake --preset <p> -N` prints it
        without configuring."""
        if self.preset not in self._settings:
            out = subprocess.run(["cmake", "--preset", self.preset, "-N"], cwd=self.root,
                                 capture_output=True, text=True).stdout
            cache, env, section = {}, {}, None
            for line in out.splitlines():
                if line.startswith("Preset CMake variables:"):
                    section = cache
                elif line.startswith("Preset environment variables:"):
                    section = env
                elif section is not None and (m := re.match(r'^  ([^:=\s]+)(?::\w+)?="(.*)"$', line)):
                    section[m.group(1)] = m.group(2)
            self._settings[self.preset] = (cache, env)
        cache, env = self._settings[self.preset]
        for source in (cache, env, os.environ):
            if source.get(name):
                return source[name]
        return ""

    # The px release this project is on; another major (minor in 0.x) runs
    # that release's px, as its commands may differ: from the checkout of it
    # the project's first configure fetched (offline; stdlib only, so the
    # same Python runs it), else through uvx (uv can't resolve a git tag
    # offline, even one it has cached).
    def delegate(self, argv):
        version = pinned(self.loader)
        if not version or os.environ.get("PX_CLI_DELEGATED"):
            return
        if compat(version) == compat(VERSION) or compat(version) < (0, 5) or self.setting("PX_DIR"):
            return
        checkout = Path(self.root, self.setting("PX_DEPS_DIR") or ".deps") / f"px-v{version}"
        if checked_out(checkout, version):
            os.environ["PX_CLI_DELEGATED"] = "1"
            # px reads its version from its package's metadata: a dist-info
            # of that version beside the checkout (which stays clean), first
            # on sys.path with its cli/.
            meta = checkout.with_name(checkout.name + ".cli") / f"px_cli-{version}.dist-info"
            meta.mkdir(parents=True, exist_ok=True)
            (meta / "METADATA").write_text(f"Metadata-Version: 2.1\nName: px-cli\nVersion: {version}\n")
            run = ("import sys; sys.path[:0] = [sys.argv.pop(1), sys.argv.pop(1)]; sys.argv[0] = 'px';"
                   " import px_cli; px_cli.main()")
            cmd = [sys.executable, "-I", "-c", run, str(meta.parent), str(checkout / "cli"), *argv]
            sys.exit(subprocess.run(cmd).returncode)
        uvx = shutil.which("uvx")
        if not uvx:
            print(f"px: this project is on px {version}, this px is {VERSION}; uvx (uv) runs the matching one",
                  file=sys.stderr)
            return
        os.environ["PX_CLI_DELEGATED"] = "1"
        cmd = [uvx, "--from", f"git+{repository(self.loader)}@v{version}", "px", *argv]
        sys.exit(subprocess.run(cmd).returncode)

    @property
    def active(self):
        """.build/active_preset: preset, build dir, px dir (written at configure)."""
        try:
            return (self.root / ".build/active_preset").read_text(encoding="utf-8").splitlines() + ["", "", ""]
        except OSError:
            return ["", "", ""]

    @property
    def preset(self):
        return getattr(self.args, "preset", None) or self.active[0] or "debug"

    def use_compiler(self, kind):
        """--clang, --gcc, --msvc: the preset <chosen one>-<compiler>, so a build
        dir of its own (CMake fixes the compiler at a dir's first configure) that
        plain cmake and IDEs see too. Written to this machine's
        CMakeUserPresets.json unless there's one of that name."""
        run = subprocess.run(["cmake", "--list-presets"], cwd=self.root, capture_output=True, text=True)
        if run.returncode:
            die(f"--{kind}: CMake can't read the presets:\n{run.stderr.strip()}")
        listed = re.findall(r'^\s+"([^"]+)"', run.stdout, re.M)
        base = self.preset
        # From one compiler's preset to another's: both on the same base.
        m = re.fullmatch(rf"(.+)-({'|'.join(COMPILERS)})", base)
        if m and m[1] in listed:
            base = m[1]
        name = f"{base}-{kind}"
        self.args.preset = name
        if name in listed:
            return
        # Inheriting a missing one would make every preset unreadable.
        if base not in listed:
            die(f"--{kind}: no configure preset '{base}' (there are: {', '.join(listed)})")
        cc, cxx = find_compiler(kind)
        stub, data = self.user_presets(f'add a "{name}" preset')
        data.setdefault("configurePresets", []).append(
            {"name": name, "inherits": base, "displayName": name,
             # Its own even where the base fixes one, whose cached compiler would win.
             "binaryDir": "${sourceDir}/.build/${presetName}", "environment": {"CC": cc, "CXX": cxx}})
        data.setdefault("buildPresets", []).append({"name": name, "configurePreset": name})
        data.setdefault("testPresets", []).append({"name": name, "configurePreset": name, "inherits": ["test-base"]})
        stub.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"px: preset {name} ({cxx}) added to CMakeUserPresets.json (this machine's, ignored by git)", flush=True)

    def user_presets(self, by_hand):
        """This machine's CMakeUserPresets.json: its path, and its data to edit."""
        stub = self.root / "CMakeUserPresets.json"
        if not stub.is_file():
            return stub, {"version": 8}
        try:
            data = json.loads(stub.read_text(encoding="utf-8"))
        except ValueError as e:
            die(f"{stub} isn't JSON ({e}): {by_hand} by hand")
        if not isinstance(data, dict):
            die(f"{stub} isn't a presets file: {by_hand} by hand")
        return stub, data

    def checks(self):
        out = []
        for name, (option, _) in CHECKS.items():
            value = getattr(self.args, name, None)
            if value is not None:
                out += ["-D", f"{option}={'ON' if value else 'OFF'}"]
        if getattr(self.args, "warnings", None):
            out += ["-D", f"PX_WARNINGS={self.args.warnings}"]
        return out

    def fresh(self):
        return ["--fresh"] if getattr(self.args, "fresh", False) else []

    def jobs(self):
        spec = getattr(self.args, "jobs", None) or os.environ.get("PX_JOBS") or "80%"
        if not re.fullmatch(r"[1-9]\d*%?", spec):
            die(f"-j: a count or a percent of the cores (4, 80%), got '{spec}'")
        if spec.endswith("%"):
            return str(max(1, math.ceil((os.cpu_count() or 4) * int(spec[:-1]) / 100)))
        return spec

    def configure(self, always=False):
        """Only on first use, a preset switch, --fresh or checks unless always:
        otherwise `cmake --build` re-runs CMake by itself when CMake files change."""
        preset, build_dir = self.active[:2]
        if (not always and self.preset == preset and build_dir and generated(Path(build_dir))
                and not self.checks() and not self.fresh()):
            return
        seed(self.root, self.loader, self.setting)
        banner("CONFIG")
        call(["cmake", "-S", self.root, "--preset", self.preset, *self.checks(), *self.fresh()], cwd=self.root)

    def px_dir(self):
        """px's framework dir: PX_DIR (the preset's or the environment's), else the one the last configure loaded
        (configuring first if needed: px may still have to be fetched)."""
        if self.setting("PX_DIR"):
            return Path(self.setting("PX_DIR"))
        self.configure()
        return Path(self.active[2])

    def script(self, name, *defs):
        call(["cmake", *[a for d in defs for a in ("-D", d)], "-P", self.px_dir() / "utils" / name], cwd=self.root)

    def target(self, kind):
        """`--preset <name>` for a build or test preset of the configure
        preset's name, else its build dir: a user preset (CMakeUserPresets.json,
        one per Qt or compiler) needs only a configure entry."""
        out = subprocess.run(["cmake", f"--list-presets={kind}"], cwd=self.root, capture_output=True, text=True).stdout
        if self.preset in re.findall(r'^\s+"([^"]+)"', out, re.M):
            return ["--preset", self.preset]
        preset, build_dir = self.active[:2]
        if preset != self.preset or not build_dir:
            die(f"no {kind} preset '{self.preset}', and its configure recorded no build dir in "
                ".build/active_preset: inherit px's (debug, profile, release)")
        return [build_dir] if kind == "build" else ["--test-dir", build_dir]

    def build(self, targets=(), native=()):
        """native: args for the build tool (Ninja, make), after cmake's `--`."""
        self.configure()
        banner("BUILD")
        cmd = ["cmake", "--build", *self.target("build"), "-j", self.jobs()]
        if getattr(self.args, "clean_first", False):
            cmd.append("--clean-first")
        if targets:
            cmd += ["--target", *self.resolve(targets)]
        native = [*self.keep_going(), *native]
        if native:
            cmd += ["--", *native]
        call(cmd, cwd=self.root)

    def keep_going(self):
        if not getattr(self.args, "keep_going", False):
            return []
        # A preset not inheriting px's base writes no active_preset.
        cache = Path(self.active[1]) / "CMakeCache.txt" if self.active[1] else None
        if not cache or not cache.is_file():
            die("-k: no build dir recorded in .build/active_preset: pass the build tool's own flag after `--`")
        m = re.search(r"^CMAKE_GENERATOR:INTERNAL=(.*)$", cache.read_text(errors="replace"), re.M)
        generator = m.group(1) if m else ""
        if "Ninja" in generator:
            return ["-k", "0"]
        if "Makefiles" in generator:
            return ["-k"]
        die(f"-k: not known for the {generator or 'unknown'} generator: pass its own flag after `--`")

    def target_rows(self):
        """<build>/px_targets.txt of the active preset's build dir, split, or None."""
        listed = Path(self.active[1]) / "px_targets.txt" if self.active[1] else None
        if not listed or not listed.is_file():
            return None
        return [line.split(maxsplit=3) for line in listed.read_text(encoding="utf-8").splitlines() if line.strip()]

    def resolve(self, names):
        """Names as px list shows them, as CMake targets: a lib's (util is
        myproj_util), a one-file test's without its test_ prefix (geo is
        test_geo). Others (install, a CMake target) pass as given."""
        rows = self.target_rows() or []
        known = {r[1]: r[1] for r in rows if r[0] in ("exe", "test", "legacy")}
        known.update({r[1]: r[3] if len(r) > 3 else r[1] for r in rows if r[0] == "lib"})
        tests = {r[1] for r in rows if r[0] == "test"}
        return [known.get(n) or (f"test_{n}" if f"test_{n}" in tests else n) for n in names]

    def legacy(self):
        """px_add_legacy targets, in the order to convert them in: '<name> (<kind>, <dir>)'."""
        return [f"{r[1]} ({r[2].lower().replace('_', '-')}, {r[3]})"
                for r in self.target_rows() or [] if r[0] == "legacy" and len(r) >= 4]

    def tests(self):
        """tests/<name>/ dirs, and with px_make_tests each source file in tests/."""
        tests = self.root / "tests"
        names = [d.parent.name for d in tests.glob("*/CMakeLists.txt")]
        cml = tests / "CMakeLists.txt"
        if cml.is_file() and "px_make_tests(" in cml.read_text(encoding="utf-8", errors="replace"):
            for f in tests.iterdir():
                if f.suffix in SOURCE_SUFFIXES:
                    names.append(f.stem if f.stem.startswith("test_") else f"test_{f.stem}")
        return sorted(names)

    def names(self, pattern):
        """Dirs under projects/ whose CMakeLists.txt holds pattern."""
        out = []
        for cml in sorted((self.root / "projects").glob("*/CMakeLists.txt")):
            if pattern in cml.read_text(encoding="utf-8", errors="replace"):
                out.append(cml.parent.name)
        return out


# --- Commands ---


def cmd_list(p, args, rest):
    def section(title, items):
        if items:
            print(f"{title}:\n" + "".join(f"    {i}\n" for i in items))

    rows = p.target_rows()
    if rows is not None:
        section("Executables (px run <name>)", sorted(r[1] for r in rows if r[0] == "exe"))
        section("Libraries", sorted(f"{r[1]} ({r[2].lower().replace('_', '-')})" for r in rows if r[0] == "lib"))
        section("Tests (px test <name>)", sorted(r[1] for r in rows if r[0] == "test"))
        section("Legacy, plain CMake (px_add_legacy): convert in this order",
                [f"{i}. {line}" for i, line in enumerate(p.legacy(), 1)])
    else:
        section("Executables (px run <name>)", p.names("px_make_exe("))
        section("Libraries", p.names("px_make_lib("))
        section("Tests (px test <name>)", p.tests())
        print("No target list from a configure yet: read from the CMakeLists.txt files (`px config` writes the real one)\n")
    out = subprocess.run(["cmake", "--list-presets"], cwd=p.root, capture_output=True, text=True).stdout
    presets = re.findall(r'^\s+"([^"]+)"', out, re.M)
    section("Presets (* active; --preset <name>)", [("* " if n == p.preset else "  ") + n for n in presets])
    section("Checks (e.g. px build --asan --ubsan; --no-<check> turns one off)",
            [" ".join("--" + c.replace("_", "-") for c in CHECKS), "--warnings strict|baseline"])


def cmd_config(p, args, rest):
    p.configure(always=True)


def cmd_build(p, args, rest):
    p.build(args.targets, rest)


def build_only_exe(p):
    """`px run` without a name: builds the project's only executable. The list
    is the last configure's, stale after a `px new` or a removed target: the
    build reconfigures then, so it's read again after it."""
    def exes():
        return sorted(r[1] for r in p.target_rows() or [] if r[0] == "exe")

    p.configure()
    found = exes()
    if len(found) != 1:
        p.configure(always=True)
        found = exes()
    if len(found) == 1:
        p.build(found)
        found = exes()
    if not found:
        die("no executable to run: `px new <name>` makes one")
    if len(found) > 1:
        die(f"several executables, px run <name>: {', '.join(found)}")
    return found[0]


def cmd_run(p, args, rest):
    if args.target:
        p.build([args.target])
    else:
        args.target = build_only_exe(p)
    # Path written by CMake (px_make_exe/px_make_test).
    exe_file = Path(p.active[1]) / "exe" / args.target
    if not exe_file.is_file():
        die(f"no executable found for target '{args.target}'")
    banner("RUN")
    rc = subprocess.run([exe_file.read_text(encoding="utf-8").strip(), *rest]).returncode
    # Killed by a signal (POSIX: -<signal>): the shell's 128 + <signal>.
    sys.exit(128 - rc if rc < 0 else rc)


def cmd_test(p, args, rest):
    p.configure()
    args.tests = p.resolve(args.tests)
    p.build(args.tests)
    print()
    cmd = ["ctest", *p.target("test"), *rest]
    # As px's test presets (test-base).
    if cmd[1] == "--test-dir":
        cmd[3:3] = ["--output-on-failure", "-j", p.jobs()]
    elif getattr(args, "jobs", None):
        cmd[3:3] = ["-j", p.jobs()]
    if args.tests:
        cmd += ["-R", f"^({'|'.join(args.tests)})$"]
    proc = subprocess.Popen(cmd, cwd=p.root, stdout=subprocess.PIPE, text=True, errors="replace")
    assert proc.stdout
    for line in proc.stdout:
        if not line.startswith("    Start"):
            print(line, end="", flush=True)
    sys.exit(proc.wait())


def cmd_coverage(p, args, rest):
    # Its own Debug build dir (checks apply), the active preset's left as it
    # is, the root compile_commands.json too; report in
    # .build/coverage/coverage/html/.
    build_dir = p.root / ".build/coverage"
    call(["cmake", "-S", p.root, "--preset", "debug", "-B", build_dir, "-D", "PX_ACTIVE_PRESET=",
          "-D", "PX_USE_COMPILE_COMMANDS=OFF", "-D", "PX_ENABLE_COVERAGE=ON", *p.checks(), *p.fresh()], cwd=p.root)
    call(["cmake", "--build", build_dir, "-j", p.jobs(), "--target", "coverage"], cwd=p.root)


def cmd_install(p, args, rest):
    p.build(["install"])


def cmd_package(p, args, rest):
    p.build(["package"])


def cmd_clean(p, args, rest):
    paths = []
    if not args.deps or args.all:
        paths += [".build", ".install", ".cache", "compile_commands.json"]
    if args.deps or args.all:
        paths.append(".deps")
    for rel in paths:
        path = p.root / rel
        if path.is_dir() and not path.is_symlink():
            remove_tree(path)
        elif path.exists() or path.is_symlink():
            path.unlink()


def cmd_upgrade(p, args, rest):
    current = pinned(p.loader) or die("cmake/px/px.cmake has no 'set(__px_version x.y.z)' line")
    if numbers(current) == numbers(VERSION):
        print(f"px: cmake/px/ is already px {VERSION}")
        return
    if numbers(current) > numbers(VERSION):
        die(f"cmake/px/ is px {current}, newer than this px ({VERSION}): `px self update` first")
    # Kept as it was, local edits included (never meant, but nothing stops
    # them): cmake/px_<old>.bak/, git-ignored by the template's *.bak.
    backup = p.root / f"cmake/px_{current}.bak"
    if backup.exists():
        remove_tree(backup)
    shutil.move(p.root / "cmake/px", backup)
    shutil.copytree(TEMPLATE / "cmake/px", p.root / "cmake/px")

    # The release notes after the current version, up to this one.
    log = SHIPPED / "CHANGELOG.md"
    for section in re.split(r"(?m)^(?=## )", log.read_text(encoding="utf-8") if log.is_file() else ""):
        m = re.match(r"## (\d+\.\d+\.\d+)", section)
        if m and numbers(current) < numbers(m.group(1)) <= numbers(VERSION):
            print(section.rstrip() + "\n")

    print(f"px: cmake/px/ upgraded from px {current} to {VERSION}; the old one is in "
          f"cmake/{backup.name}/ (delete it once nothing there is missed).")
    if compat(current) != compat(VERSION):
        print("px: a release that may break the project: the notes above say what to change.")
    # The project's own copies of template files: left as they are.
    differ = [f for f in (".clang-format", ".clang-tidy", ".gitignore", ".github/workflows/ci.yml", "CMakePresets.json")
              if (p.root / f).is_file() and (TEMPLATE / f).is_file()
              and (p.root / f).read_bytes() != (TEMPLATE / f).read_bytes()]
    if differ:
        print(f"px: yours, unchanged, differ from px {VERSION}'s template (compare if you like):"
              + "".join(f"\n    {f}" for f in differ))
    major_minor = ".".join(VERSION.split(".")[:2])
    print(f"px: once the project builds with it, set px_pre_project(PX_VERSION {major_minor}) in CMakeLists.txt.")


USER_PRESET = """{{
  "version": 8,
  "include": ["../../../CMakePresets.json"],
  "configurePresets": [
    {{
      "name": "{name}",
      "inherits": "debug",
      "displayName": "{name} (Debug)",
      "description": "{name}'s settings: cacheVariables (PX_DIR, CMAKE_PREFIX_PATH...), environment (CC, CXX...)",
      "cacheVariables": {{}},
      "environment": {{}}
    }}
  ],
  "buildPresets": [
    {{"name": "{name}", "configurePreset": "{name}"}}
  ],
  "testPresets": [
    {{"name": "{name}", "configurePreset": "{name}", "inherits": ["test-base"]}}
  ]
}}
"""


def cmd_user(p, args, rest):
    """A personal preset file, committed (cmake/presets/users/<name>.json),
    and this machine's CMakeUserPresets.json (ignored by git) including it:
    one's settings follow them to every clone."""
    name = args.name
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]*", name):
        die(f"a user name: letters, digits, '_', '-' or '.', got '{name}'")
    if name in ("base", "debug", "profile", "release", "test-base"):
        die(f"'{name}' is one of px's presets: name the file after you")
    rel = f"cmake/presets/users/{name}.json"
    file = p.root / rel
    if file.is_file():
        print(f"px: {rel} is there: kept")
    else:
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_text(USER_PRESET.format(name=name), encoding="utf-8")
        print(f"px: wrote {rel}: your presets (inherit px's debug, profile, release); commit it")
    stub, data = p.user_presets(f'add "{rel}" to its include list')
    include = data.setdefault("include", [])
    if rel in include:
        print("px: CMakeUserPresets.json already includes it")
    else:
        include.append(rel)
        stub.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
        print(f"px: CMakeUserPresets.json (this machine's, ignored by git) includes {rel}")
    print(f"  px build --preset {name}   (or cmake --preset {name})")


def cmd_set_remote(p, args, rest):
    git_exe = git()
    # Only the project's own repo, not a monorepo's around it.
    top = subprocess.run([git_exe, "-C", p.root, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
    if top.returncode:
        die(f"{p.root} isn't a git repo: `git init` first")
    if Path(top.stdout.strip()).resolve() != p.root:
        die(f"the project is part of the repo at {top.stdout.strip()}: set that repo's remote with git")
    has_origin = subprocess.run([git_exe, "-C", p.root, "remote", "get-url", "origin"], capture_output=True)
    call([git_exe, "-C", p.root, "remote", "set-url" if has_origin.returncode == 0 else "add", "origin", args.url])
    print(f"px: origin is {args.url}")


def cmd_format(p, args, rest):
    p.script("format.cmake", *(["CHECK=ON"] if args.check else []))


def cmd_crash(p, args, rest):
    defs = [f"NAME={args.target}"]
    if args.debug:
        defs.append("MODE=debug")
    elif args.dumps:
        defs += ["MODE=dumps", f"STATE={args.dumps}"]
    p.script("crash.cmake", *defs)


def cmd_new(p, args, rest):
    kind = ("SHARED" if args.lib else "STATIC" if args.static else "HEADER_ONLY" if args.header
            else "MODULE" if args.module else "TEST" if args.test else "EXE")
    p.script("new_target.cmake", f"NAME={args.name}", f"TYPE={kind}")


# px add: <prefix>:<org>/<repo>, the host, px_import_dependency's keyword.
HOSTS = {
    "gh": ("github.com", "GITHUB"),
    "gl": ("gitlab.com", "GITLAB"),
    "bb": ("bitbucket.org", "BITBUCKET"),
    "cb": ("codeberg.org", "CODEBERG"),
}


def dep_source(spec):
    """px add's <repo>[@<version>]: (keyword, its value, git URL, version or None)."""
    usage = ("px add <org>/<repo>[@<version>] (GitHub; gh: gl: bb: cb: before it for GitHub, GitLab, Bitbucket, "
             f"Codeberg), or a git URL; got '{spec}'")
    if spec.startswith(tuple(f"{host}/" for host, _ in HOSTS.values())):
        spec = f"https://{spec}"
    m = re.fullmatch(r"(?:(gh|gl|bb|cb):)?([\w-][\w.-]*(?:/[\w.-]+)+?)/?(?:@(.+))?", spec)
    if m:
        host, keyword = HOSTS[m[1] or "gh"]
        path, version = m[2].removesuffix(".git"), m[3]
        # GitLab has groups in groups; the others, <org>/<repo> only.
        if path.count("/") > 1 and keyword != "GITLAB":
            die(usage)
        return keyword, path, f"https://{host}/{path}.git", version
    # <scheme>://[<user>@]<host>/<path>, or git's <user>@<host>:<path>: a
    # version is what follows an @ in the path.
    m = re.fullmatch(r"(\w+://[^/]*/|[\w.-]+@[\w.-]+:)([^@]+?)/?(?:@(.+))?", spec)
    if not m:
        die(usage)
    for host, keyword in HOSTS.values():
        if m[1] == f"https://{host}/":
            return dep_source(next(p for p, h in HOSTS.items() if h[1] == keyword) + ":" + spec[len(m[1]):])
    return "REPOSITORY", m[1] + m[2], m[1] + m[2], m[3]


def tag_version(tag, repo):
    """The release a tag names, as numbers: v1.2.3, 1.2, release-1.2.3,
    <repo>-1_2_3, 2025-08-12. None for others: a pre-release (-rc1, beta), a
    variant (-docking), nightly, one number alone (v3: some repos move it)."""
    prefix = "|".join(["v", "release", "version", "ver", "rel", "r", re.escape(repo.lower())])
    m = re.fullmatch(rf"(?:(?:{prefix})[-_./]?)??v?(\d+(?:[._-]\d+)+)", tag.lower())
    if not m:
        return None
    return tuple(int(n) for n in re.findall(r"\d+", m[1]))


class Unreadable(Exception):
    """A git repo that can't be listed."""


def remote_refs(url, mirrors):
    """({tag: object}, {branch: commit}) of a git repo. mirrors: PX_DEPS_MIRROR."""
    fetch = url
    for pair in filter(None, mirrors.split(";")):
        prefix, _, mirror = pair.partition("=")
        if url.startswith(prefix):
            fetch = mirror + url[len(prefix):]
            break
    # GIT_TERMINAL_PROMPT=0: GitHub asks for a login where there's no such repo.
    run = subprocess.run([git(), "ls-remote", "--tags", "--heads", "--refs", fetch], capture_output=True, text=True,
                         env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
    if run.returncode:
        raise Unreadable(f"can't read {url} (no such repo, private, or no network):\n{run.stderr.strip()}")
    refs = [line.split("\t") for line in run.stdout.splitlines() if "\t" in line]
    return tuple({r.removeprefix(kind): commit for commit, r in refs if r.startswith(kind)}
                 for kind in ("refs/tags/", "refs/heads/"))


def dep_tag(url, repo, version, mirrors):
    """The TAG for the version asked for (11.0.2 is v11.0.2 too; a branch or
    a commit as given), or the latest release."""
    if version and re.fullmatch(r"[0-9a-f]{40}", version):
        return version
    try:
        tags, heads = map(list, remote_refs(url, mirrors))
    except Unreadable as e:
        die(str(e))
    releases = sorted((v, t) for t in tags if (v := tag_version(t, repo)))
    if not version:
        if releases:
            return releases[-1][1]
        some = f"tags: {', '.join(tags[-8:])}" if tags else f"no tags; branches: {', '.join(heads[:8])}"
        die(f"no release tag in {url}: give one, px add <repo>@<tag, branch or commit> ({some})")
    if version in tags or version in heads:
        return version
    asked = tag_version(version, repo)
    same = [t for v, t in releases if v == asked]
    if same:
        return same[-1]
    # v11: the latest 11.x first.
    start = tuple(map(int, re.findall(r"\d+", version))) if re.fullmatch(r"v?\d+(\.\d+)*", version) else None
    near = [t for v, t in reversed(releases) if start and v[:len(start)] == start][:3]
    near = near or difflib.get_close_matches(version, [t for _, t in reversed(releases)] + heads, n=5)
    die(f"no tag or branch '{version}' in {url}" + (f": did you mean {', '.join(near)}?" if near else
        f" (latest release: {releases[-1][1]})" if releases else "") +
        (" A commit goes in full, 40 digits." if re.fullmatch(r"[0-9a-f]{7,39}", version) else ""))


def cmake_calls(text):
    """The commands of a CMake file: (name, args, open, close, nested). args:
    (text, start, end) each, quotes and comments seen as CMake sees them; open
    and close: just after its "(" and at its ")"; nested: in an if(),
    foreach(), function()..."""
    calls, blocks, depth, args, name, start, last = [], 0, 0, [], "", 0, ("", 0)
    for m in CMAKE_TOKEN.finditer(text):
        token = m[0]
        if token.startswith("#"):
            continue
        if token == "(":
            depth += 1
            if depth == 1:
                name, args, start = last[0].lower(), [], m.end()
                continue
        elif token == ")":
            depth -= 1
            if depth == 0:
                if name.startswith("end"):
                    blocks -= 1
                calls.append((name, args, start, m.start(), blocks > 0))
                if name in ("if", "foreach", "while", "function", "macro", "block"):
                    blocks += 1
                continue
        if depth:
            args.append((token, m.start(), m.end()))
        else:
            last = (token, m.start())
    return calls


# A comment (#[[ ]] too), [[ ]], a quoted string, a parenthesis, or a word.
CMAKE_TOKEN = re.compile(r'#\[(=*)\[.*?\]\1\]|#[^\n]*|\[(=*)\[.*?\]\2\]|[()]|(?:[^\s()#"\\]|\\.|"(?:[^"\\]|\\.)*")+', re.S)
# What ends a DEPS list in a px_make_* call (framework/utils/scaffolding.cmake).
PX_KEYWORDS = {"DEPS", "PRIVATE_DEPS", "EXCLUDE", "LTO", "PCH", "NO_INSTALL", "INSTALL", "GUI", "LEGACY_INCLUDES",
               "VERSION", "DUPLICATE_OK", "INTERNALS_OF"}


def dep_lists(args):
    """{"DEPS": [...], "PRIVATE_DEPS": [...]} of a px_make_* call: the
    keyword's own arg first, then its values'; only the ones given."""
    out, into = {}, None
    for arg in args:
        if arg[0] in PX_KEYWORDS:
            into = out.setdefault(arg[0], []) if arg[0] in ("DEPS", "PRIVATE_DEPS") else None
        if into is not None:
            into.append(arg)
    return out


def unquoted(arg):
    return arg[0].strip('"')


def drop_arg(text, start, end):
    """text without the arg there: its whole line if alone in it."""
    line = text.rfind("\n", 0, start) + 1
    rest = re.compile(r"[ \t]*(?:#[^\n]*)?(\n|\Z)").match(text, end)
    if not text[line:start].strip():
        if rest:
            return text[:line] + text[rest.end():]
        # `)` or more args after it: up to the line before, unless a comment
        # ends that one and would take them in.
        before = text[text.rfind("\n", 0, max(line - 1, 0)) + 1:line]
        if "#" in before:
            return text[:start] + text[end:].lstrip(" \t")
    return text[:start].rstrip() + text[end:] if text[:start].rstrip()[-1:] != "(" else (
        text[:start] + text[end:].lstrip(" \t"))


def put_arg(text, after, value):
    """text with value after the arg that ends there, on a line of its own if
    that one is on its own."""
    line = text.rfind("\n", 0, after) + 1
    indent = re.match(r"[ \t]*", text[line:])[0]
    rest = re.compile(r"[ \t]*(?:#[^\n]*)?(?=\n)").match(text, after)
    if len(text[line:after].split()) == 1 and "(" not in text[line:after]:
        at = rest.end() if rest else after
        return text[:at] + "\n" + indent + value + text[at:]
    return text[:after] + " " + value + text[after:]


class Target:
    """A px_make_* call that links deps: `name` as px list shows it, `kind`
    (EXE, SHARED, STATIC, HEADER_ONLY, MODULE, TEST, TESTS) and `why` px can't
    edit it, if so."""
    def __init__(self, root, file, name, kind, line):
        self.root, self.file, self.name, self.kind, self.line = root, file, name, kind, line
        self.why = ""

    @property
    def where(self):
        return f"{self.file.relative_to(self.root).as_posix()}:{self.line}"

    @property
    def label(self):
        return {"EXE": "executable", "TEST": "test", "TESTS": "each one-file test"}.get(
            self.kind, self.kind.lower().replace("_", "-") + " library")

    def call(self, text):
        for name, args, start, end, _ in cmake_calls(text):
            if target_of(name, args) == (self.name, self.kind):
                return args, start, end
        raise LookupError(self.name)

    def linked(self, dep):
        """The keyword dep is listed under, or ""."""
        lists = dep_lists(self.call(read_text(self.file))[0])
        return next((k for k, args in lists.items() if dep in [unquoted(a) for a in args[1:]]), "")

    @property
    def variable(self):
        """Its DEPS hold a variable: what's in it, px can't tell."""
        lists = dep_lists(self.call(read_text(self.file))[0])
        return any("${" in a[0] for args in lists.values() for a in args)

    def keyword(self, private):
        # The others' callers link nothing through them: DEPS only.
        return "PRIVATE_DEPS" if private and self.kind in ("SHARED", "STATIC") else "DEPS"

    def edited(self, text, dep, keyword):
        """text with dep under keyword, or under none ("")."""
        while True:
            args, start, end = self.call(text)
            lists = dep_lists(args)
            old = next((a for k, values in lists.items() if k != keyword for a in values[1:] if unquoted(a) == dep), None)
            if not old:
                break
            values = next(v for v in lists.values() if old in v)
            # The last one takes its keyword along.
            text = drop_arg(text, *old[1:])
            if len(values) == 2:
                text = drop_arg(text, *values[0][1:])
        if not keyword or dep in [unquoted(a) for a in lists.get(keyword, [])]:
            return text
        if keyword in lists:
            return put_arg(text, lists[keyword][-1][2], dep)
        for word, at, _ in args:
            # A keyword per line: one more.
            indent = text[text.rfind("\n", 0, at) + 1:at]
            if word in PX_KEYWORDS and not indent.strip():
                rest = re.compile(r"[ \t]*(?:#[^\n]*)?(?=\n)").match(text, args[-1][2])
                at = rest.end() if rest else args[-1][2]
                return text[:at] + f"\n{indent}{keyword} {dep}" + text[at:]
        if args:
            return put_arg(text, args[-1][2], f"{keyword} {dep}")
        return text[:start] + f"{keyword} {dep}" + text[start:]


def target_of(command, args):
    """(name, kind) of the target a call makes, or None."""
    words = [a[0].strip('"') for a in args]
    if command == "px_make_tests":
        return "tests", "TESTS"
    if command in ("px_make_exe", "px_make_test") and words:
        return words[0], "EXE" if command == "px_make_exe" else "TEST"
    if command == "px_make_lib" and len(words) > 1:
        return words[0], words[1]
    return None


def read_text(file):
    return file.read_bytes().decode("utf-8-sig").replace("\r\n", "\n")


def write_text(file, text):
    was = file.read_bytes()
    data = (text.replace("\n", "\r\n") if b"\r\n" in was else text).encode("utf-8")
    file.write_bytes((b"\xef\xbb\xbf" if was.startswith(b"\xef\xbb\xbf") else b"") + data)


def link_targets(root):
    """The targets under projects/ and tests/, as their CMakeLists.txt say."""
    out = {}
    for top in ("projects", "tests"):
        for file in sorted((root / top).rglob("CMakeLists.txt")):
            text = read_text(file)
            for command, args, start, _, nested in cmake_calls(text):
                made = target_of(command, args)
                if not made or "$" in "".join(made):
                    continue
                target = Target(root, file, *made, text.count("\n", 0, start) + 1)
                if nested:
                    target.why = "it's in an if(), a loop or a function"
                elif made[0] in out:
                    target.why = f"it's also made in {out[made[0]].where}"
                elif not dep_lists(args) and any(a[0].startswith("${") for a in args):
                    target.why = "its args come from a variable"
                out[made[0]] = target
    return out


def link_deps(root, targets):
    """What a target can list in DEPS: cmake/deps.cmake's names, then the
    project's own libs."""
    deps = root / "cmake/deps.cmake"
    names = [n for n in map(declares, cmake_calls(read_text(deps) if deps.is_file() else "")) if n]
    project = next((args[0][0] for command, args, *_ in cmake_calls(read_text(root / "CMakeLists.txt"))
                    if command == "project" and args), "")
    own = [f"{project}::{t.name}" for t in targets.values() if t.kind in ("SHARED", "STATIC", "HEADER_ONLY")]
    return list(dict.fromkeys(n for n in names if "$" not in n)), own


def named(asked, names, what):
    """The one of names asked for: exact, its part after ::, either in another
    case or with -/_ swapped, or its part before :: (CURL for CURL::libcurl).
    A close one is asked about."""
    def key(name):
        return name.lower().replace("-", "_")

    for same in (lambda n: asked == n, lambda n: asked == n.split("::")[-1],
                 lambda n: key(asked) in (key(n), key(n.split("::")[-1])),
                 lambda n: key(asked) == key(n.split("::")[0])):
        matches = [n for n in names if same(n)]
        if len(matches) > 1:
            if not terminal():
                die(f"several match '{asked}': {', '.join(matches)}")
            return matches[select(f"Several match '{asked}'. Which one?", matches)]
        if matches:
            return matches[0]
    by_key = {k: n for n in reversed(names) for k in (key(n.split("::")[-1]), key(n))}
    near = difflib.get_close_matches(key(asked), by_key, n=1, cutoff=0.75)
    if near and terminal() and yes(f"No {what} '{asked}'. Did you mean {by_key[near[0]]}?"):
        return by_key[near[0]]
    hint = f"did you mean {by_key[near[0]]}?" if near else f"there are: {', '.join(names)}" if names else "there are none"
    die(f"no {what} '{asked}': {hint}")


def terminal():
    return sys.stdin.isatty() and sys.stdout.isatty()


def yes(question, default=True):
    answer = input(f"px: {question} {'[Y/n]' if default else '[y/N]'} ").strip().lower()
    return answer in ("y", "yes") if answer else default


def keys():
    """Keys as they're pressed: up, down, space, enter, escape, or the
    character. Ctrl+C raises KeyboardInterrupt."""
    if sys.platform == "win32":
        import msvcrt
        while True:
            c = msvcrt.getwch()
            if c == "\x03":
                raise KeyboardInterrupt
            if c in ("\x00", "\xe0"):
                yield {"H": "up", "P": "down"}.get(msvcrt.getwch(), "")
            else:
                yield {"\r": "enter", " ": "space", "\x1b": "escape"}.get(c, c)
    else:
        while True:
            data = os.read(sys.stdin.fileno(), 64).decode("utf-8", "replace")
            if not data:
                raise EOFError
            for c in re.findall(r"\x1b[\[O][0-9;]*[A-Za-z~]|.", data, re.S):
                yield {"\x1b[A": "up", "\x1bOA": "up", "\x1b[B": "down", "\x1bOB": "down", "\r": "enter", "\n": "enter",
                       " ": "space", "\x1b": "escape"}.get(c, c)


def select(question, rows, marked=None):
    """The index of the row chosen with the arrows and Enter; given `marked`
    (indexes), the set left marked, Space changing one."""
    many = marked is not None
    chosen = set(marked or ())
    if os.environ.get("TERM") == "dumb":  # no cursor to move
        print(f"px: {question}")
        while True:
            for i, row in enumerate(rows):
                print(f"  {i + 1}. {('[x] ' if i in chosen else '[ ] ') if many else ''}{row}")
            answer = input("Numbers to mark or unmark, Enter to accept> " if many else "Number> ").split()
            if many and not answer:
                return chosen
            if not all(a.isdigit() and 1 <= int(a) <= len(rows) for a in answer) or not (many or len(answer) == 1):
                print(f"px: 1 to {len(rows)}" + (", several with spaces between" if many else ""))
            elif many:
                chosen ^= {int(a) - 1 for a in answer}
            else:
                return int(answer[0]) - 1

    if sys.platform == "win32":
        os.system("")  # turns on the console's escape sequences
        saved = None
    else:
        import termios
        import tty
        saved = termios.tcgetattr(sys.stdin)
        tty.setcbreak(sys.stdin)
    at = top = 0
    drawn = 0
    size = shutil.get_terminal_size()
    height = max(3, min(len(rows), size.lines - 3))
    try:
        print(f"px: {question} ({'Space marks, ' if many else ''}Enter)\x1b[?25l", flush=True)
        pressed = keys()
        while True:
            top = min(max(top, at - height + 1), at)
            lines = []
            for i in range(top, min(top + height, len(rows))):
                line = f"{'>' if i == at else ' '} {('[x] ' if i in chosen else '[ ] ') if many else ''}{rows[i]}"
                line = line[:size.columns - 1]
                lines.append(f"\x1b[1m{line}\x1b[0m" if i == at else line)
            print((f"\x1b[{drawn}A" if drawn else "") + "".join(f"\x1b[2K{line}\n" for line in lines), end="", flush=True)
            drawn = len(lines)
            key = next(pressed)
            if key in ("up", "k"):
                at = (at - 1) % len(rows)
            elif key in ("down", "j"):
                at = (at + 1) % len(rows)
            elif key == "space" and many:
                chosen ^= {at}
            elif key == "enter":
                return chosen if many else at
            elif key == "escape":
                raise KeyboardInterrupt
    finally:
        print("\x1b[?25h", end="", flush=True)
        if saved:
            termios.tcsetattr(sys.stdin, termios.TCSADRAIN, saved)


def quiet_configure(p, **env):
    """Not the project's configure log: the user asked for something else."""
    return subprocess.run(["cmake", "-S", str(p.root), "--preset", p.preset], cwd=p.root, env={**os.environ, **env},
                          stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                          errors="replace")


def configure_error(run):
    """The error, not the configure log before it."""
    return run.stdout[max(run.stdout.find("CMake Error"), 0):].strip()


def export_hint(p, run, tried=None):
    """What to do about the usual failure of a lib that's installed: a dep
    whose install rules are off inside another project. tried: the options
    that didn't turn them on, if already looked for."""
    text = " ".join(run.stdout.split())
    clash = re.search(r'cannot create (?:ALIAS|imported) target "([^"]+)" because another target with the same name', text)
    if clash:
        deps = p.root / "cmake/deps.cmake"
        source = read_text(deps) if deps.is_file() else ""
        line = next((source.count("\n", 0, c[2]) + 1 for c in cmake_calls(source)
                     if (declares(c) or "").split("::")[0] == clash[1].split("::")[0]), None)
        return (f"\npx: two dependencies bring {clash[1]}" + (f", one declared in cmake/deps.cmake:{line}" if line else "")
                + ". Keep one: px remove <dependency>")
    missing = missing_packages(run)
    if missing:
        return f"\npx: packages it needs aren't installed: {', '.join(missing)}. Install them, with their development files"
    if "not in any export set" not in text:
        return ""
    # The one named as the dep: fmt's FMT_INSTALL, zlib's ZLIB_INSTALL.
    dep = re.search(r'includes target "([^"]*)" which requires target "([^"]*)"', text)
    options = install_options(p, "_".join(dep.groups()) if dep else "")
    option = next((o for o, near in options if near), options[0][0] if len(options) == 1 else "<name>_INSTALL=ON")
    failed = f", and no option of it turned them on (tried {', '.join(tried)})" if tried else ""
    turn_on = "" if tried else f"  turn them on in cmake/deps.cmake, with its own option: OPTIONS {option}\n"
    return (f"\npx: an installed library needs the install rules of what it uses, off in this dependency{failed}. Any of:\n"
            f"{turn_on}"
            "  in a SHARED library, PRIVATE_DEPS: px link <dependency> <library> --private\n"
            "  in an app that shares no library: px_setup_export(NO_PACKAGE)\n"
            "(px docs install)")


def missing_packages(run):
    """The packages find_package(REQUIRED) stopped at."""
    names = []
    for block in re.findall(r"CMake Error at .*?(?=Call Stack|\nCMake |\Z)", run.stdout, re.S):
        block = " ".join(block.split())
        if "unsuitable version" not in block:
            names += re.findall(r'Could NOT find ([\w.+-]+)|Could not find a package configuration file provided by "([^"]+)"', block)
    return list(dict.fromkeys(a or b for a, b in names))


def install_options(p, dep):
    """[(<NAME>=<value>, whether it's named as dep)]: what may turn a
    dependency's install rules on, by the cache: its INSTALL options that are
    off, or on with a name that says no (DISABLE_...). Those named as it first."""
    cache = Path(p.active[1] or p.root / ".build" / p.preset) / "CMakeCache.txt"
    text = cache.read_text(encoding="utf-8", errors="replace") if cache.is_file() else ""
    out = []
    # STRING: one its OPTIONS set.
    for name, value in re.findall(r"^(\w*INSTALL\w*):(?:BOOL|STRING)=(ON|OFF|TRUE|FALSE|YES|NO|Y|N|1|0)$", text, re.M | re.I):
        words = set(name.upper().split("_"))
        negative = bool(words & {"DISABLE", "NO", "NOT", "SKIP", "WITHOUT"})
        if words & {"CMAKE", "PX", "CPACK"} or (value.upper() in ("ON", "TRUE", "YES", "1", "Y")) != negative:
            continue
        key = "_".join(w for w in name.lower().split("_") if w not in ("enable", "build", "install"))
        near = bool(key) and key in dep.lower().replace("-", "_")
        out.append((f"{name}={'OFF' if negative else 'ON'}", near))
    return sorted(out, key=lambda o: not o[1])


def die_configure(p, run, what):
    print(configure_error(run) + export_hint(p, run), flush=True)  # before die's, on stderr
    die(what)


@contextlib.contextmanager
def undone_if_killed():
    """A closed terminal or a kill ends px as Ctrl+C does, through the
    finally that puts the files back."""
    def end(number, _frame):
        sys.exit(128 + number)
    # Not one ignored already: nohup's.
    names = [n for n in ("SIGTERM", "SIGHUP", "SIGBREAK")
             if hasattr(signal, n) and signal.getsignal(getattr(signal, n)) != signal.SIG_IGN]
    before = {n: signal.signal(getattr(signal, n), end) for n in names}
    try:
        yield
    finally:
        for n, handler in before.items():
            signal.signal(getattr(signal, n), handler)


def choose_links(dep, targets, private=False):
    """Asks which targets use dep: {target: keyword, "" to remove it}."""
    editable = editable_of(targets)
    if not editable:
        return {}
    linked = [t.linked(dep) for t in editable]
    chosen = select(f"Who uses {dep}?", target_rows(editable), [i for i, k in enumerate(linked) if k])
    changes = {}
    for i, t in enumerate(editable):
        if linked[i] and i not in chosen:
            changes[t] = ""
        elif i in chosen and not linked[i]:
            keyword = t.keyword(True)
            if keyword == "PRIVATE_DEPS" and not private:
                keyword = ("DEPS", "PRIVATE_DEPS")[select(f"Where does {t.name} use it?", [
                    "In its public headers too (DEPS)", "Only in its .cpp files (PRIVATE_DEPS)"])]
            changes[t] = keyword
    return changes


def editable_of(targets):
    """The ones px can edit; the others said."""
    for t in targets:
        if t.why:
            print(f"px: {t.name} isn't listed, {t.why}: edit {t.where} by hand")
    return [t for t in targets if not t.why]


def target_rows(targets):
    width = max((len(t.name) for t in targets), default=0)
    return [f"{t.name:{width}}  {t.label}" for t in targets]


def dep_rows(names, own, targets):
    width = max(map(len, names))
    rows = []
    for name in names:
        users = [t.name for t in targets.values() if t.linked(name)]
        rows.append(f"{name:{width}}  {'used by ' + ', '.join(users) if users else 'not used'}"
                    + ("  (this project's)" if name in own else ""))
    return rows


def show_choices(title, rows, *commands):
    """What a menu would ask, where nobody can answer (CI, a pipe): the
    choices, and the commands to give them in. Not a success: nothing's done."""
    print("\n".join([title, *(f"  {row}" for row in rows), "", *commands]), flush=True)
    sys.exit(1)


def try_edits(p, edits):
    """Writes {file: text} and configures: the run. If that fails, the files
    are put back."""
    before = {f: f.read_bytes() for f in edits}
    lock = p.root / "cmake/deps.lock"
    if lock.is_file():  # configure rewrites it
        before[lock] = lock.read_bytes()
    done = False
    with undone_if_killed():
        try:
            for f, text in edits.items():
                write_text(f, text)
            run = quiet_configure(p)
            done = run.returncode == 0
            return run
        finally:
            if not done:
                for f, was in before.items():
                    f.write_bytes(was)


def apply_edits(p, edits):
    """try_edits, ending px if the project no longer configures. False if
    there was nothing to change."""
    edits = {f: text for f, text in edits.items() if text != read_text(f)}
    if not edits:
        print("px: nothing to change")
        return False
    seed(p.root, p.loader, p.setting)
    print("px: checking that the project configures", flush=True)
    run = try_edits(p, edits)
    tried = []
    if run.returncode and with_install_rules(p, edits, run, tried):
        return True
    if run.returncode:
        error = configure_error(run) + export_hint(p, run, tried or None)
        was = quiet_configure(p)
        if was.returncode:
            die_configure(p, was, "the project doesn't configure as it is (above): nothing changed")
        print(error, flush=True)  # before die's, on stderr
        die("the project doesn't configure like that (above); its files are as they were")
    return True


# What ends an OPTIONS list in px_import_dependency (framework/utils/importer.cmake).
IMPORT_KEYWORDS = {"DUPLICATE_OK", "REPOSITORY", "GITHUB", "GITLAB", "BITBUCKET", "CODEBERG", "TAG", "INCLUDE_DIR",
                   "BUILD_TYPE", "PACKAGE", "OPTIONS", "DEFINES", "COMPILERS", "PATCH", "SUBMODULES", "INSTALL_HEADERS"}


def with_option(text, name, option):
    """deps.cmake with an option (<NAME>=<value>) in the OPTIONS of the import
    that configures name's repo, its first one."""
    calls = [c for c in cmake_calls(text) if c[0] == "px_import_dependency" and c[1]]
    url = next(import_args(c)[1] for c in calls if declares(c) == name)
    call = next(c for c in calls if declares(c) == name or (url and same_repo(import_args(c)[1], url)))
    args = call[1]
    words = [a[0] for a in args]
    if "OPTIONS" in words:
        last = words.index("OPTIONS")
        while last + 1 < len(words) and words[last + 1] not in IMPORT_KEYWORDS:
            last += 1
            if words[last].strip('"').split("=")[0] == option.split("=")[0]:
                return text[:args[last][1]] + option + text[args[last][2]:]
        return text[:args[last][2]] + " " + option + text[args[last][2]:]
    row = re.search(r"(\r?\n[ \t]*)TAG([ \t]+)", text[call[2]:call[3]])
    line = f"{row[1]}OPTIONS{' ' * max(1, len(row[2]) - 4)}" if row else " OPTIONS "
    # After a comment on the last line.
    at = args[-1][2]
    at = re.compile(r"(?:[ \t]*#[^\r\n]*)?").match(text, at).end() if row else at
    return text[:at] + line + option + text[at:]


def with_install_rules(p, edits, run, tried):
    """When edits fail because an installed library uses a dependency whose
    install rules are off: finds the option of it that turns them on, by
    configuring with it, and adds it to deps.cmake once told to (without a
    terminal, says so). True if the edits are in place; else what it tried is in
    tried."""
    deps = p.root / "cmake/deps.cmake"
    text = edits.get(deps) or (read_text(deps) if deps.is_file() else "")

    def off(run):
        """The dependency CMake stops at, as deps.cmake declares it."""
        found = re.search(r'includes target "([^"]+)" which requires target "[^"]+" that is not in any export set',
                          " ".join(run.stdout.split()))
        return next((declares(c) for c in cmake_calls(text) if found and c[0] == "px_import_dependency"
                     and found[1] == "__px_dep_" + (declares(c) or "").replace("::", "_")), None)

    before = {f: f.read_bytes() for f in {*edits, deps, p.root / "cmake/deps.lock"} if f.is_file()}
    added = {}
    accepted = False
    with undone_if_killed():
        try:
            while run.returncode:
                dep = off(run)
                if not dep or dep in added:
                    return False
                print(f"px: an installed library needs {dep}'s install rules, which are off: looking for its option", flush=True)
                tried.clear()
                for option, _ in install_options(p, dep)[:6]:
                    tried.append(option)
                    new = with_option(text, dep, option)
                    trial = try_edits(p, {**edits, deps: new})
                    if not trial.returncode or off(trial) not in (None, dep):
                        added[dep], text, run = option, new, trial
                        break
                else:
                    return False
            what = ", ".join(f"OPTIONS {option} to {dep}" for dep, option in added.items())
            try:
                accepted = not terminal() or yes(f"It configures with {what}. Add it in cmake/deps.cmake?")
            except EOFError:
                pass
            if not accepted:
                die("nothing changed. In a SHARED library whose headers don't include it, it isn't needed with "
                    "PRIVATE_DEPS: px link <dependency> <library> --private")
            print(f"Added {what} in cmake/deps.cmake")
            return True
        finally:
            if not accepted:
                for f, was in before.items():
                    if f.read_bytes() != was:
                        f.write_bytes(was)


def link_edits(dep, changes):
    """{file: text} with each target's dep under its keyword, or removed ("")."""
    edits = {}
    for t, keyword in changes.items():
        edits[t.file] = t.edited(edits.get(t.file) or read_text(t.file), dep, keyword)
    return edits


def apply_links(p, dep, changes):
    if apply_edits(p, link_edits(dep, changes)):
        for t, keyword in changes.items():
            print(f"{t.name}: {keyword + ' ' + dep if keyword else dep + ' removed'}  ({t.where})")


def mentions(root, dep, edits=None):
    """Where the project's CMake files name dep (<file>:<line>), but its
    declaration: a target_link_libraries() by hand, a call px doesn't edit.
    edits: {file: text}, in place of what's on disk."""
    word = re.compile(rf"(?<![\w:.+-]){re.escape(dep)}(?![\w:.+-])")
    files = [root / "CMakeLists.txt", *sorted((root / "cmake").glob("*.cmake")),
             *(f for top in ("projects", "tests") for f in sorted((root / top).rglob("CMakeLists.txt")))]
    out = []
    for file in files:
        if file == root / "cmake/deps.cmake" or not file.is_file():
            continue
        text = (edits or {}).get(file) or read_text(file)
        out += [f"{file.relative_to(root).as_posix()}:" + str(text.count("\n", 0, at) + 1)
                for _, args, *_ in cmake_calls(text) for value, at, _ in args if word.search(value)]
    return out


def undeclared(root, dep):
    """cmake/deps.cmake without dep: its call, and the comment right above."""
    file = root / "cmake/deps.cmake"
    text = read_text(file)
    while True:
        call = next((c for c in cmake_calls(text) if declares(c) == dep), None)
        if not call:
            return text
        _, _, start, end, nested = call
        start = re.search(r"\w+\s*\(\Z", text[:start]).start()
        if nested:
            die(f"{dep} is declared in an if(), a loop or a function: remove it by hand, "
                f"cmake/deps.cmake:{text.count(chr(10), 0, start) + 1}")
        start = text.rfind("\n", 0, start) + 1
        end = re.compile(r"\)[^\n]*\n?").match(text, end).end()
        above = re.search(r"(?:^[ \t]*#[^\n]*\n)+\Z", text[:start], re.M)
        # The file's own header stays.
        if above and above.start() > 0:
            start = above.start()
        head, tail = text[:start], text[end:]
        # The blank line that set it apart.
        if head.endswith("\n\n") and (not tail or tail.startswith("\n")):
            head = head[:-1]
        text = head + tail


def declares(call):
    """The dependency a cmake/deps.cmake call declares, or None."""
    command, args, *_ = call
    if command in ("px_import_dependency", "px_find_dependency", "px_import_prebuilt") and args:
        return args[0][0].strip('"')
    return None


def unused(p, dep, menu):
    """After a target stopped using dep: with no user left, offers to remove
    its declaration, or says how when the targets were given, not chosen."""
    if mentions(p.root, dep):
        return
    if menu and yes(f"Nobody uses {dep} now. Remove it from cmake/deps.cmake too?", False):
        if apply_edits(p, {p.root / "cmake/deps.cmake": undeclared(p.root, dep)}):
            print(f"Removed {dep} from cmake/deps.cmake")
    else:
        print(f"Nobody uses {dep} now: `px remove {dep}` removes it from cmake/deps.cmake")


def cmd_link(p, args, rest):
    """px link and px unlink: dep in or out of targets' DEPS, both asked for
    when not given."""
    add = args.command == "link"
    targets = link_targets(p.root)
    deps, own = link_deps(p.root, targets)
    names = [*deps, *own]
    usage = "px link <dependency> <target>...", "px unlink <dependency> <target>..."
    if not names:
        die("no dependency to link: `px add <org>/<repo>` declares one, `px new <name> --lib` makes a library")
    if not targets:
        die("no target to link it to: `px new <name>` makes one")

    if args.dep:
        dep = named(args.dep, names, "dependency")
    else:
        if not add:
            names = [n for n in names if any(t.linked(n) for t in targets.values())]
            if not names:
                die("no target uses a dependency")
        rows = dep_rows(names, own, targets)
        if not terminal():
            show_choices("Dependencies:", rows, *usage)
        dep = names[select("Which dependency?", rows)]
    itself = dep.split("::")[-1] if dep in own else None
    others = [t for t in targets.values() if t.name != itself]
    users = [t for t in others if t.linked(dep)]
    if not others:
        die(f"no other target to link {dep} to")

    if args.targets:
        changes = {}
        for asked in args.targets:
            t = targets[named(asked, [t.name for t in others], "target")]
            keyword = t.keyword(args.private) if add else ""
            if t.why:
                die(f"{t.name}: {t.why}, edit {t.where} by hand: {keyword or 'remove'} {dep}")
            if not add and not t.linked(dep):
                if t.variable:
                    die(f"{t.name}: its DEPS hold a variable, edit {t.where} by hand: remove {dep}")
                print(f"{t.name} doesn't use {dep}")
                continue
            changes[t] = keyword
        if not changes:
            return
    elif not terminal():
        rows = [row + ("  (uses it)" if t in users else "") for t, row in zip(others, target_rows(others))]
        show_choices(f"{dep} can be used by:", rows, *(u.replace("<dependency>", dep) for u in usage))
    elif add:
        changes = choose_links(dep, others, args.private)
    else:
        users = editable_of(users)
        if not users:
            die(f"no target to remove {dep} from")
        chosen = select(f"Who stops using {dep}?", target_rows(users), [])
        changes = {t: "" for i, t in enumerate(users) if i in chosen}
    removed = any(not keyword and t in users for t, keyword in changes.items())
    apply_links(p, dep, changes)
    if removed and dep in deps:
        unused(p, dep, menu=not args.targets)


def cmd_remove(p, args, rest):
    targets = link_targets(p.root)
    deps, own = link_deps(p.root, targets)
    if not deps:
        die("no dependency in cmake/deps.cmake")
    if args.dep:
        mine = next((n for n in own if args.dep in (n, n.split("::")[-1])), None)
        if mine and args.dep not in [n for d in deps for n in (d, d.split("::")[-1])]:
            die(f"{mine} is a library of this project, not a dependency: `px unlink {mine}` takes it out of a target")
        dep = named(args.dep, deps, "dependency")
    else:
        rows = dep_rows(deps, own, targets)
        if not terminal():
            show_choices("Dependencies:", rows, "px remove <dependency>")
        dep = deps[select("Which dependency?", rows)]
    users = [t for t in targets.values() if t.linked(dep)]
    edits = link_edits(dep, {t: "" for t in users if not t.why})
    left = mentions(p.root, dep, edits)
    if left:
        die(f"{dep} is also used where px doesn't edit, remove it there first: {', '.join(left)}")
    edits[p.root / "cmake/deps.cmake"] = undeclared(p.root, dep)
    names = ", ".join(t.name for t in users)
    question = (f"{dep} is used by {names}. Remove it from them and from cmake/deps.cmake?" if users
                else f"Remove {dep} from cmake/deps.cmake?")
    if terminal() and not yes(question, False):
        print("px: nothing changed")
        return
    if apply_edits(p, edits):
        print(f"Removed {dep} from cmake/deps.cmake" + (f" and from {names}: their code may still include it" if users else ""))


def choose_target(found, aliases, repo, asked, how="--target with one of"):
    """The dep's target to import: the one asked for (--target), the one named
    as the repo, the only one, else a question. A misspelt --target: what
    differs only in case or -/_ is taken, a close one is asked about, as a
    wrong library would build and fail later. aliases: other names of the same
    targets, taken when asked for, left out of the question."""
    def key(name):
        return name.lower().replace("-", "_")

    if asked:
        for same in (lambda t: asked in (t, t.split("::")[-1]), lambda t: key(asked) in (key(t), key(t.split("::")[-1]))):
            matches = [t for t in [*found, *aliases] if same(t)]
            if matches:
                return matches[0]
        by_name = {n: t for t in reversed([*found, *aliases]) for n in (key(t.split("::")[-1]), key(t))}
        near = difflib.get_close_matches(key(asked), by_name, n=1, cutoff=0.75)
        if near and terminal() and yes(f"{repo} has no {asked}. Did you mean {by_name[near[0]]}?"):
            return by_name[near[0]]
        question = f"{repo} has no {asked}"
        if near and not terminal():
            question += f" (did you mean {by_name[near[0]]}?)"
    else:
        plain = key(repo)
        if f"{plain}::{plain}" in map(key, found):
            return next(t for t in found if key(t) == f"{plain}::{plain}")
        if len(found) == 1:
            return found[0]
        question = f"{repo} has several libraries"
    if not terminal():
        die(f"{question}: {how}\n" + "\n".join(f"  {t}" for t in found))
    return found[select(f"{question}. Which one?", found)]


def probe_packages(p, specs, every):
    """What find_package gets for each spec, in the project's preset
    (importer.cmake, __px_probe_system): [{key: [values]}], and the names of
    the packages it knows."""
    out = p.root / ".build/px_add.txt"
    out.parent.mkdir(exist_ok=True)
    out.unlink(missing_ok=True)
    seed(p.root, p.loader, p.setting)
    try:
        run = quiet_configure(p, __PX_PROBE_SYSTEM=";".join(specs), __PX_PROBE_ALL="1" if every else "",
                              __PX_PROBE_OUT=out.as_posix())
        if not out.is_file():
            die_configure(p, run, "the project doesn't configure as it is (above): nothing changed")
        rows = [line.partition(" ")[::2] for line in out.read_text(encoding="utf-8").splitlines()]
    finally:
        out.unlink(missing_ok=True)
    packages, known, any_case = [], [], set()
    for key, value in rows:
        if key == "package":
            packages.append({})
        elif key in ("known", "any_case"):
            known.append(value)
            if key == "any_case":
                any_case.add(value.lower())
            continue
        packages[-1].setdefault(key, []).append(value)
    # Windows and macOS find it in another case, which Linux wouldn't.
    for spec, info in zip(specs, packages):
        name = re.split("::|@", spec)[0]
        if name not in known and name.lower() not in any_case and any(name.lower() == k.lower() for k in known):
            info.pop("found", None)
            info.pop("other", None)
            info.pop("refused", None)
    return packages, sorted(set(known))


def system_block(spec, info, known, asked, every):
    """(name, its component if named otherwise, the px_find_dependency call)
    for a package asked for. every: choose among all it defines."""
    package, _, version = spec.partition("@")
    package, _, target = package.partition("::")
    if "found" not in info:
        if "other" in info:
            die(f"{package} {version} or newer isn't installed: there is {info['other'][0]}")
        if "refused" in info:
            where, _, why = info["refused"][0].partition(": ")
            die(f"{package} is installed ({where}), but can't be used so" + (f": {why}" if why else
                f". If it needs a component, name it: px add --system {package}::<component>"))
        same = [k for k in known if k.lower() == package.lower() and k != package]
        near = same or difflib.get_close_matches(package.lower(), [k.lower() for k in known], n=1, cutoff=0.75)
        near = next((k for k in known if near and k.lower() == near[0].lower() and k != package), "")
        part = f" with {target}" if target and package in known else ""
        die(f"CMake finds no package {package}{part}" + (f": did you mean {near}?" if near else
            ": is it installed, with its development files? From vcpkg or Conan, the preset needs their toolchain file "
            '(px docs dependencies, "vcpkg and Conan")'))
    # Not those of the packages it uses, if it has its own; <ns>::<name> first,
    # and those with nothing in them here only by name.
    targets = info.get("target", [])
    own = [t for t in targets if package.lower() in t.lower().split("::")]
    if not own:
        inner = info.get("inner", [])
        others = {t.rpartition("::")[0] for t in inner} - {""}  # with what those link in turn
        targets = [t for t in targets if t not in inner and t.rpartition("::")[0] not in others] or targets
    named_ = [t for t in own or targets if "::" in t] or own or targets
    # Conan's openssl::openssl, all of OpenSSL, isn't in others' OpenSSL: by name.
    named_ = [t for t in named_ if t.split("::")[0] == package] or named_
    named_ = [t for t in named_ if t not in info.get("empty", [])] or named_
    if not named_:
        if target:
            die(f"{package} is there, without {package}::{target}. If a component of another name brings it, by hand: "
                f"px_find_dependency({package}::{target} COMPONENTS <component>) in cmake/deps.cmake")
        die(f"{package} is there, but CMake lists no library of it without its name: px add --system {package}::<library>, "
            "as Qt6::Widgets")
    # Components it has (Qt6::Widgets), not what the bare package defines, unless
    # that is a library named as it (Boost::boost).
    if "part" in info and (target or not any(t.lower() == f"{package}::{package}".lower() for t in named_)):
        named_ = info["part"] + [t for t in named_ if target and t not in info["part"]]
    # The rest it defines, and the component each is in: Qt6::GuiPrivate, in Gui.
    within = dict(line.split(" ") for line in info.get("in", []))
    rest = [t for t in dict.fromkeys([*within, *(own or targets)]) if t not in named_]
    how = "name one, px add --system <library>" + (", or see them all with --all" if rest and not every else "")
    if every:
        named_, rest = named_ + sorted(rest), []
    if target:
        name = f"{package}::{target}"
        if name not in named_:
            name = choose_target(named_, rest, package, target, how)
    elif every and not asked:
        if not terminal():
            die(f"{package} defines these: {how}\n" + "\n".join(f"  {t}" for t in named_))
        name = named_[select(f"All that {package} defines. Which one?", named_)]
    else:
        name = choose_target(named_, rest, package, asked, how)
    words = [name]
    if name.split("::")[0] != package:
        words += ["PACKAGE", package]
    if version:
        words += ["VERSION", version]
    component = ""
    if name not in info.get("plain", []) and "::" in name and name.split("::")[0] == package:
        component = name.split("::")[1] if name in info.get("part", []) else within.get(name, name.split("::")[1])
        words += ["COMPONENTS", component]
    return name, component, f"px_find_dependency({' '.join(words)})\n"


def add_system(p, args):
    if args.include_dir or args.keep:
        die(f"{'--keep' if args.keep else '--include-dir'} is for a repository, not for --system")
    if args.target and len(args.repo) > 1:
        die("--target takes one package")
    for spec in args.repo:
        if not re.fullmatch(r"[\w.+-]+(::[\w.+-]+)?(@\d+(\.\d+){0,3})?", spec):
            die(f"--system takes a CMake package, <package>[::<library>][@<minimum version>]: OpenSSL::SSL, Qt6::Widgets@6.5; got '{spec}'")
    deps = p.root / "cmake/deps.cmake"
    text = read_text(deps) if deps.is_file() else ""
    declared, used = {}, {}  # targets, and packages, to their line
    for call in cmake_calls(text):
        if declares(call):
            line = text.count("\n", 0, call[2]) + 1
            declared.setdefault(declares(call).lower(), line)
            words = [unquoted(a) for a in call[1]]
            if call[0] == "px_find_dependency":
                used[words[words.index("PACKAGE") + 1] if "PACKAGE" in words[:-1] else words[0].split("::")[0]] = line

    def new(name):
        if name.lower() in declared:
            die(f"{name} is already in cmake/deps.cmake:{declared[name.lower()]}")

    for spec in args.repo:
        new(spec.partition("@")[0])
    print(f"px: looking for {', '.join(args.repo)}", flush=True)
    packages, known = probe_packages(p, args.repo, args.all)
    added, more = {}, {}
    out = text + ("" if not text or text.endswith("\n") else "\n") + ("\n" if text else "")
    for spec, info in zip(args.repo, packages):
        package = spec.partition("@")[0]
        if package in used and "found" in info and not args.target and not args.all:
            left = [t for t in info.get("part", info.get("target", [])) if t.startswith(f"{package}::") and t.lower() not in declared]
            die(f"{package} is already in cmake/deps.cmake:{used[package]}"
                + (f"; another of its libraries, by name: {', '.join(left)}" if left else ""))
        name, component, block = system_block(spec, info, known, args.target, args.all)
        new(name)
        if name not in added:
            inside = f", in component {component}" if component not in ("", name.split("::")[-1]) else ""
            added[name] = (info["found"][0], inside)
            out += block
        if "part" in info and "::" not in package and not args.target:
            more[name] = info["part"]
    names = list(added)
    there = deps.is_file()
    if not there:
        deps.parent.mkdir(exist_ok=True)
        deps.touch()
    try:
        run = try_edits(p, {deps: out})
        done = run.returncode == 0
    except BaseException:
        done = False
        raise
    finally:
        if not there and not done:
            deps.unlink()
    if not done:
        error = configure_error(run)
        was = quiet_configure(p)
        if was.returncode:
            die_configure(p, was, "the project doesn't configure as it is (above): nothing changed")
        print(error, flush=True)  # before die's, on stderr
        die(f"can't use {', '.join(names)} (above); cmake/deps.cmake is as it was")
    for name, (version, inside) in added.items():
        version = (f" {version}" if version else "") + inside
        print(f"Added {name} to cmake/deps.cmake (found{version})")
        others = [t for t in more.get(name, []) if t != name]
        if others:
            print(f"  its other libraries: {', '.join(others)}")
    # The build won't configure again, so they'd go unseen.
    for line in run.stdout.splitlines():
        if "px: maybe: " in line and any(f"px: maybe: {name} " in line for name in names):
            print(line)
    print("Not fetched: everyone who builds the project needs it installed, your CI too")
    offer_links(p, names)


def offer_links(p, names):
    for name in names:
        targets = link_targets(p.root)
        changes = choose_links(name, list(targets.values())) if targets and terminal() else {}
        if changes:
            apply_links(p, name, changes)
        else:
            print(f"To use it: px link {name} <target>, or DEPS {name} in the target's CMakeLists.txt")


@undone_if_killed()
def cmd_add(p, args, rest):
    if args.system:
        try:
            add_system(p, args)
        except EOFError:
            die("no answer; cmake/deps.cmake is as it was")
        return
    if args.all:
        die("--all is for --system")
    guessed = False
    if len(args.repo) > 1:
        die("px add takes one repository at a time")
    keyword, value, url, version = dep_source(args.repo[0])
    repo = re.split(r"[/:]", value.removesuffix(".git"))[-1]
    deps = p.root / "cmake/deps.cmake"
    lock = p.root / "cmake/deps.lock"
    before = {f: f.read_bytes() if f.is_file() else None for f in (deps, lock)}
    text = (before[deps] or b"").decode("utf-8")
    declared = re.sub(r"#.*", "", text)
    m = re.search(rf"\b(?:{keyword}\s+\"?{re.escape(value.removesuffix('.git'))}|REPOSITORY\s+\"?{re.escape(url.removesuffix('.git'))})"
                  r"(?:\.git)?\"?[\s)]", declared, re.I)
    if m:
        die(f"{value} is already in cmake/deps.cmake: `px update` changes its version; or import another "
            'of its targets by hand (px docs dependencies, "Naming a dependency")')
    tag = dep_tag(url, repo, version, p.setting("PX_DEPS_MIRROR"))
    print(f"px: {value} {tag}: fetching and configuring", flush=True)

    def write(name, include_dir=None, unfinished=False):
        rows = [(keyword, value), ("TAG", tag)] + ([("INCLUDE_DIR", include_dir)] if include_dir else [])
        width = max(len(k) for k, _ in rows)
        block = f"px_import_dependency({name}\n" + "".join(f"  {k:{width}}  {v}\n" for k, v in rows) + ")\n"
        if unfinished:
            block = ("# TODO: it doesn't configure yet, `px config` says why"
                     + (f". {name} is a guess: the name of its CMake target" if guessed else "") + ".\n"
                     + block[:-2] + f"  # {'OPTIONS':{width}}  <NAME>=<value>\n)\n")
        out = text + ("" if not text or text.endswith("\n") else "\n") + ("\n" if text else "") + block
        if "\r\n" in text:
            out = out.replace("\r\n", "\n").replace("\n", "\r\n")
        deps.write_bytes(out.encode("utf-8"))

    def restore():
        for f, was in before.items():
            if was is None:
                f.unlink(missing_ok=True)
            elif f.read_bytes() != was:
                f.write_bytes(was)

    def keep(name, include_dir, run, what):
        """After run failed: its block left there to finish by hand, if told so."""
        print(configure_error(run) + export_hint(p, run), flush=True)  # before die's, on stderr
        if not (args.keep or (terminal() and yes(f"{what} (above). Leave it in cmake/deps.cmake for you to finish?", False))):
            die(f"{what} (above); cmake/deps.cmake is as it was"
                + ("" if terminal() else "; --keep leaves it there, for you to finish"))
        write(name, include_dir, True)
        text = read_text(deps)
        line = next(text.count("\n", 0, c[2]) + 1 for c in cmake_calls(text) if declares(c) == name)
        print(f"Left {name} {tag} in cmake/deps.cmake:{line}. The project doesn't configure until it does: "
              f"edit it, then `px config`; or `px remove {name}`")

    seed(p.root, p.loader, p.setting)
    probe = p.root / ".build/px_add.txt"
    probe.parent.mkdir(exist_ok=True)
    probe.unlink(missing_ok=True)
    done = False
    try:
        # First, what the dep defines (importer.cmake, __px_probe_dep), with
        # deps.cmake untouched: an import takes a name that is only near one
        # of the dep's targets, so a misspelt one would pass.
        run = quiet_configure(p, __PX_PROBE_DEP=f"{keyword};{value};{tag}", __PX_PROBE_OUT=probe.as_posix())
        if not probe.is_file():
            die_configure(p, run, f"can't fetch {value}, or the project doesn't configure as it is (above); "
                          "cmake/deps.cmake is as it was")
        rows = [line.partition(" ")[::2] for line in probe.read_text(encoding="utf-8").splitlines()]
        if ("fetched", "") in rows:
            guesses = [v for k, v in rows if k == "guess"]
            named_ = args.target if args.target and "::" in args.target else ""
            guessed = not named_
            plain = args.target or repo
            name = named_ or next((g for n in (plain, f"lib{plain}") for g in guesses
                                    if g.split("::")[1].lower() == n.lower()), "") \
                or next(iter(guesses), f"{repo}::{plain}")
            keep(name, args.include_dir, run, f"{value} is fetched, but doesn't configure"
                 + ("" if missing_packages(run) else "; it may need CMake options, its OPTIONS"))
            done = True
            return
        found = [v for k, v in rows if k == "target"]
        include_dir = args.include_dir
        if found:
            name = choose_target(found, [v for k, v in rows if k == "alias"], repo, args.target)
        else:
            # No CMake, or no library in it: its headers.
            name = args.target if args.target and "::" in args.target else f"{repo}::{repo}"
            include_dir = include_dir or next((v for k, v in rows if k == "headers"), None)
        write(name, include_dir)
        run = quiet_configure(p)
        if run.returncode:
            hint = "; INCLUDE_DIR is --include-dir <dir>" if "infer INCLUDE_DIR" in " ".join(run.stdout.split()) else ""
            # Not the dep's fault if the project didn't configure before it either.
            restore()
            was = quiet_configure(p)
            if was.returncode:
                die_configure(p, was, "the project doesn't configure as it is (above): nothing changed")
            keep(name, include_dir, run, f"can't import {name}{hint}")
            done = True
            return
        done = True
    except EOFError:
        die("no answer; cmake/deps.cmake is as it was")
    finally:
        probe.unlink(missing_ok=True)
        if not done:
            restore()
    others = [t for t in found if t != name]
    if others and not args.target and name.lower().replace("-", "_") == f"{repo}::{repo}".lower().replace("-", "_"):
        print(f"px: the repo has others too, --target takes one: {', '.join(others)}")
    headers = "" if found else f" (headers only, from {include_dir or 'the repo'})"
    print(f"Added {name} {tag} to cmake/deps.cmake{headers}")
    offer_links(p, [name])


class Imported:
    """A git repo cmake/deps.cmake imports: the names imported from it (one per
    library), its URL and TAG; `why` px can't change that TAG, if so."""
    def __init__(self, name, url, tag, line):
        self.names, self.url, self.tag, self.line, self.why = [name], url, tag, line, ""
        self.new = ""  # the TAG to move to; the same one for a branch with new commits
        self.commit = ""  # that branch's
        self.note = ""

    @property
    def name(self):
        return ", ".join(self.names)

    @property
    def repo(self):
        return re.split(r"[/:]", self.url.removesuffix(".git"))[-1]


def import_args(call):
    """(name, url, TAG's arg) of a px_import_dependency call; TAG's: the
    token and where it is, or None."""
    words = [a[0].strip('"') for a in call[1]]
    after = dict(zip(words, words[1:]))
    url = after.get("REPOSITORY", "")
    for host, keyword in HOSTS.values():
        if keyword in after:
            url = f"https://{host}/{after[keyword]}.git"
    at = words.index("TAG") + 1 if "TAG" in words else len(words)
    return words[0], url, call[1][at] if at < len(words) else None


def same_repo(a, b):
    return a.removesuffix(".git").lower() == b.removesuffix(".git").lower()


def imported_deps(text):
    out = {}
    for call in cmake_calls(text):
        if call[0] != "px_import_dependency" or not call[1]:
            continue
        name, url, tag = import_args(call)
        if not url or not tag:
            continue
        # The same repo again, for another of its libraries: one checkout.
        key = url.removesuffix(".git").lower()
        dep = out.get(key)
        if dep:
            dep.names.append(name)
        else:
            dep = out[key] = Imported(name, url, tag[0].strip('"'), text.count("\n", 0, call[2]) + 1)
        if "$" in name + url + tag[0]:
            dep.why = "its TAG or URL comes from a variable"
        elif call[4]:
            dep.why = "it's in an if(), a loop or a function"
    return list(out.values())


def may_break(old, new, repo):
    """Another major, or minor in 0.x, or unknown."""
    a, b = tag_version(old, repo), tag_version(new, repo)
    return not a or not b or a[0] != b[0] or (a[0] == 0 and a[:2] != b[:2])


def lock_line(lock, dep):
    """dep's line in cmake/deps.lock, split (name, URL@TAG, commit), or None."""
    for words in map(str.split, lock.splitlines()):
        if len(words) == 3 and words[1].endswith(f"@{dep.tag}") and same_repo(words[1][:-len(dep.tag) - 1], dep.url):
            return words
    return None


def find_update(dep, refs, lock):
    """Sets dep.new to the latest release, or to its own branch if that has
    new commits; else dep.note says why not."""
    tags, heads = refs
    if dep.tag in heads and dep.tag not in tags:
        line = lock_line(lock, dep)
        if not line:
            dep.why = f"the commit of its branch, {dep.tag}, isn't in cmake/deps.lock (`px config` writes it)"
        elif line[2] != heads[dep.tag]:
            dep.new, dep.commit = dep.tag, heads[dep.tag]
            dep.note = f"{line[2][:9]} -> {dep.commit[:9]}, may break"
        return
    current = tag_version(dep.tag, dep.repo)
    if re.fullmatch(r"[0-9a-f]{7,40}", dep.tag) and dep.tag not in tags:
        dep.why = "its TAG is a commit"
    elif not current:
        dep.why = f"its TAG, {dep.tag}, isn't a release"
    else:
        latest = max(((v, t) for t in tags if (v := tag_version(t, dep.repo))), default=(current, dep.tag))
        if latest[0] > current:
            dep.new = latest[1]
            dep.note = "may break" if may_break(dep.tag, dep.new, dep.repo) else ""


def update_rows(deps):
    old = max(len(d.tag) for d in deps)
    new = max(len(d.new) for d in deps)
    width = max(len(d.name) for d in deps)
    return [f"{d.name:{width}}  {d.tag:{old}} -> {d.new:{new}}  {d.note}".rstrip() for d in deps]


def retagged(text, dep):
    """deps.cmake with dep.new as the TAG of each import of that repo."""
    calls = [c for c in cmake_calls(text) if c[0] == "px_import_dependency" and c[1] and same_repo(import_args(c)[1], dep.url)]
    for call in reversed(calls):
        tag = import_args(call)[2]
        if tag:
            word = f'"{dep.new}"' if tag[0].startswith('"') else dep.new
            text = text[:tag[1]] + word + text[tag[2]:]
    return text


def cmd_update(p, args, rest):
    file, lock_file = p.root / "cmake/deps.cmake", p.root / "cmake/deps.lock"
    text = read_text(file) if file.is_file() else ""
    deps = imported_deps(text)
    lock = read_text(lock_file) if lock_file.is_file() else ""
    if not deps:
        die("no fetched dependency in cmake/deps.cmake: `px add <org>/<repo>` declares one")
    mirrors = p.setting("PX_DEPS_MIRROR")

    if args.deps:
        chosen = []
        for asked in args.deps:
            asked, _, version = asked.partition("@")
            fetched = [n for d in deps for n in d.names]
            for other in map(declares, cmake_calls(text)):
                if other and other not in fetched and asked.lower() in (other.lower(), other.split("::")[-1].lower()):
                    die(f"{other} isn't fetched by px (the system's, or prebuilt): update it where it comes from")
            name = named(asked, fetched, "dependency")
            dep = next(d for d in deps if name in d.names)
            if dep.why:
                die(f"{name}: {dep.why}, change it by hand: cmake/deps.cmake:{dep.line}")
            if version and version != dep.tag:
                dep.new = dep_tag(dep.url, dep.repo, version, mirrors)
                dep.new = "" if dep.new == dep.tag else dep.new
            else:
                try:
                    find_update(dep, remote_refs(dep.url, mirrors), lock)
                except Unreadable as e:
                    die(str(e))
                if dep.why and not version:
                    die(f"{name}: {dep.why}. Give the version: px update {asked}@<version>")
            if not dep.new:
                print(f"{name}: already at {dep.tag}")
            elif dep not in chosen:
                chosen.append(dep)
    else:
        from concurrent.futures import ThreadPoolExecutor

        def look(dep):
            try:
                if not dep.why:
                    find_update(dep, remote_refs(dep.url, mirrors), lock)
            except Unreadable as e:
                dep.why = str(e).splitlines()[0]
        with ThreadPoolExecutor(8) as pool:
            list(pool.map(look, deps))
        for dep in deps:
            if dep.why:
                print(f"px: {dep.name} isn't listed, {dep.why} (cmake/deps.cmake:{dep.line})")
        newer = [d for d in deps if d.new]
        current = sum(not d.new and not d.why for d in deps)
        if current:
            print(f"px: {current} up to date")
        if not newer:
            return
        if not terminal():
            show_choices("There are updates:", update_rows(newer), "px update <dependency>[@<version>]...")
        safe = [i for i, d in enumerate(newer) if not d.note]
        picked = select("Which ones to update?", update_rows(newer), safe)
        chosen = [d for i, d in enumerate(newer) if i in picked]
    if not chosen:
        return

    # One at a time: one that fails goes back, the others stay.
    seed(p.root, p.loader, p.setting)
    print("px: fetching, and checking that the project configures", flush=True)
    failed = []
    for dep in chosen:
        what = f"{dep.name}: {dep.tag} -> {dep.new}" if dep.new != dep.tag else f"{dep.name}: {dep.tag} {dep.note}"
        edits = {file: retagged(read_text(file), dep)}
        if dep.commit:
            # Not just its line dropped: px takes the sources in .deps/ then.
            text = read_text(lock_file)
            line = lock_line(text, dep)
            edits[lock_file] = text.replace(" ".join(line), " ".join([*line[:2], dep.commit]))
        run = try_edits(p, edits)
        if not run.returncode:
            print(what, flush=True)
            continue
        error = configure_error(run) + export_hint(p, run)
        if not failed:
            # Not the update's fault if it didn't configure before it either.
            was = quiet_configure(p)
            if was.returncode:
                die_configure(p, was, "the project doesn't configure as it is (above): nothing more is updated")
        failed.append(dep)
        print(error + f"\n{what}: doesn't configure (above), left at {dep.tag}", flush=True)
    if len(failed) < len(chosen):
        print("The project configures; `px build` and `px test` tell if the code needs changes")
    if failed:
        sys.exit(1)


def build_root(directory, roots):
    """The CMake build dir holding `directory` (nearest CMakeCache.txt up), if it isn't
    also a source dir (in-source builds); None otherwise. Memoized in roots."""
    if directory not in roots:
        found = next((d for d in (directory, *directory.parents) if (d / "CMakeCache.txt").is_file()), None)
        roots[directory] = found if found and not (found / "CMakeLists.txt").is_file() else None
    return roots[directory]


def sources(db, skip):
    """A compile_commands.json's own sources: generated ones (moc, CMakeFiles) and skip's
    tree left out; skip None: everything in its build dir (Qt's qrc_*.cpp, .rcc/)."""
    try:
        entries = json.loads(Path(db).read_text(encoding="utf-8"))
    except (OSError, ValueError) as e:
        die(f"can't read {db}: {e}")
    found = set()
    roots = {}
    for entry in entries:
        directory = Path(entry["directory"]).resolve()
        path = (directory / entry["file"]).resolve()
        if any(part == "CMakeFiles" or part.endswith("_autogen") for part in path.parts):
            continue
        if skip and path.is_relative_to(skip):
            continue
        root = None if skip else build_root(directory, roots)
        if root and path.is_relative_to(root):
            continue
        found.add(path)
    return found


def by_dir(listed, every):
    """listed (paths of every) as (path, 0), or (dir, n) for a dir whose n >= 2 sources
    are all listed (a dir the other build never compiled), never the whole build's."""
    def counts(files):
        n = Counter()
        for f in files:
            n.update(f.parents)
        return n
    in_all, in_listed = counts(every), counts(listed)
    out, done = [], set()
    for path in sorted(listed):
        if path in done:
            continue
        top = None
        for d in path.parents:
            if in_all[d] == len(every) or in_listed[d] != in_all[d]:
                break
            top = d
        if top and in_listed[top] > 1:
            done |= {f for f in listed if f.is_relative_to(top)}
            out.append((top, in_listed[top]))
        else:
            out.append((path, 0))
    return out


def cmd_migrate_check(p, args, rest):
    """Pairs each source of the new build with the old build's of the same name
    whose path ends the same way (longest common tail first): layouts move. Among
    several files of one name, the name alone pairs nothing: they are listed."""
    new_db = p.root / "compile_commands.json"
    if not new_db.is_file():
        die(f"no {new_db}: `px build` writes it")
    old = sources(args.old, None)
    new = sources(new_db, p.root / ".build")
    # A file both compile (migrated in place) is in both lists, and pairs with itself.
    by_name = {}
    for side, paths in enumerate((old, new)):
        for path in paths:
            by_name.setdefault(path.name, ([], []))[side].append(path)

    def tail(a, b):
        n = 0
        while n < min(len(a.parts), len(b.parts)) and a.parts[-1 - n] == b.parts[-1 - n]:
            n += 1
        return n

    def shown(path):
        return (path.relative_to(p.root) if path.is_relative_to(p.root) else path).as_posix()

    matched, extra, missing, ambiguous = 0, [], [], []
    for name, (olds, news) in sorted(by_name.items()):
        least = 2 if len(olds) > 1 or len(news) > 1 else 1
        pairs = sorted(((tail(o, n), o, n) for o in olds for n in news), key=lambda t: -t[0])
        left_old, left_new = set(olds), set(news)
        for length, o, n in pairs:
            if length >= least and o in left_old and n in left_new:
                left_old.discard(o)
                left_new.discard(n)
                matched += 1
        if left_old and left_new:
            ambiguous.append((name, sorted(left_new), sorted(left_old)))
            continue
        extra += [(n, len(olds)) for n in sorted(left_new)]
        missing += sorted(left_old)

    print(f"px: {matched} sources in both builds")
    def listed(path, n, note=""):
        print(f"  {shown(path)}/ ({n} sources)" if n else f"  {shown(path)}{note}")

    if extra:
        print("Only in the new build:")
        # A dir with a possible stale copy is listed file by file.
        notes = {path: olds for path, olds in extra if olds}
        lines = by_dir({path for path, olds in extra if not olds}, new)
        for path, n in sorted(lines + [(path, 0) for path in notes]):
            note = f" (the old build has {notes[path]} of that name, each paired elsewhere: new, or a stale copy?)" if path in notes else ""
            listed(path, n, note)
    if missing:
        print("Only in the old build (not moved, or an EXCLUDE too many?):")
        for path, n in by_dir(set(missing), old):
            listed(path, n)
    if ambiguous:
        print("Only the name matches (moved, new or dropped: check by hand):")
        for name, news, olds in ambiguous:
            print(f"  {name}:")
            for path in news:
                print(f"    new: {shown(path)}")
            for path in olds:
                print(f"    old: {path.as_posix()}")
    legacy = p.legacy()
    if legacy:
        print(f"Legacy, plain CMake (px_add_legacy), {len(legacy)} targets not px yet; convert in this order "
              "(those nothing else legacy links first):")
        for i, line in enumerate(legacy, 1):
            print(f"  {i}. {line}")
    if extra or missing or ambiguous:
        sys.exit(1)


def cmd_docs(args):
    """This px's own docs: offline, and of the installed release."""
    # The README's quick start first, as `start`.
    topics = {"start": README} if README.is_file() else {}
    topics.update({doc.stem: doc for doc in sorted(DOCS.glob("*.md"))})
    if not args.topic:
        for name, doc in topics.items():
            title = next((line[2:] for line in doc.read_text(encoding="utf-8").splitlines() if line.startswith("# ")), "")
            if doc == README:
                title = "Quick start (the README)"
            print(f"  {name:<16}{title}")
        return
    if args.topic not in topics:
        close = difflib.get_close_matches(args.topic, topics, n=1)
        hint = f"did you mean `px docs {close[0]}`? " if close else ""
        die(f"no docs topic '{args.topic}': {hint}(px docs lists them)")
    sys.stdout.write(topics[args.topic].read_text(encoding="utf-8"))


def cmd_init(args):
    dest = Path(args.name or ".").resolve()
    # Also the prefix of the project's lib targets (<name>_<lib>) and their
    # namespace (<name>::<lib>): a C identifier reads best there.
    given = args.project_name or dest.name
    name = given.replace("-", "_")
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", name):
        die(f"the project's name (--name, else its dir's; '-' made '_'): a letter, then letters, digits or '_'; got '{given}'")
    if not args.force and dest.is_dir() and any(e.name != ".git" for e in dest.iterdir()):
        if not sys.stdin.isatty():
            die(f"{dest} isn't empty: --force to add the template's files, keeping the ones it has")
        answer = input(f"px: {dest} isn't empty; the template's files are added, its own kept. Continue? [y/N] ")
        if not answer.lower().startswith("y"):
            die("aborted")
    git_exe = git()

    # cmake/px/ is px's: replaced, as `px upgrade` does, never moved back.
    loader = dest / "cmake/px/px.cmake"
    if loader.is_file():
        current = pinned(loader.read_text(encoding="utf-8", errors="replace"))
        if current and numbers(current) > numbers(VERSION):
            die(f"{dest}'s cmake/px/ is px {current}, newer than this px ({VERSION}): `px self update` first")
    if (dest / "cmake/px").is_dir():
        remove_tree(dest / "cmake/px")

    # The dir's own files win: merging them (.gitignore, a CMakeLists.txt) is the user's call.
    kept = []
    dest.mkdir(parents=True, exist_ok=True)
    for src in sorted(TEMPLATE.rglob("*")):
        rel = src.relative_to(TEMPLATE)
        out = dest / rel
        if src.is_dir():
            if out.exists() and not out.is_dir():
                die(f"{out} is a file, where the template has a dir")
            out.mkdir(parents=True, exist_ok=True)
        elif out.exists():
            kept.append(rel.as_posix())
        else:
            shutil.copy2(src, out)
    if "CMakeLists.txt" not in kept:
        # newline="": kept as shipped.
        with open(dest / "CMakeLists.txt", encoding="utf-8", newline="") as f:
            root = f.read()
        with open(dest / "CMakeLists.txt", "w", encoding="utf-8", newline="") as f:
            f.write(re.sub(r"project\(myproj( |\))", rf"project({name}\1", root))
    # Kept files px needs a part of: that part added, the rest left as it is.
    if ".gitignore" in kept:
        merge_gitignore(dest / ".gitignore")
        kept.remove(".gitignore")
    if "CMakePresets.json" in kept and merge_presets(dest / "CMakePresets.json"):
        kept.remove("CMakePresets.json")
    own_root = "CMakeLists.txt" in kept and "px_post_project(" not in (dest / "CMakeLists.txt").read_text(
        encoding="utf-8", errors="replace")
    if own_root:
        kept.remove("CMakeLists.txt")
    if kept:
        print(f"px: kept the dir's own {', '.join(kept)}: merge in the template's by hand ({TEMPLATE})")

    # Not inside an existing repo (a monorepo's projects/): it already tracks the dir.
    inside = subprocess.run([git_exe, "-C", dest, "rev-parse", "--is-inside-work-tree"], capture_output=True)
    if inside.returncode:
        call([git_exe, "init", "-q", dest])
        # main, as the template's CI runs on (git's own default may be master;
        # `init -b` needs git 2.28).
        call([git_exe, "-C", dest, "symbolic-ref", "HEAD", "refs/heads/main"])
    # Before any configure: an IDE's (plain cmake) finds px offline too.
    seed(dest, loader.read_text(encoding="utf-8", errors="replace"))
    if own_root:
        # Its CMakeLists.txt isn't px's yet: px new/run would fail.
        print(f"Added px v{VERSION} to {dest}. Its CMakeLists.txt is its own: px builds once it loads px "
              f"(as {TEMPLATE / 'CMakeLists.txt'}); `px docs migrating` moves a project over, "
              "px_add_legacy() a dir at a time.")
        return
    print(f"Created {name} (px v{VERSION}) in {dest}. Next:")
    if args.name:
        print(f"  cd {args.name}")
    print(f"  px new {name}\n  px run {name}")


# .gitignore lines px needs: its dirs and per-machine files.
PX_IGNORES = (".build/", ".install/", ".deps/", ".cache/", "/compile_commands.json", "CMakeUserPresets.json")


def merge_gitignore(path):
    """Appends the px lines a project's own .gitignore lacks."""
    text = path.read_text(encoding="utf-8", errors="replace")
    # .build, .build/ and /.build/ ignore it alike here.
    have = {line.strip().strip("/") for line in text.splitlines()}
    missing = [line for line in PX_IGNORES if line.strip("/") not in have]
    if not missing:
        return
    block = "\n# px (px init)\n" + "".join(f"{line}\n" for line in missing)
    with open(path, "a", encoding="utf-8", newline="") as f:
        f.write(("" if text.endswith("\n") or not text else "\n") + block)
    print(f"px: added to .gitignore: {' '.join(missing)}")


def merge_presets(path):
    """Includes px's presets in a project's own CMakePresets.json; False when
    it can't (not JSON, or a preset of px's names): said, left as it is."""
    rel = "cmake/px/presets.json"
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except ValueError:
        data = None
    if not isinstance(data, dict):
        print(f"px: CMakePresets.json isn't a presets file: include \"{rel}\" in it by hand")
        return False
    include = data.get("include", [])
    if rel in include:
        return True
    px_names = {"base", "test-base", "debug", "profile", "release"}
    names = {p.get("name") for kind in ("configurePresets", "buildPresets", "testPresets", "workflowPresets")
             for p in data.get(kind, []) if isinstance(p, dict)}
    if names & px_names:
        print(f"px: CMakePresets.json has presets named as px's ({', '.join(sorted(names & px_names))}): "
              f"rename them, then include \"{rel}\"")
        return False
    data["include"] = [rel, *include]
    # include needs version 4; px's own presets are 8.
    data["version"] = max(int(data.get("version", 0)), 8)
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"px: CMakePresets.json includes {rel} (px's debug, profile, release)")
    return True


def cmd_self_update(args):
    uv = shutil.which("uv") or die("uv not found: px is installed and updated with uv (https://docs.astral.sh/uv/)")
    installed = origin()
    if "vcs_info" not in installed:
        die("this px isn't installed from a git repo (an editable or a path install): update it from there")
    repo = installed["url"]

    tag = args.version
    if tag and tag[0].isdigit():
        tag = "v" + tag
    # A GitHub repo: its latest release, which CI publishes only once every
    # job passed (its tag comes first); elsewhere, the highest tag.
    github = re.fullmatch(r"https://github\.com/([^/]+)/([^/]+?)(?:\.git)?/?", repo)
    if not tag and github:
        import urllib.request  # slow to import, and only used here
        url = f"https://github.com/{github[1]}/{github[2]}/releases/latest"
        try:
            # Redirects to .../releases/tag/<tag>, or to .../releases without one.
            with urllib.request.urlopen(url, timeout=30) as page:
                landed = page.geturl()
        except OSError as e:
            die(f"cannot read {url}: {e}")
        m = re.search(r"/releases/tag/(v\d+\.\d+\.\d+)$", landed)
        if not m:
            die(f"no release in {url}: `px self update <version>` installs a tag")
        tag = m.group(1)
        # A tag installed by name may be ahead of the release.
        if numbers(tag[1:]) < numbers(VERSION):
            print(f"px: px {VERSION} is newer than the latest release ({tag})")
            return
    if not tag:
        refs = subprocess.run([git(), "ls-remote", "--tags", "--refs", repo, "v*"], capture_output=True, text=True,
                              env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
        versions = re.findall(r"refs/tags/v(\d+\.\d+\.\d+)$", refs.stdout, re.M)
        if refs.returncode or not versions:
            die(f"no v<major>.<minor>.<patch> tag found in {repo}")
        tag = "v" + max(versions, key=numbers)
    if tag == f"v{VERSION}":
        print(f"px: already px {VERSION}")
        return
    cmd = [uv, "tool", "install", "--force", f"git+{repo}@{tag}"]
    if subprocess.run(cmd).returncode:
        # Windows can refuse to replace the px.exe that is running this.
        die("update failed; to retry by hand: " + " ".join(f'"{c}"' if " " in c else c for c in cmd))


# --- Arguments ---


def parser():
    top = argparse.ArgumentParser(prog="px", description="px projects: make them, build, run and test them.")
    top.add_argument("--version", action="version", version=f"px {VERSION}")
    sub = top.add_subparsers(dest="command", required=True, metavar="<command>")

    preset = argparse.ArgumentParser(add_help=False)
    group = preset.add_mutually_exclusive_group()
    group.add_argument("--release", dest="preset", action="store_const", const="release", help="release preset")
    group.add_argument("--profile", dest="preset", action="store_const", const="profile",
                       help="profile preset (optimized, with debug info)")
    group.add_argument("--preset", help="any preset (default: the last configured one, else debug)")

    compiler = argparse.ArgumentParser(add_help=False)
    group = compiler.add_mutually_exclusive_group()
    for kind, what in (("clang", "Clang (clang-cl on Windows)"), ("gcc", "GCC"), ("msvc", "MSVC")):
        group.add_argument(f"--{kind}", dest="compiler", action="store_const", const=kind,
                           help=f"build with {what}: preset <preset>-{kind}, in its own build dir")

    checks = argparse.ArgumentParser(add_help=False)
    for name, (_, what) in CHECKS.items():
        checks.add_argument("--" + name.replace("_", "-"), action=argparse.BooleanOptionalAction, help=what)
    checks.add_argument("--warnings", choices=["strict", "baseline"],
                        help="own targets' warnings: px's strict set (default), or baseline (-Wall -Wextra -Wpedantic)")
    checks.add_argument("--fresh", action="store_true", help="reconfigure from scratch")
    checks.add_argument("-j", "--jobs", help="parallel jobs: a count or a percent of the cores (default 80%%, or PX_JOBS)")

    build = argparse.ArgumentParser(add_help=False, parents=[preset, compiler, checks])
    build.add_argument("--clean-first", action="store_true", help="clean the targets before building them")
    build.add_argument("-k", "--keep-going", action="store_true",
                       help="build on after errors, to see them all (Ninja, Makefiles)")

    def add(name, func, help, parents=(), **kw):
        s = sub.add_parser(name, help=help, description=help, parents=list(parents), **kw)
        s.set_defaults(func=func)
        return s

    s = sub.add_parser("init", help="new project in <name>/, or in the current dir",
                       description="New px project in <name>/, or in the current dir, named after its dir.")
    s.add_argument("name", nargs="?", help="made in <name>/, which also names it and its lib namespace (- made _)")
    s.add_argument("--name", dest="project_name", metavar="NAME",
                   help="the project's name and lib namespace, in place of its dir's")
    s.add_argument("-f", "--force", action="store_true",
                   help="go on in a dir that isn't empty: the template's files are added, its own kept")
    s.set_defaults(func=None)

    s = add("new", cmd_new, "new target in projects/<name>/: an executable unless a lib kind is given; "
            "--test: tests/test_<name>.cpp")
    s.add_argument("name")
    kind = s.add_mutually_exclusive_group()
    kind.add_argument("--lib", action="store_true", help="shared library")
    kind.add_argument("--static", action="store_true", help="static library")
    kind.add_argument("--header", action="store_true", help="header-only library")
    kind.add_argument("--module", action="store_true", help="plugin, loaded at run time (dlopen, QPluginLoader)")
    kind.add_argument("--test", action="store_true", help="test in tests/test_<name>.cpp (test_ added if missing)")

    s = add("add", cmd_add, "add a dependency to cmake/deps.cmake: px add <org>/<repo>[@<version>] (GitHub; gl:, bb:, cb: "
            "before it for GitLab, Bitbucket, Codeberg), a git URL, or --system <package>", [preset])
    s.add_argument("repo", nargs="+", metavar="<repo>[@<version>]", help="the latest release without a version")
    s.add_argument("--system", action="store_true",
                   help="installed CMake packages instead (the system's, vcpkg's, Conan's), not fetched: "
                        "OpenSSL::SSL, Qt6::Widgets@6.5 (at least)")
    s.add_argument("--all", action="store_true",
                   help="with --system: choose among all the package defines, internal ones too (Qt6::GuiPrivate)")
    s.add_argument("--target", help="which of its libraries (SDL3::SDL3), when it has several")
    s.add_argument("--include-dir", metavar="DIR", help="its include dir in the repo, when px can't tell")
    s.add_argument("--keep", action="store_true",
                   help="fetched, but it doesn't configure: leave it in cmake/deps.cmake to finish by hand, without asking")
    for name, what in (("link", "choose which targets use a dependency, or a library of the project"),
                       ("unlink", "choose which targets stop using it")):
        s = add(name, cmd_link, f"{what}: px {name} [<dependency> [<targets>]]", [preset])
        s.add_argument("dep", nargs="?", metavar="<dependency>", help="fmt or fmt::fmt; asked without it")
        s.add_argument("targets", nargs="*", metavar="<target>",
                       help="as px list shows them, `tests` for the one-file tests; asked without any")
        if name == "link":
            s.add_argument("--private", action="store_true",
                           help="PRIVATE_DEPS in shared and static libraries: only their .cpp files use it")
    s = add("remove", cmd_remove, "remove a dependency from cmake/deps.cmake and from the targets using it", [preset])
    s.add_argument("dep", nargs="?", metavar="<dependency>", help="fmt or fmt::fmt; asked without it")
    s = add("update", cmd_update, "raise the versions of the fetched dependencies: px update [<dependency>[@<version>]...] "
            "(px upgrade: the project's px)", [preset])
    s.add_argument("deps", nargs="*", metavar="<dependency>[@<version>]",
                   help="to the latest release, or to that version; asked without any")
    add("list", cmd_list, "executables, libraries, tests, presets and checks", [preset])
    add("config", cmd_config, "configure (also after editing CMakePresets.json)", [preset, compiler, checks])
    add("build", cmd_build, "build the given targets, or all: px build [<targets>] [-- <build tool args>]",
        [build]).add_argument("targets", nargs="*")
    add("run", cmd_run, "build and run an executable: px run [<name>] [-- <args>]", [build]).add_argument(
        "target", nargs="?", help="may be left out when the project has only one")
    add("test", cmd_test, "build and run the given tests, or all: px test [<tests>] [-- <ctest args>]",
        [build]).add_argument("tests", nargs="*")
    add("coverage", cmd_coverage, "coverage of projects/ by the tests: summary and HTML report", [checks])
    add("install", cmd_install, "install tree into the preset's installDir (.install/<preset>/)", [build])
    add("package", cmd_package, "CPack archive of the install tree (<build>/packages/)", [build])

    s = add("clean", cmd_clean, "remove build outputs (default), the fetched deps, or all")
    group = s.add_mutually_exclusive_group()
    group.add_argument("--deps", action="store_true", help="the fetched deps (.deps/) only")
    group.add_argument("--all", action="store_true", help="build outputs and deps")

    add("migrate-check", cmd_migrate_check,
        "compare the sources this build compiles with an old build's compile_commands.json").add_argument(
        "old", help="the old build's compile_commands.json")
    add("upgrade", cmd_upgrade, "update the project's cmake/px/ to this px's release (newer px: px self update; dependencies: px update)")
    add("user", cmd_user, "personal presets: cmake/presets/users/<name>.json (committed), "
        "included by this machine's CMakeUserPresets.json").add_argument("name", help="your name, as the file's")
    add("set-remote", cmd_set_remote, "set the project's git remote origin (added, or replaced)").add_argument("url")
    add("format", cmd_format, "clang-format over projects/ and tests/").add_argument(
        "--check", action="store_true", help="fail on unformatted files instead (what CI runs)")

    s = add("crash", cmd_crash, "the target's last crash as the OS recorded it: cause and stack")
    s.add_argument("target")
    mode = s.add_mutually_exclusive_group()
    mode.add_argument("--debug", action="store_true", help="open it in a debugger (Linux, Windows with dumps on)")
    mode.add_argument("--dumps", choices=["on", "off"], help="Windows: WER full dumps of the target (admin shell)")

    s = sub.add_parser("docs", help="this px's docs: px docs lists the topics, px docs <topic> prints one",
                       description="This px's docs, offline: px docs lists the topics, px docs <topic> prints one.")
    s.add_argument("topic", nargs="?", help="a topic (migrating, targets, ...)")

    s = sub.add_parser("self", help="px itself: self update", description="px itself.")
    self_sub = s.add_subparsers(dest="self_command", required=True, metavar="<command>")
    s = self_sub.add_parser("update", help="install the latest px release, or the given one",
                            description="Install the latest px release, or the given one, with uv.")
    s.add_argument("version", nargs="?", help="0.5.0 or v0.5.0 (default: the latest release)")
    return top, sub.choices


def main():
    argv = sys.argv[1:]
    # After `--`: the program's (px run app -- <args>), the build tool's
    # (px build -- -d explain) or ctest's (px test -- --output-junit x.xml).
    rest = []
    if "--" in argv:
        i = argv.index("--")
        argv, rest = argv[:i], argv[i + 1:]
    top, commands = parser()
    # No command: the help, as `px -h`.
    if not argv:
        top.print_help()
        return
    # An unknown command: the closest one, not argparse's list of all.
    command = next((a for a in argv if not a.startswith("-")), None)
    if command and command not in commands:
        close = difflib.get_close_matches(command, commands, n=1)
        hint = f"did you mean `px {close[0]}`? " if close else ""
        die(f"no command '{command}': {hint}(px -h lists them)")
    args, extra = top.parse_known_args(argv)
    if extra:
        hint = ""
        if args.command in ("run", "test", "build"):
            whose = {"run": "the program's", "test": "ctest's", "build": "the build tool's"}[args.command]
            given = [a for a in argv if a not in extra]
            hint = f": {whose} go after `--` (px {' '.join(given)} -- {' '.join(extra)})"
        die(f"unknown args for `px {args.command}` {' '.join(extra)}{hint}")
    if rest and args.command not in ("build", "run", "test"):
        die(f"`--` args are for `px build`, `px run` and `px test` only, got them for `px {args.command}`")
    os.environ.setdefault("NINJA_STATUS", "[%p] ")
    try:
        if args.command == "init":
            cmd_init(args)
            return
        if args.command == "docs":
            cmd_docs(args)
            return
        if args.command == "self":
            cmd_self_update(args)
            return
        p = Project(args)
        # upgrade moves the project to this px's release: never another px's;
        # set-remote and user don't depend on the release.
        if args.command not in ("upgrade", "set-remote", "user"):
            p.delegate(sys.argv[1:])
        if getattr(args, "compiler", None):
            p.use_compiler(args.compiler)
        if sys.platform == "win32" and not (str(p.root) + os.environ.get("PX_DEPS_DIR", "")).isascii():
            preset, build_dir = p.active[:2]
            utf8_console(build_dir if build_dir and preset == p.preset else p.root / ".build" / p.preset)
        args.func(p, args, rest)
    except KeyboardInterrupt:
        sys.exit(130)
