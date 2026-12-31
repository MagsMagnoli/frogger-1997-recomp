import re, subprocess, sys, os, json, concurrent.futures as cf
from pathlib import Path

root = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(root / "qa"))
from maps_retail import RETAIL_SP_MAPS

os.chdir(root / "build-native")


enhanced = "--enhanced" in sys.argv
ini = "enhanced.ini" if enhanced else "local.ini"
if enhanced:
    sys.argv.remove("--enhanced")
    os.environ["FROGGER_ENHANCED"] = "1"
    Path(ini).write_bytes(
        subprocess.check_output(["bash", "src/mac_engine/enhanced.sh"], cwd=root)
    )
else:
    os.environ.pop("FROGGER_ENHANCED", None)
completion = "--checkpoints" in sys.argv
if completion:
    sys.argv.remove("--checkpoints")


def run(entry):
    name = (
        entry.code
        + ("-enhanced" if enhanced else "")
        + ("-finish" if completion else "")
    )
    report = Path(name + ".json")
    report.unlink(missing_ok=True)
    args = f"./engine --ini {ini} --disc disc.bin --windowed --size 640 480 --map {entry.map_id} --smoke-test 190 --qa-report {name}.json --screenshot {name}.bmp".split()
    if completion:
        args = f"./engine --ini {ini} --disc disc.bin --windowed --size 320 240 --map {entry.map_id} --qa-script five_frog_complete --smoke-test 1050 --qa-report {name}.json".split()
    with open(name + ".log", "w") as out:
        try:
            r = subprocess.run(
                args,
                stdout=out,
                stderr=out,
                timeout=75,
                env=dict(
                    os.environ,
                    FROGGER_TEST_HIDDEN="1",
                    ALSOFT_DRIVERS="null",
                    FROGGER_TEST_KEY="0" if completion else "82",
                ),
            )
        except subprocess.TimeoutExpired:
            print(name, "timeout", flush=True)
            return False
    d = json.loads(report.read_text()) if report.exists() else {}
    positions = set(
        re.findall(r"live [0-9]+ (x=-?\d+ z=-?\d+)", Path(name + ".log").read_text())
    )
    # Jungle transitions into GAME_MODE_END_OF_GAME instead of the level summary.
    reached_end = (
        d.get("game_mode") == 12 if entry.code == "JUN1" else d.get("option_page") == 22
    )
    stats = re.search(
        r"PC texture uploads (\d+), upscaled (\d+)", Path(name + ".log").read_text()
    )
    textures_ok = bool(
        stats
        and int(stats[1])
        and (stats[2] == stats[1] if enhanced else stats[2] == "0")
    )
    ok = textures_ok and (
        (
            d.get("checkpoints") == 31 and reached_end
            if completion
            else len(positions) > 1
        )
        and r.returncode == 0
        and d.get("heap_ok")
        and d.get("playable_reached")
    )
    print(
        name, r.returncode, ok, d.get("checkpoints"), d.get("option_page"), flush=True
    )
    return ok


selected = [e for e in RETAIL_SP_MAPS if len(sys.argv) == 1 or e.code in sys.argv]
with cf.ThreadPoolExecutor(5 if completion else 3) as pool:
    passed = sum(pool.map(run, selected))
print("Passed", passed, "of", len(selected), flush=True)
if not selected or passed != len(selected):
    sys.exit(1)

# Only press Up. The ride must move the frog horizontally after input ends.
if not completion and any(e.code == "ORG1" for e in selected):
    for name, steps, frames in [
        ("ride", "." * 78 + "UU....." * 7, 298),
        ("traffic", "." * 28 + "UU.............." * 2, 275),
    ]:
        if enhanced:
            name += "-enhanced"
        with open(name + ".log", "w") as log:
            subprocess.run(
                f"./engine --ini {ini} --disc disc.bin --windowed --size 480 360 --map 24 --smoke-test {frames} --screenshot {name}.bmp".split(),
                env=dict(
                    os.environ,
                    FROGGER_TEST_HIDDEN="1",
                    ALSOFT_DRIVERS="null",
                    FROGGER_TEST_STEPS=steps,
                ),
                stdout=log,
                stderr=log,
                timeout=35,
                check=True,
            )
        positions = [
            tuple(map(int, row))
            for row in re.findall(
                r"live (\d+) x=(-?\d+) z=(-?\d+) lives=(\d+)",
                Path(name + ".log").read_text(),
            )
        ]
        start, x, z, lives = positions[0]
        end, a, b, left = positions[-1]
        if name.startswith("ride"):
            assert (
                abs(a - x) > 256
                and b > 0
                and left == lives
                and end > start + len(steps) + 20
            ), positions[-1]
        else:
            assert left == lives - 1 and (x, z) == (a, b), positions[-1]
        print(name, "passed", positions[-1])
