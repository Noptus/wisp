"""Replay the synthetic stress suite with Whisper large-v3-turbo F16 on Metal.

From the repo root, after scripts/bench.sh has built Wisp and generated the clips
    python3 scripts/whisper_compare.py --setup
    python3 scripts/whisper_compare.py

Only --setup needs network access and uv. It downloads the pinned MIT-licensed
ggml-org/whisper.cpp source and ggerganov/whisper.cpp weights (1.62 GB), plus
local build tools under .research. Use --short for the 256-step experiment.
Timings cover whole-clip recognition, excluding capture and endpointing.
"""
import argparse
import hashlib
import math
import os
from pathlib import Path
import struct
import subprocess
import sys
import wave

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / ".research" / "whisper-eval"
SOURCE = CACHE.parent / "whisper.cpp"
BUILD = CACHE / "build"
BENCH = ROOT / ".bench"
MODEL = CACHE / "ggml-large-v3-turbo.bin"
REV = "c331e9ca30b539cb5104150cabd654b6d6cd011c"
WEIGHTS = "5359861c739e955e79d9a303bcbc70fb988958b1"
SHA256 = "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"


def run(*command, **kwargs):
    return subprocess.run(command, cwd=CACHE, check=True, **kwargs)


def verify(path):
    digest = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != SHA256:
        sys.exit(f"SHA-256 mismatch for {path}")


def prepare():
    if not SOURCE.exists():
        run("git", "init", "-q", SOURCE)
        run("git", "-C", SOURCE, "fetch", "--depth=1", "https://github.com/ggml-org/whisper.cpp.git", REV)
        run("git", "-C", SOURCE, "checkout", "--detach", REV)

    run("uv", "venv", "--allow-existing", "--python", "3.12", ".venv")
    run("uv", "pip", "install", "--python", ".venv/bin/python", "cmake==3.31.10", "ninja==1.13.2")
    if not MODEL.exists():
        part = MODEL.with_suffix(".part")
        run("curl", "-fsSL", "--retry", "3", "-o", part,
            f"https://huggingface.co/ggerganov/whisper.cpp/resolve/{WEIGHTS}/{MODEL.name}")
        verify(part)
        part.replace(MODEL)
    else:
        verify(MODEL)


def check_source():
    if not SOURCE.is_dir() or not MODEL.is_file():
        sys.exit("Run python3 scripts/whisper_compare.py --setup first")
    rev = run("git", "-C", SOURCE, "rev-parse", "HEAD", capture_output=True, text=True)
    if rev.stdout.strip() != REV:
        sys.exit(f"Expected {SOURCE} at {REV}. Existing checkout left untouched.")
    run("git", "-C", SOURCE, "diff", "--quiet", "HEAD", "--")


def compile_helper():
    if not (BUILD / "src/libwhisper.a").exists():
        sys.exit("Missing Whisper libraries. Run --setup first.")
    ggml = BUILD / "ggml/src"
    run("clang++", "-std=c++17", "-O3", "-I", SOURCE / "include", "-I", SOURCE / "ggml/include",
        Path(__file__).resolve().with_suffix(".cpp"), "-o", "compare",
        BUILD / "src/libwhisper.a", ggml / "libggml.a", ggml / "libggml-cpu.a",
        ggml / "ggml-metal/libggml-metal.a", ggml / "ggml-blas/libggml-blas.a", ggml / "libggml-base.a",
        "-framework", "Accelerate", "-framework", "Foundation", "-framework", "Metal", "-framework", "MetalKit")


def frame(path):
    with wave.open(str(path)) as clip:
        if (clip.getnchannels(), clip.getsampwidth(), clip.getframerate()) != (1, 2, 16000):
            sys.exit(f"Expected 16 kHz mono PCM16 in {path}")
        n = clip.getnframes()
        data = clip.readframes(n)
        if n > 16 * 16000 or len(data) != 2 * n or any(c in path.stem for c in "\t\r\n"):
            sys.exit(f"Invalid test clip {path}")
        return (path.stem + "\n").encode() + struct.pack("<I", n) + data


def replay(short):
    wisp = ROOT / ".build/release/Wisp"
    groups = ["Thomas", "quiet"] if short else ["Thomas", "quiet", "pauses"]
    sets = {group: sorted((BENCH / group).glob("*.wav")) for group in groups}
    if not wisp.is_file() or not all(sets.values()):
        sys.exit("Run scripts/bench.sh first to build Wisp and generate the replay corpus")
    prefix = "whisper-short" if short else "whisper"
    log = BENCH / f"{prefix}.log"
    clips = [p for paths in sets.values() for p in paths]
    with log.open("wb") as stream:
        result = run("/usr/bin/time", "-l", "./compare", "256" if short else "0",
                     input=b"".join(map(frame, clips)), stdout=subprocess.PIPE, stderr=stream)
    outputs = result.stdout.decode().splitlines(keepends=True)
    times = []
    for line in log.read_text().splitlines():
        if line.startswith("time\t"):
            times.append(float(line.split("\t")[2]))
        if line.startswith("load\t") or "maximum resident set" in line or "peak memory" in line:
            print(line)
    if len(times) != len(clips) or len(outputs) != len(clips) or len(times) < 2:
        sys.exit(f"Incomplete run. Inspect {log}")
    warm = sorted(times[1:])
    quantiles = [warm[math.ceil(q * len(warm)) - 1] for q in (0.50, 0.95, 1)]
    print("First clip (ms)", times[0], "warm n", len(warm), "p50 p95 max (ms)", *quantiles, flush=True)
    for group, paths in sets.items():
        out = BENCH / f"{prefix}-{group}.tsv"
        out.write_text("".join(outputs[:len(paths)]))
        del outputs[:len(paths)]
        subprocess.run([wisp, "--score", out], cwd=ROOT, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--setup", action="store_true", help="Download and build the comparison dependencies")
    mode.add_argument("--short", action="store_true", help="Try a reduced audio context on Thomas and quiet")
    args = parser.parse_args()
    CACHE.mkdir(parents=True, exist_ok=True)
    for var, folder in (("UV_CACHE_DIR", "uv-cache"), ("TMPDIR", "tmp"), ("CLANG_MODULE_CACHE_PATH", "clang-cache")):
        path = CACHE / folder
        path.mkdir(exist_ok=True)
        os.environ[var] = str(path)
    if args.setup:
        prepare()
        check_source()
        os.environ["PATH"] = str(CACHE / ".venv/bin") + os.pathsep + os.environ["PATH"]
        run("cmake", "-S", SOURCE, "-B", BUILD, "-G", "Ninja", "-DCMAKE_BUILD_TYPE=Release",
            "-DWHISPER_BUILD_TESTS=OFF", "-DWHISPER_BUILD_EXAMPLES=OFF", "-DBUILD_SHARED_LIBS=OFF",
            "-DGGML_METAL=ON", "-DGGML_METAL_EMBED_LIBRARY=ON", "-DGGML_CCACHE=OFF")
        run("cmake", "--build", BUILD, "--parallel", "3", "--target", "whisper")
    else:
        check_source()
        verify(MODEL)
        compile_helper()
        replay(args.short)
