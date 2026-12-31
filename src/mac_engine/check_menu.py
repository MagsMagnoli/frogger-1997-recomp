"""Exercise AppKit actions, campaign write protection and timed interpolation."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
build = root / "build-native"


def run(directory, command, args, enhanced=False, fps=30, timed=False):
    env = dict(os.environ, ALSOFT_DRIVERS="null", FROGGER_TEST_HIDDEN="1")
    env.pop("FROGGER_ENHANCED", None)
    env.pop("FROGGER_TEST_COMMAND", None)
    ini = (root / "src/mac_engine/engine.ini").read_text()
    if enhanced:
        env["FROGGER_ENHANCED"] = "1"
        ini = subprocess.check_output(["bash", "src/mac_engine/enhanced.sh"], cwd=root, text=True)
    if command:
        env["FROGGER_TEST_COMMAND"] = str(command)
    if fps > 30:
        ini = ini.replace("interpolate_frames = 0", "interpolate_frames = 1")
        ini = ini.replace("target_render_fps = 60", f"target_render_fps = {fps}")
    (directory / "menu.ini").write_text(ini)
    report = directory / "menu.json"
    report.unlink(missing_ok=True)
    if timed:
        env["FROGGER_TEST_KEY"] = "82"
        duration = ["--qa-duration-ms", "9000"]
    else:
        duration = ["--smoke-test", "205", "--size", "640", "480"]
    result = subprocess.run(
        [build / "engine", "--ini", "menu.ini", "--disc", "disc.bin", "--windowed",
         *args, *duration, "--qa-report", report.name],
        cwd=directory, env=env, capture_output=True, text=True, timeout=30,
    )
    log = result.stdout + result.stderr
    assert result.returncode == 0, log
    data = json.loads(report.read_text())
    assert data["heap_ok"] and data["interp_balanced"], data
    if timed:
        print("Enhanced" if enhanced else "Classic", fps, round(data["frames_rendered"]/9, 2),
              "FPS,", data["logic_ticks"], "ticks", flush=True)
        assert data["playable_reached"] and 260 <= data["logic_ticks"] <= 275
        assert data["frames_rendered"] >= 9 * fps * 0.95
    else:
        action, state = map(int, re.search(r"menu command=(\d+) state=(\d+)", log).groups())
        print(args, command, action, state, flush=True)
        if "--boot-arcade" in args:
            assert not action and not (state & 192)
        elif command >= 30:
            assert action == command == state >> 8 and not state & 128
        else:
            assert action == command and state & 128 and "Cheat" in log
            assert command in (2, 3) or state & (1 << command)
            assert not (directory / "test.sav").exists()


with tempfile.TemporaryDirectory() as temp:
    directory = Path(temp)
    (directory / "disc.bin").symlink_to(build / "disc.bin")
    for cmd in [1, 2, 3, 4, 5, 30, 60, 120]:
        run(directory, cmd, ["--level-select"] if cmd in (2, 3) else ["--map", "24"],
            fps=120 if cmd == 30 else 30)
    run(directory, 1, ["--boot-arcade", "--players", "2"])
    for enhanced in (False, True):
        for fps in (60, 120):
            run(directory, None, ["--map", "24"], enhanced, fps, True)
