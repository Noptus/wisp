#!/bin/bash
# Runs only generated speech. No microphone, desktop clicks or screen capture.
set -euo pipefail
cd "$(dirname "$0")/.."
scripts/swift build -c release -j 4
bin="$(scripts/swift build -c release --show-bin-path)/Wisp"
mkdir -p .bench
"$bin" --check | tee .bench/commands.log
Benchmarks/playground/test.sh | tee .bench/playground.log
for speaker in Samantha Daniel; do python3 scripts/synthesize.py "$speaker"; done
python3 scripts/stress.py
run_batch() {
    local out=".bench/$1.log"
    shift
    /usr/bin/time -l "$bin" --replay "$@" > "$out" 2> "$out.time"
    "$bin" --score "$out"
    grep -v '^clip' "$out"
    grep 'maximum resident' "$out.time"
}
TDT=1 run_batch adaptive .bench/Samantha/*.wav .bench/Daniel/*.wav
for set in quiet pauses Thomas; do TDT=1 run_batch "$set" ".bench/$set/"*.wav; done
if [[ "${1:-}" == --compare ]]; then
    TDT=0 FIXED=1 run_batch realtime .bench/Samantha/*.wav
    TDT=1 FIXED=1 run_batch fixed .bench/Samantha/*.wav .bench/Daniel/*.wav
    "$bin" --download-v2
    TDT=2 run_batch english .bench/Samantha/*.wav .bench/Daniel/*.wav
fi
if [[ "${1:-}" == --compare ]]; then
    "$bin" --download-ultra
    TDT=ultra run_batch ultra .bench/Samantha/*.wav .bench/Daniel/*.wav
    if [[ -x "$HOME/Library/Application Support/WhisperMouse/speech/bin/python" ]]; then
        "$bin" --gpu-replay .bench/{Thomas,quiet,pauses}/*.wav > .bench/qwen.log
        "$bin" --score .bench/qwen.log
        tail -1 .bench/qwen.log
    fi
fi
