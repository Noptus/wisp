"""One local MLX language model, fixed JSON transport. No tools, network or actions."""
import contextlib
import json
import os
import sys

os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                  HF_HUB_DISABLE_TELEMETRY="1", DO_NOT_TRACK="1")
out = sys.stdout
with contextlib.redirect_stdout(sys.stderr):
    from mlx_lm import load, generate
    from mlx_lm.sample_utils import make_sampler
    model, tokenizer = load(sys.argv[1])
    sampler = make_sampler(temp=0.0)
    for line in sys.stdin:
        reply = {}
        try:
            request = json.loads(line)
            messages = [
                {"role":"system","content":request["instructions"]},
                {"role":"user","content":request["input"]},
            ]
            tokens = tokenizer.apply_chat_template(messages, tokenize=True,
                        add_generation_prompt=True, enable_thinking=False)
            result = generate(model, tokenizer, prompt=tokens, max_tokens=125,
                              sampler=sampler, verbose=False).strip()
            parsed = json.loads(result)
            if set(parsed) == {"steps"} and isinstance(parsed["steps"],list):
                reply = parsed
        except Exception as exc:
            print(type(exc).__name__, file=sys.stderr)
        print(json.dumps(reply, ensure_ascii=False), file=out, flush=True)
