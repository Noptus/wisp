"""Build synthetic continuation probes for the offline --replay runner. No microphone."""
from array import array
from pathlib import Path
import subprocess
import wave

BASE = Path(__file__).resolve().parents[1] / ".bench" / "continuations"
RATE = 16000
FRAGMENTS = [
    ("open five", "in a new tab"),
    ("open it", "in a new tab"),
    ("click", "the blue button"),
    ("pause", "listening"),
    ("scroll down", "to the comments"),
]


def speech(voice, text):
    path = BASE / "fragments" / voice / (text + ".wav")
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        subprocess.run(["say", "-v", voice, "-r", "165", "-o", str(path),
                        "--data-format=LEI16@16000", text], check=True)
    with wave.open(str(path)) as clip:
        assert (clip.getframerate(), clip.getnchannels(), clip.getsampwidth()) == (RATE, 1, 2)
        samples = array("h", clip.readframes(clip.getnframes()))
    loud = [i for i, x in enumerate(samples) if abs(x) > 131]
    # Remove the synthesizer's trailing pause. Keep quiet edges on either side.
    return samples[max(0, loud[0] - 160):loud[-1] + 161]


def main():
    for voice in ["Samantha", "Daniel"]:
        for prefix, suffix in FRAGMENTS:
            left, right = speech(voice, prefix), speech(voice, suffix)
            for ms in [100, 300, 400, 600]:
                path = BASE / "clips" / voice / str(ms) / (prefix + " " + suffix + ".wav")
                path.parent.mkdir(parents=True, exist_ok=True)
                samples = left + array("h", [0]) * (RATE * ms // 1000) + right
                with wave.open(str(path), "wb") as clip:
                    clip.setparams((1, 2, RATE, 0, "NONE", ""))
                    clip.writeframes(samples.tobytes())


if __name__ == "__main__":
    main()
