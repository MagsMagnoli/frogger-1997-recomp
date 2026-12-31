"""Drive the actual level stack, start Retro 1, and check PC controls."""

from pathlib import Path
import json
import os
import subprocess
import struct

root = Path(__file__).resolve().parents[2]
build = root / "build-native"


def run(name, args, frames, keys, enhanced=False):
    report = build / (name + ".json")
    report.unlink(missing_ok=True)
    env = dict(
        os.environ,
        ALSOFT_DRIVERS="null",
        FROGGER_TEST_HIDDEN="1",
        FROGGER_TEST_MENU=keys,
    )
    env.pop("FROGGER_ENHANCED", None)
    ini = "local.ini"
    if enhanced:
        env["FROGGER_ENHANCED"] = "1"
        ini = "enhanced.ini"
        (build / ini).write_bytes(
            subprocess.check_output(["bash", "src/mac_engine/enhanced.sh"], cwd=root)
        )
    with (build / (name + ".log")).open("w") as log:
        subprocess.run(
            [
                "./engine",
                "--ini",
                ini,
                "--disc",
                "disc.bin",
                "--windowed",
                "--size",
                "640",
                "480",
                *args,
                "--smoke-test",
                str(frames),
                "--qa-report",
                report.name,
                "--screenshot",
                name + ".bmp",
            ],
            cwd=build,
            env=env,
            timeout=60,
            stdout=log,
            stderr=log,
            check=True,
        )
    result = json.loads(report.read_text())
    assert result["heap_ok"]
    print(
        name,
        result["option_page"],
        result["lives"],
        result["pause_mode"],
        result["frog0_z"],
        flush=True,
    )
    return result


preview = "." * 105 + "EEE"
play = preview + "." * 100 + "EEE"
info = run("level-preview", ["--level-select"], 190, preview)
assert info["option_page"] == 11
game = run("level-start", ["--level-select"], 460, play)
assert game["option_page"] == 21 and game["playable_reached"] and game["lives"] == 7
pause = run("pc-pause", ["--map", "24"], 175, "." * 150 + "PPP")
assert pause["pause_mode"] != 0
jump = run("pc-hop", ["--map", "48"], 175, "." * 150 + "EEE")
assert jump["pause_mode"] == 0 and jump["frog0_z"] == -1152

# At this animation frame the left cog previously wrapped across VRAM.
# The interior should be smooth bronze, with no black or bright lava specks.
for enhanced in (False, True):
    name = "volcano-cog" + ("-enhanced" if enhanced else "")
    run(name, ["--map", "54"], 175, "", enhanced)
    bmp = (build / (name + ".bmp")).read_bytes()
    start = struct.unpack_from("<I", bmp, 10)[0]
    assert struct.unpack_from("<iiHH", bmp, 18) == (640, 480, 1, 24)
    outliers = 0
    for y in range(245, 273):
        for x in range(140, 190):
            i = start + 3 * ((479 - y) * 640 + x)
            if not 45 <= max(bmp[i : i + 3]) <= 195:
                outliers += 1
    assert outliers < 20, (name, outliers)
