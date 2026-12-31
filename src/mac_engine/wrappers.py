"""Translate the imported C ABI. Guest addresses are offsets, handles are opaque."""

import re
from pathlib import Path

header = Path("build-native/core.h").read_text()
gl = Path("build-native/inc/PsyX/common/glad.h").read_text()
out = []
for result, name, args in re.findall(
    r"^(\w+) w2c_env_(\w+)\(struct w2c_env\*([^)]*)\);", header, re.M
):
    types = args.split(", ")[1:]
    params = "".join(", " + t + " a" + str(i) for i, t in enumerate(types))
    a = ["a" + str(i) for i in range(len(types))]
    if name in ("MacUploadPcTexture", "MacStageFlags"):
        continue
    if name.startswith(("FroggerSave_", "FroggerXA_")) and name not in (
        "FroggerXA_Init",
        "FroggerXA_SetDiscImage",
        "FroggerXA_SetRootDir",
    ):
        continue
    conversion = ""
    body = None
    if name == "SDL_CreateWindow":
        a[5] = (
            '(getenv("FROGGER_TEST_HIDDEN") ? (a5 & ~SDL_WINDOW_SHOWN)|SDL_WINDOW_HIDDEN : a5)'
        )
    if name.startswith("gl") and name != "gladLoadGL":
        proto = re.search(r"extern [^\n]*? " + name + r"\(([^)]*)\);", gl)[1].split(",")
        for i, ty in enumerate(proto):
            if "*" in ty:
                a[i] = f"ptr(a{i})"
        if name == "glVertexAttribPointer":
            a[5] = "(void*)(uintptr_t)a5"
        if name == "glGetString":
            conversion = "textref"
        if name == "glShaderSource":
            body = "shader(a0,a1,a2,a3);"
        if name == "glMapBuffer":
            body = "return mapbuffer(a0,a1);"
        if name in ("glPushDebugGroup", "glPopDebugGroup"):
            body = ""
    elif name.startswith(("SDL_", "al")):
        f = name.removeprefix("SDL_")
        handles = "CreateWindow CreateMutex GL_CreateContext GL_GetCurrentContext GL_GetCurrentWindow GameControllerOpen GameControllerGetJoystick CreateRGBSurfaceFrom alcGetCurrentContext alcOpenDevice alcCreateContext".split()
        strings = "GetDisplayName GetError GameControllerName GameControllerNameForIndex GetScancodeName HapticName alcGetString".split()
        if f in handles:
            conversion = "handle"
        if f in strings:
            conversion = "textref"
        if (
            f.startswith(("GetWindow", "SetWindow", "GameControllerGet", "alc"))
            or f
            in "DestroyWindow DestroyMutex GL_CreateContext GL_SwapWindow GameControllerClose GameControllerName JoystickInstanceID RestoreWindow FreeSurface".split()
        ):
            if f not in ("alcGetCurrentContext", "alcOpenDevice") and a:
                a[0] = "ref(a0)"
        if f == "SetWindowIcon":
            a[1] = "ref(a1)"
        ptrs = {
            "GetWindowBordersSize": "1234",
            "GetWindowSize": "12",
            "GetWindowPosition": "12",
            "GetDisplayBounds": "1",
            "GetDisplayUsableBounds": "1",
            "GetMouseState": "01",
            "CreateWindow": "0",
            "CreateRGBSurfaceFrom": "0",
            "PollEvent": "0",
            "SetHint": "01",
            "alcOpenDevice": "0",
            "alcCreateContext": "1",
            "alcIsExtensionPresent": "1",
            "alcGetIntegerv": "3",
            "alGenBuffers": "1",
            "alGenSources": "1",
            "alDeleteBuffers": "1",
            "alDeleteSources": "1",
            "alGetSourcei": "2",
            "alBufferData": "2",
        }
        for i in ptrs.get(f, ""):
            a[int(i)] = "ptr(a" + i + ")"
        special = {
            "GL_SwapWindow": "present(a0);",
            "PollEvent": "return inputEvent(a0);",
            "RWFromFile": "return 0;",
            "SaveBMP_RW": "return -1;",
            "GameControllerAddMappingsFromRW": "return 0;",
            "GetKeyboardState": "return keyboard(a0);",
            "GetCurrentDisplayMode": "return display(a0,a1,0);",
            "GetWindowDisplayMode": "return display(a0,a1,1);",
            "GetClosestDisplayMode": "memcpy(ptr(a2),ptr(a1),20);return a2;",
            "SetWindowDisplayMode": "return 0;",
            "WaitThread": "",
            "memcpy": "memcpy(ptr(a0),ptr(a1),a2);return a0;",
            "memset": "memset(ptr(a0),a1,a2);return a0;",
            "GL_SetAttribute": "return SDL_GL_SetAttribute(a0,a0==SDL_GL_CONTEXT_MAJOR_VERSION?4:a0==SDL_GL_CONTEXT_MINOR_VERSION?1:a1);",
            "alGetProcAddress": "return 0;",
            "alcIsExtensionPresent": "return 0;",
        }
        body = special.get(f)
    elif name == "gladLoadGL":
        body = "return 1;"
    elif name.startswith("Frogger"):
        body = "return 0;" if result != "void" else ""
    else:
        raise RuntimeError(name)
    if body is None:
        call = name + "(" + ",".join(a) + ")"
        if conversion:
            call = conversion + "(" + call + ")"
        body = ("return " if result != "void" else "") + call + ";"
    out.append(
        result
        + " w2c_env_"
        + name
        + "(struct w2c_env* ctx"
        + params
        + "){"
        + body
        + "}"
    )
Path("build-native/imports.inc").write_text("\n".join(out))
