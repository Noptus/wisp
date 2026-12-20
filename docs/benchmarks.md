# Measurements from the development Mac

20 December 2026 · Mac mini M4, four performance and six efficiency cores, ten GPU cores, 16 GB unified memory, macOS 27.3 (26C62), Swift 6.4.4 Command Line Tools. The 3440 × 1440 display ran at 120 Hz. Other applications stayed open. CPU and GPU load varied during the experiments. These are engineering measurements on one machine.

## What was measured

The [corpus](../Benchmarks/commands.tsv) contains 156 distinct phrases, with 132 expected plans and 24 negatives. “Correct” means the recognized utterance produced the expected typed plan. It can still be refused by the execution layer. A wrong nonempty plan is more serious than an unrecognized phrase. A background activation is any nonempty plan from a negative clip, including a stop. A search or dictation is scored after normalization. No replay drives the desktop.

All voices below are synthetic. The six English voices are macOS speech synthesizers. Thomas is a French synthesizer asked to read English. It exaggerates some pronunciation differences and cannot predict recognition for a French-accented human speaker. The test phrases informed the command grammar. There is no independent population sample here.

## Choosing the primary decoder

| Primary recognition | Exact plans | Wrong nonempty | Background activations |
|---|---:|---:|---:|
| Realtime EOU alone, Samantha, fixed 320 ms | 110/132 | 2 | 1/24 |
| Realtime with TDT v3 final, same voice and threshold | 132/132 | 0 | 0/24 |
| TDT v2 English, Samantha and Daniel | 251/264 | 0 | 0/48 |
| Parakeet Ultra, same two voices | 256/264 | 0 | 0/48 |
| TDT v3 adaptive, same two voices | 261/264 | 0 | 0/48 |
| TDT v3 adaptive, Karen, Moira, Rishi and Tessa | 97/108 | 1 | 0/32 |

The last four voices use a separate set of 27 short commands and eight negatives at 180 words per minute. The first two use the full corpus at 165. The final-only comparison excludes early interrupts and GPU repairs. Archived model transcripts were rescored with the same parser. The first experiment missed isolated “Click”, “Back” and several numbers. Two clean voices were too optimistic. On one of the additional voices “Click” became “Plague” and “There” became “The first one”. Relative selection while moving now stops the motor and asks the user to repeat.

## Difficult speech

There are 70 clips, including 28 with seeded noise and quiet speech, 28 from Thomas and 14 with 250 ms inserted into a phrase. These contain 54 expected commands and 16 negatives.

| Recognizer | Exact plans | Background activations |
|---|---:|---:|
| Parakeet Ultra | 39/54 | 0/16 |
| Whisper large-v3-turbo, Metal, fixed English prompt | 41/54 | 0/16 |
| TDT v3 adaptive, 21/22 quiet, 14/22 Thomas, 9/10 pauses | 44/54 | 0/16 |
| Qwen3-ASR 1.7B 8-bit, all clips given to the model | 47/54 | 0/16 |

TDT misheard “Open Safari” as “Open so for each”, a target search. Qwen and Whisper received whole WAV clips. Neither result accounts for microphone startup or segmentation. Whisper took 25.70 seconds to load and 1,709 ms on the first clip. Qwen took 15.97 seconds for verification, worker creation and warmup in one run. The app can listen while Qwen loads.

## Latency

Times in milliseconds use nearest-rank percentiles. Values in the first table are from a development build with optimized FluidAudio, except the Qwen and Whisper comparison tools. Replay runs unpaced and feeds 20 ms blocks. The endpoint reference is the last sample with absolute amplitude above 0.004. Queue delay is modeled by subtracting 20 ms from the outstanding work per frame, flooring at zero, then adding measured compute. A speculative TDT pass starts at 180 ms of quiet. Continued speech discards it. Adding the entire inference duration to the silence interval would count work twice.

| Stage | n | p50 | p95 | Worst |
|---|---:|---:|---:|---:|
| Fixed 320 ms, silence after speech, Samantha | 156 | 323.19 | 335.94 | 339.00 |
| Fixed 320 ms, final frame including flush | 156 | 43.52 | 60.09 | 147.34 |
| Adaptive, TDT inference, Samantha and Daniel | 312 | 78.01 | 100.30 | 185.35 |
| Adaptive, audio after last speech sample | 312 | 259.75 | 477.06 | 496.69 |
| Adaptive, estimated endpoint plus remaining compute | 312 | 284.27 | 478.15 | 505.68 |
| Same estimate, clips under one second | 181 | 265.85 | 476.42 | 497.29 |
| Qwen alone, warm, including IPC | 70 | 345.69 | 433.81 | 462.32 |
| Whisper alone, warm, excluding first clip | 69 | 934.32 | 997.64 | 1023.39 |

The two runs had different machine load. The fixed path waits for the endpoint before final decoding. Incomplete or ambiguous utterances such as “Click … twelve” deliberately wait longer. The 400 ms end-of-speech to visible-response target remains unverified.

## Visual targeting

Eight offscreen AppKit windows covered light and dark themes, shuffled layouts and 1× and 2× rasterization at 800 × 480 points. Each OCR request included four lookups. Each visual-model request asked for one point, including absent controls. The smaller input experiment resized before IPC. The app caps the long edge at 576 in Python after IPC, so transfer costs can differ.

| Method | Hits | Absent suggestions | First ms | Warm n | p50 | p95 | Worst |
|---|---:|---:|---:|---:|---:|---:|---:|
| Apple Vision fast and ranking | 32/32 | 0/8 | 64 | 7 | 11.68 | 74.17 | 74.17 |
| Apple Vision accurate and ranking | 32/32 | 0/8 | 75 | 7 | 66.93 | 101.73 | 101.73 |
| UI-Venus 2B, original input | 16/16 | 1/4 | 5336 | 19 | 2150.96 | 2727.59 | 2727.59 |
| UI-Venus 2B, 576 px cap | 16/16 | 1/4 | 4344 | 19 | 707.53 | 1857.84 | 1857.84 |

UI-Venus suggested a point for a missing heart icon. All visual suggestions require explicit confirmation and a new pixel and ownership check. No real desktop capture is needed to reproduce this test.

## Installed release and combined speech

Release build from `585fa72`. The app verified the speech files, loaded the two primary models and registered all three shortcuts in 1.812 s on one installed launch with caches already populated. Qwen initialized separately. The Models pane reported all three ready. A warmed CLI run measured 103 ms for Realtime and 124 ms for TDT, excluding file verification. Core ML cache preparation during development sometimes took tens of seconds, including a 72 s TDT startup under load.

On the 312 clips from Samantha and Daniel the release combined path matched **263/264** commands, with no incorrect nonempty plans and 0/48 negative activations. It missed “Show grid and six” from one voice. It accepted two of 23 rechecks. Estimated endpoint plus remaining compute was 261.17/742.49/1057.53 ms (p50/p95/maximum), including the negatives. Primary final inference was 35.64/41.30/47.19 ms. Among the 181 clips shorter than one second the endpoint plus compute estimate was 242.39/687.72/1057.53 ms. These two voices are considerably easier than the next two sets.

The combined replay uses the same energy gate, pre-roll, partial interrupt policy, adaptive endpoint, TDT decoder, in-memory Qwen worker and restricted repair policy as the app. It simulates an idle desktop with no grid, aliases, moving pointer or pending confirmation. It does not model a changed screen, actual actions, or a new utterance arriving while Qwen is busy.

| 210 more difficult clips | TDT alone | With GPU recheck | Wrong nonempty with GPU | Background activations with GPU |
|---|---:|---:|---:|---:|
| Four additional English voices | 97/108 | 100/108 | 1 | 0/32 |
| Quiet, Thomas and inserted pauses | 44/54 | 48/54 | 1 | 0/16 |
| Total | 141/162 | 148/162 | 2 | 0/48 |

The GPU rechecked 45 of 210 clips. Seven became accepted commands. The first combined trial triggered four early stops from the opening word in “cancel the order”. The revised replay waits for the full phrase when idle and produced zero false activations on these negatives. While automation is active, interrupt words still stop the motor before a longer sentence finishes. Use `ACTIVE=1` with `COMBINED=1` to exercise this tradeoff. An incorrect but valid primary plan bypasses repair. Never use these scores as a guarantee against unintended actions.

| Release replay stage | n | p50 ms | p95 ms | Worst ms |
|---|---:|---:|---:|---:|
| First partial from clip start, when emitted | 130 | 544.94 | 864.84 | 1024.87 |
| TDT final inference | 210 | 37.54 | 91.45 | 148.73 |
| Silence to endpoint | 210 | 267.25 | 489.88 | 496.31 |
| GPU rechecks including IPC | 45 | 322.62 | 467.76 | 680.90 |
| Estimated speech end to final result, including rechecks | 210 | 279.26 | 887.07 | 1151.17 |
| Same estimate, clips under one second | 164 | 266.77 | 887.07 | 1123.77 |
| Push-to-talk release simulation, TDT only, four extra voices | 140 | 153.87 | 164.59 | 169.68 |
| Push-to-talk final frame including flush | 140 | 39.21 | 44.59 | 47.95 |

The push-to-talk simulation ends each clip 105 ms after the last above-threshold sample, rounded up to a 20 ms boundary. It matched 97/108 commands and triggered 0/32 negatives. The physical key, device startup, Bluetooth packet delays and microphone capture are excluded. The difficult-set latency includes background phrases that legitimately produce no command.

## Execution and cancellation

| Release check | n | p50 ms | p95 ms | Worst ms |
|---|---:|---:|---:|---:|
| Parser, 20 repetitions per phrase | 3120 | 0.013 | 0.040 | 2.517 |
| Cached matching across 181 simulated controls | 100 | 1.798 | 3.004 | 4.108 |
| Stop simulated motion and release drag | 300 | 0.002 | 0.002 | 0.012 |
| WebKit synthetic event dispatch through receipt | 192 | 0.189 | 0.894 | 2.046 |

Typed routing passed 156/156. All 100 cancellation races discarded delayed work. The native tests also check interruption across foreground transitions, stale approval, scene expiry, changed layout, directional correction, bounded comment search, per-window movement and safe spelling. These isolated checks exclude physical hotkey delivery, WindowServer latency and time to the first visible frame.

The [WebKit runner](../Benchmarks/playground/Playground.swift) uses the command parser, ranking and context logic with a DOM adapter. It passed 325 checks across 12 randomized trials with 11 unique orders, verifying 192 control activations through the page’s receipt. A second test consumed actual offline final transcripts from both English voices. It validated 24 checks with eight additional activations for focus, spoken search, second result, Back, “the other one”, a number and a link list. It exposed a leading-article mismatch in the local page, which was fixed and retested. Motion and pause in that test are checked as typed plans. The runner does not use a system-wide Accessibility click.

## Memory and CPU

The release push-to-talk replay reported 508,067,840 bytes maximum RSS via `/usr/bin/time -l`. A separate Qwen all-clip run reported 2,637,365,248 bytes, and Whisper reported 1,945,567,232. For the installed app, `vmmap -summary` showed 59.3 MiB physical footprint for Swift, with a 72.9 MiB peak. The Qwen worker showed 2.4 GiB physical footprint, with a 3.2 GiB peak. UI-Venus alone peaked near 3.5 GiB with smaller images. These separate peaks are not a simultaneous measurement. Avoid retaining both workers on a busy 16 GB machine.

In 25 settled half-second samples with the microphone off, Swift and its child reported 188.08 MiB summed RSS and 0.0% CPU at the displayed precision for p50, p95 and maximum. RSS excludes much of the Metal and compressed memory visible in the footprint. Whole-device GPU utilization was 22/24/24%. System-wide free memory was 48% by `memory_pressure -Q`. Swap remained at 1825 MiB. During an earlier interval with two copies of the speech runtime and model startup, machine-wide GPU reached 100% and swap rose from 1021 to 1841 MiB. This stress interval cannot be attributed to one app. The optional speech worker exited after the idle timeout. In 25 further samples, RSS was 55.19/55.25/55.25 MiB, CPU rounded to zero, and swap was unchanged at 2239 MiB. The machine was under variable load throughout the comparisons. A longer single-instance session is needed to evaluate swapping in daily use.

## Limits of this run

The installed build reported that macOS had not approved the microphone, Accessibility or screen capture. Live diagnostics stopped before recording frames or sending events. There is no human recording or measured Bluetooth speech accuracy, acoustic echo test, live AX traversal, capture latency, voice-to-visible timing, measured frame rate, public-site session, multi-display field test or sleep/wake trial. There is no general LLM reasoning pipeline to benchmark. The deterministic multi-step grammar is included in the parser checks. Use the local drill before relying on voice control.

## Reproduce

From the repository after installing the app and models, run the following commands separately. Benchmark logs, voices and generated clips stay under the ignored `.bench` directory.

```sh
scripts/bench.sh
scripts/bench.sh --compare
scripts/visual-bench.sh
python3 scripts/profile.py 25
```

The standard speech benchmark requires the macOS voices named above. Comparison mode additionally retrieves TDT v2 and Ultra. The GPU path is exercised when installed with `scripts/speech.sh`. For the independent Whisper test, run `python3 scripts/whisper_compare.py --setup` once and then `python3 scripts/whisper_compare.py`. Use `scripts/vision.sh` before the optional visual model test. The original high-resolution result predates the new worker cap. Run one copy of the app for profiling. Use `vmmap -summary PID` to distinguish physical footprint from RSS.

```sh
TDT=1 COMBINED=1 .build/release/Wisp --replay .bench/{Samantha,Daniel}/*.wav > .bench/english-final.log
.build/release/Wisp --score .bench/english-final.log
SPEECH_REPLAY=.bench/english-final.log Benchmarks/playground/test.sh
scripts/live-test.sh --mic-test
scripts/live-test.sh --lab
```

The two live diagnostics require existing user approvals. The first samples three seconds of microphone timing without saving sound. The second brings an isolated test window forward, verifies 20 AX presses with AppKit redraw timing, and attempts 10 screen captures if authorized. It stops on a focus change. The normal benchmarks do neither.

For human evaluation, use **Start → Practice without controlling other apps → Short command drill** at the intended distance. Record counts of matches, repeats, silent misses and unintended activations. Repeat under ordinary browser playback with headphones and with speakers. Keep results separate for each input device, language, accent and distance. No training data is collected automatically.
