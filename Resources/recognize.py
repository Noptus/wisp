"""Offline Qwen speech worker. One JSON request per line, memory only."""
import os
import sys
import json
import contextlib
import base64

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", HF_HUB_DISABLE_TELEMETRY="1",
                  DO_NOT_TRACK="1", TOKENIZERS_PARALLELISM="false")
channel = sys.stdout
with contextlib.redirect_stdout(sys.stderr):
    import numpy as np
    from mlx_audio.stt.utils import load_model
    model = load_model(sys.argv[1])
    # Fixed vocabulary only. No webpage tokens, AX values or screenshots in the speech prompt.
    base = ["stop", "cancel", "freeze", "there", "pause listening", "click", "double click",
            "right click", "play", "pause", "scroll down", "scroll up", "faster", "slower",
            "move left", "move right", "go back", "open Safari", "show grid", "show numbers",
            "show links", "show buttons"]
    numbers = "one two three four five six seven eight nine ten eleven twelve".split()
    for line in sys.stdin:
        reply = {}
        try:
            request = json.loads(line)
            audio = np.frombuffer(base64.b64decode(request["pcm"]), dtype="<f4")
            if len(audio) > 16000 * 19:
                raise ValueError()
            vocabulary = numbers + base[:7] if request.get("numbers") else base + numbers
            if len(audio) == 0:
                audio = np.zeros(16000, dtype=np.float32)
            peak = np.max(np.abs(audio))
            audio = audio * min(10, 0.82 / max(0.0001, float(peak)))
            result = model.generate(audio, language="English", hotwords=vocabulary,
                                    max_tokens=32, temperature=0.0, verbose=False)
            reply = {"text": result.text.strip()[:160]}
        except Exception as exc:
            print(type(exc).__name__, file=sys.stderr)
        print(json.dumps(reply), file=channel, flush=True)
