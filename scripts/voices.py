"""Additional short commands across macOS English voices. All audio stays under .bench."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess

root = Path(__file__).resolve().parents[1]
cases = [
    "stop", "freeze", "cancel", "there", "pause listening", "pause", "play", "click",
    "right click", "double click", "back", "scroll down", "scroll up", "faster", "slower",
    "move left", "move right", "show grid", "show numbers", "two", "six", "seven", "nine",
    "click twelve", "open Safari", "go to YouTube", "select the search bar",
    "yes", "confirm", "cancel the order", "please ask him to stop by tomorrow",
    "thanks for watching", "the number seven", "did you click that button", "the next tab is interesting",
]
voices = ["Karen", "Moira", "Rishi", "Tessa"]


def generate(pair):
    voice, phrase = pair
    folder = root / ".bench" / "voices" / voice
    folder.mkdir(exist_ok=True, parents=True)
    clip = folder / (phrase + ".wav")
    if not clip.exists():
        subprocess.run(["say", "-v", voice, "-r", "180", "-o", str(clip),
                        "--data-format=LEI16@16000", phrase], check=True)


if __name__ == "__main__":
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(generate, [(v, s) for v in voices for s in cases]))
    print(len(voices) * len(cases), "synthetic clips")

