"""Import the mixed-mode PC release locally. Requires FFmpeg with Escape 130."""
import argparse
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import wave

DEFAULT = Path.home() / "Library/Application Support/com.magsmagnoli.frogger.retro/Media"
MOVIES = ("HASLOGO", "INTRO", "OUTRO", "CREDITS")


def u32(data, offset):
    return struct.unpack_from("<I", data, offset)[0]


def sectors(disc, lba, count):
    disc.seek(lba * 2352)
    for _ in range(count):
        block = disc.read(2352)
        if len(block) != 2352:
            raise ValueError("Short sector")
        yield block[24:2072]


def directory(disc, lba):
    data = next(sectors(disc, lba, 1))
    pos = 0
    result = {}
    while pos < len(data) and data[pos]:
        if data[pos] < 34:
            raise ValueError("Short ISO directory record")
        name = data[pos+33:pos+33+data[pos+32]].split(b";")[0]
        result[name] = (u32(data, pos+2), u32(data, pos+10))
        pos += data[pos]
    return result


def import_disc(mds, output, ffmpeg):
    meta = mds.read_bytes()
    mdf = mds.with_suffix(".mdf")
    session = u32(meta, 80)
    if not meta.startswith(b"MEDIA DESCRIPTOR") or meta[session+10] != 35:
        raise ValueError("Expected the 32-track PC MDF/MDS release")
    table = u32(meta, session+20) + 3*80
    starts = [u32(meta, table+80*i+36) for i in range(32)]
    starts.append(mdf.stat().st_size // 2352)
    if starts != sorted(set(starts)) or starts[0] or starts[-1] > 400000:
        raise ValueError("Invalid audio track positions")
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output) as tmp, mdf.open("rb") as disc:
        staging = Path(tmp)
        pvd = next(sectors(disc, 16, 1))
        if pvd[:6] != b"\x01CD001":
            raise ValueError("Expected Mode 2 ISO data")
        video = directory(disc, directory(disc, u32(pvd, 158))[b"VIDEO"][0])
        for name in MOVIES:
            start, size = video[(name+".RPL").encode()]
            if not 0 < size <= 100_000_000:
                raise ValueError("Unexpected movie size")
            src = staging / (name+".rpl")
            with src.open("wb") as target:
                for part in sectors(disc, start, (size+2047)//2048):
                    target.write(part)
                target.truncate(size)
            dst = staging / (name+".mp4")
            subprocess.run([ffmpeg, "-nostdin", "-loglevel", "error", "-xerror",
                            "-i", str(src), "-c:v", "libx264", "-preset", "fast",
                            "-crf", "15", "-pix_fmt", "yuv420p", "-c:a", "aac",
                            "-b:a", "128k", "-movflags", "+faststart", str(dst)], check=True)
            src.unlink()
            print(name, dst.stat().st_size, flush=True)
        # LBA is INDEX 01. File offsets include the preceding pregap.
        for track in range(2, 33):
            start, end = starts[track-1:track+1]
            disc.seek(start*2352)
            raw = disc.read((end-start)*2352)
            if len(raw) != (end-start)*2352 or not any(raw):
                raise ValueError(f"Invalid track {track}")
            last = len(raw.rstrip(b"\x00"))
            with wave.open(str(staging / f"Track{track:02}.wav"), "wb") as wav:
                wav.setparams((2, 2, 44100, 0, "NONE", "PCM"))
                wav.writeframes(raw[:(last+3)//4*4])
        for path in staging.iterdir():
            path.replace(output / path.name)
        print("Imported 31 tracks and 4 videos into", output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mds", type=Path)
    parser.add_argument("--output", type=Path, default=DEFAULT)
    parser.add_argument("--ffmpeg", default=shutil.which("ffmpeg"))
    args = parser.parse_args()
    if not args.ffmpeg:
        parser.error("Pass --ffmpeg or install FFmpeg")
    import_disc(args.mds, args.output, args.ffmpeg)
