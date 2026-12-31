"""Exercise two consecutive Arcade handoffs with one keyboard."""

import os
from pathlib import Path
import re
import subprocess

root = Path(__file__).resolve().parents[2]
for enhanced in (False, True):
    env = dict(
        os.environ,
        FROGGER_TEST_HIDDEN="1",
        ALSOFT_DRIVERS="null",
        FROGGER_TEST_STEPS="." * 45 + "UU........." * 50,
    )
    env.pop("FROGGER_ENHANCED", None)
    ini = "local.ini"
    if enhanced:
        env["FROGGER_ENHANCED"] = "1"
        ini = "enhanced.ini"
        (root / "build-native" / ini).write_bytes(
            subprocess.check_output(["bash", "src/mac_engine/enhanced.sh"], cwd=root)
        )
    proc = subprocess.run(
        [
            "./engine",
            "--boot-arcade",
            "--players",
            "2",
            "--ini",
            ini,
            "--disc",
            "disc.bin",
            "--windowed",
            "--size",
            "640",
            "480",
            "--smoke-test",
            "500",
        ],
        env=env,
        cwd=root / "build-native",
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
        timeout=60,
    )
    swaps = re.findall(r"Player (\d+) up, lives (\d+/\d+)", proc.stdout)
    if proc.returncode or swaps[:2] != [("2", "2/3"), ("1", "2/2")]:
        raise SystemExit(proc.stdout)
    print(ini, swaps)
