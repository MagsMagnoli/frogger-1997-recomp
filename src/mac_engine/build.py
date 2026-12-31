from pathlib import Path
import re, subprocess as sp, shutil, concurrent.futures as cf, sys, os

root = Path(__file__).resolve().parents[2]
os.chdir(root)
out = Path("build-native")
obj = out / "obj"
obj.mkdir(exist_ok=True, parents=True)
sdk = next(out.glob("wasi-sdk-*/bin"))
src = Path("src/mac_engine")
psy = Path("third_party/psycross")
inc = out / "inc"
inc.mkdir(exist_ok=True)


def write(p, s):
    if not p.exists() or p.read_bytes() != s.encode():
        p.write_text(s)


for lib, sub in [("sdl2", "SDL2"), ("openal-soft", "AL")]:
    dest = inc / sub
    if not dest.exists():
        shutil.copytree(
            Path(sp.check_output(["brew", "--prefix", lib], text=True).strip())
            / "include"
            / sub,
            dest,
        )
for name in ["windows.h", "direct.h", "io.h"]:
    write(inc / name, '#include "port.h"\n')
write(
    inc / "SDL2/SDL_config.h",
    "#pragma once\n#define HAVE_STDINT_H 1\n#define HAVE_STDDEF_H 1\n#define HAVE_STDARG_H 1\n#define HAVE_LIBC 1\n#define HAVE_STDIO_H 1\n#define HAVE_STDLIB_H 1\n#define HAVE_STRING_H 1\n#define HAVE_MATH_H 1\n#define HAVE_CTYPE_H 1\n",
)
gl = (psy / "include/PsyX/common/glad.h").read_text()
defs = {
    name: (res, args)
    for res, name, args in re.findall(
        r"typedef ([^\n]+?)\s*\(APIENTRYP (PFN\w+)\)\(([^\n]*)\);", gl
    )
}


def decl(m):
    res, args = defs[m[1]]
    return f"extern {res} {m[2]}({args});"


gl = re.sub(r"GLAPI (PFN\w+) glad_(gl\w+);\s*#define \w+ glad_\w+", decl, gl)
(inc / "PsyX/common").mkdir(exist_ok=True, parents=True)
write(inc / "PsyX/common/glad.h", gl)
write(
    inc / "PsyX/PsyX_render.h",
    (psy / "include/PsyX/PsyX_render.h")
    .read_text()
    .replace("defined(__APPLE__)", "defined(__wasi__)"),
)
cm = Path("CMakeLists.txt").read_text()
files = (
    [
        Path(x)
        for x in re.findall(r"^    (src/(?:game|api|win32)/\S+\.[cC])\s*$", cm, re.M)
    ]
    + list((psy / "src").rglob("*.[cC]"))
    + list((psy / "src").rglob("*.cpp"))
)
skip = [
    "glad",
    "net_tcp",
    "png_load",
    "vfs_mods",
    "fmv_str",
    "audio_xa_wav",
    "win32_crash",
]
files = [f for f in files if f.stem not in skip]
stub = '#include "port.h"\n'
for key in skip[1:]:
    h = Path("src/win32") / (key + ".h")
    if not h.exists():
        continue
    stub += f'#include "{h.name}"\n'
    for match in re.finditer(
        r"^((?:const )?\w+\s*\*?)\s+(\w+)\s*(\([^;{}]+?\))\s*;", h.read_text(), re.M
    ):
        ret, fn, params = match.groups()
        action = "" if ret == "void" else 'return "";' if "char" in ret else "return 0;"
        if fn.startswith(("FroggerXA_", "FroggerSave_")):
            continue
        stub += f"{ret} {fn}{params}{{{action}}}\n"
write(out / "offline.c", stub)
files += [out / "offline.c"]
flags = [
    "-O1",
    "-mno-tail-call",
    "-fno-common",
    "-fno-strict-aliasing",
    "-fwrapv",
    "-w",
    "-Wno-implicit-function-declaration",
    "-Wno-int-conversion",
    "-Wno-incompatible-pointer-types",
    "-Wno-return-mismatch",
    "-Wno-narrowing",
    "-Wno-register",
    "-D__psx=1",
    "-DFROGGER_WIN32_PORT=1",
    "-DUSE_EXTENDED_PRIM_POINTERS=1",
    "-DUSE_PGXP=1",
    "-DSDL_MAIN_HANDLED=1",
    "-include",
    "port.h",
] + [
    "-I" + str(d)
    for d in [
        src,
        inc,
        inc / "SDL2",
        psy / "include",
        psy / "include/psx",
        psy / "include/PsyX",
        "src/win32",
        "src/game",
        "src/api",
    ]
]


def compile_one(f):
    cpp = f.suffix == ".cpp"
    name = obj / (f.name + ".o")
    if name.exists() and name.stat().st_mtime > max(
        f.stat().st_mtime,
        (src / "port.h").stat().st_mtime,
        Path(__file__).stat().st_mtime,
    ):
        return name
    if str(f).startswith("third_party"):
        flags2 = ["-include", "SDL.h"]
    else:
        flags2 = ["-DGAME_CORE"] if str(f).startswith(("src/game", "src/api")) else []
    if f.name in ["HUD.C", "OPTIONS.C"]:
        flags2.append("-DDEFINING_HUD")
    cmd = [
        sdk / ("clang++" if cpp else "clang"),
        "-x",
        "c++" if cpp else "c",
        "-std=gnu++14" if cpp else "-std=gnu11",
        *flags,
        *flags2,
        "-c",
        f,
        "-o",
        name,
    ]
    r = sp.run(cmd, capture_output=True)
    (obj / (f.name + ".log")).write_bytes(r.stderr)
    if r.returncode:
        return None
    return name


with cf.ThreadPoolExecutor(8) as pool:
    objs = list(pool.map(compile_one, files))
print(len(files), objs.count(None), "failed")
if None in objs:
    sys.exit(1)
sp.run(
    [
        sdk / "clang++",
        *objs,
        "-o",
        out / "core.wasm",
        "-Wl,--allow-undefined,--export=FroggerWin32_GetQACheckpoints,--export=FroggerWin32_GetQAPlayableReached,--export=FroggerWin32_GetQALives,--export=FroggerWin32_GetQAFrogPos,--export=Option_page_current,--export=Game_map,--export=FroggerMacMenu,--export=FroggerMacPractice,--export=FroggerWin32_GetQAPauseMode,--initial-memory=268435456,-z,stack-size=16777216,--export=malloc,--export=free",
        "-lwasi-emulated-process-clocks",
    ],
    check=True,
)
