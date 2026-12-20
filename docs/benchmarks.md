# Measurements from the development Mac

20 December 2026 · Mac mini M4, four performance and six efficiency cores, ten GPU cores, 16 GB unified memory, macOS 27.3 (26C62), Swift 6.4.4 Command Line Tools. The 3440 × 1440 display ran at 120 Hz. Other applications stayed open. CPU and GPU load varied during the experiments. These are engineering measurements on one machine.

## What was measured

The original [corpus](../Benchmarks/commands.tsv) had 156 distinct phrases, with 132 expected plans and 24 negatives. The continuation suite adds “scroll down to the comments”, for 157 current routing checks. “Correct” means the recognized utterance produced the expected typed plan. It can still be refused by the execution layer. A wrong nonempty plan is more serious than an unrecognized phrase. A background activation is any nonempty plan from a negative clip, including a stop. A search or dictation is scored after normalization. No replay drives the desktop.

The replay comparisons use synthetic voices. The six English voices are macOS speech synthesizers. Thomas is a French synthesizer asked to read English. It exaggerates some pronunciation differences and cannot predict recognition for a French-accented human speaker. The test phrases informed the command grammar. There is no independent population sample here.

## Written browser and desktop tasks

The [planner test](planner.md) measures interpretation and validation of fixed text. No microphone, network call or UI action is part of these scores. The release executable in Wisp Tasks ran the same [100 requests](../Benchmarks/tasks.tsv) sequentially on each local model with Guided selected. The first call can include startup. Each time includes creating choices, generating the answer, validating it and compiling an accepted plan to a bounded route. Ordinary commands bypass this model path.

| Guided run | Exact plans | Web | Desktop | Explicit refusals | p50 | p95 | Worst | Total |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| [Apple on-device](../Benchmarks/results/apple-guided.jsonl) | 97/100 | 82/84 | 8/8 | 7/8 | 502.2 ms | 716.3 ms | 947.6 ms | 51.74 s |
| [Qwen3 1.7B, 4-bit MLX](../Benchmarks/results/mlx-guided.jsonl) | 75/100 | 71/84 | 4/8 | 0/8 | 282.5 ms | 332.3 ms | 1354.4 ms | 29.30 s |

Apple matched 62 of 64 multi-step tasks. It interpreted reported speech as a command on row 10, skipped a jump to the bottom on row 45 and proposed an extra search on row 86. Validation rejected rows 10 and 86. The shorter plan on row 45 was valid but incomplete. This is one reason live suggestions require review. Qwen matched 49 of 64 multi-step tasks, including only two of eight cross-site comparisons. It failed to refuse any of the eight no-action inputs explicitly. The validator rejected four proposals and the model returned unusable output for the other four. Neither run produced a validated nonempty plan on a no-action input. There is no estimate of real microphone false activations from this test.

Guided is a hybrid. Swift supplies plausible operations, literal topic spans and ordering cues. The model picks an ordered list. Prompts and validation were tuned on this corpus, so these are regression results. A fresh set of human requests is needed to assess generalization. The published logs contain only these synthetic inputs and outputs. From the project root, run the following command to compare individual categories.

```sh
python3 scripts/task-report.py --common Benchmarks/results/*.jsonl
```

Separately, a direct text injection through the Apple planner opened the requested YouTube search in Comet. Inspection of the actual page confirmed “the roman empire” in the search field and matching video results. Qwen3 brought Calculator to the front. Those two smoke tests bypassed speech. They did not exercise the whole task set in live applications.

### One-click comparison on tasks 1–50

The installed test window ran **Compare all** through all six combinations, 300 trials in total. The six private reports agreed with the on-screen leaderboard, including the two Apple Guided misses. Each combination used the same first 50 requests. The MLX worker stayed warm between prompts, so startup costs appear in the first MLX row.

| Model | Prompt | Exact | p50 | p95 | Worst |
|---|---|---:|---:|---:|---:|
| Apple | Direct | 30/50 | 638.5 ms | 859.3 ms | 894.7 ms |
| Apple | Careful | 34/50 | 733.9 ms | 950.0 ms | 991.9 ms |
| Apple | Guided | 48/50 | 491.0 ms | 713.9 ms | 760.0 ms |
| Qwen3 | Direct | 9/50 | 433.4 ms | 638.4 ms | 1561.5 ms |
| Qwen3 | Careful | 32/50 | 776.4 ms | 909.6 ms | 938.2 ms |
| Qwen3 | Guided | 38/50 | 312.3 ms | 368.5 ms | 507.6 ms |

During the comparison, 153 roughly one-second samples of the window process and its immediate children reached a combined 1,374.5 MiB of resident memory during MLX inference. Sampling began after the first run started. It excludes the separate Apple model service and does not isolate GPU memory. The test stopped the Python worker at completion.

## Live browser checks

On 20 December 2026 the installed **Wisp Tasks 0.1.4** ran the [browser benchmark](planner.md#browser-test) with Guided on the M4 Mac mini. Both models generated fresh proposals for the same fixed phrases. An independent reference check withheld wrong plans before any dispatch. Scores include planning failures. Each full run evaluated 84 browser tasks and eight no-action prompts, skipping eight desktop tasks. The app checked each step in a visible WebKit window.

| Local sample pages | Browser states verified | Correct refusals | Withheld browser plans | Failed after dispatch |
|---|---:|---:|---:|---:|
| [AFM 3 Core Advanced](../Benchmarks/results/browser/apple-guided.jsonl) | 82/84 (97.6%) | 7/8 | 2 | 0 |
| [Qwen3 1.7B MLX](../Benchmarks/results/browser/mlx-guided.jsonl) | 71/84 (84.5%) | 0/8 | 13 | 0 |

Apple omitted the jump to the bottom on task 45 and proposed an extra search on task 86. On the negative tests, Swift caught one reported-speech proposal from Apple and four unsafe proposals from Qwen. Qwen returned unusable output on the other four. No negative test dispatched an action. This benchmark always withholds negative cases, so that last figure cannot estimate a real user's false activation rate.

| Model and measurement | Samples | p50 | p95 | Worst |
|---|---:|---:|---:|---:|
| Apple planning | 84 | 533.3 ms | 737.0 ms | 986.0 ms |
| Apple execution and verification | 82 | 88.7 ms | 194.8 ms | 251.2 ms |
| Apple combined | 82 | 660.8 ms | 876.4 ms | 1,036.0 ms |
| Qwen planning | 84 | 281.9 ms | 336.0 ms | 2,068.8 ms |
| Qwen execution and verification | 71 | 59.1 ms | 178.6 ms | 248.1 ms |
| Qwen combined | 71 | 365.5 ms | 494.2 ms | 2,083.5 ms |

Times use nearest-rank percentiles. Planning includes validation and the first call can include startup. Combined times sum planning and browser execution per attempted task. The two models attempted different subsets, so execution and combined times have different case mixes. They exclude fixture setup, pauses between tasks, speech, human approval and macOS Accessibility actions. Video trials check the chosen sample watch page without playback. Full screen expands the browser inside its own window. A pass in this controlled environment cannot establish performance in an arbitrary browser.

The [six public checks](../Benchmarks/results/browser/public-apple-guided.md) used the **Public sites…** button and Apple Guided. All six plans matched. Five outcomes passed. The YouTube search field showed “the roman empire” with matching video results. Wikipedia showed 10 numbered links and loaded the Antikythera mechanism article. GitHub loaded both the repository results and the homepage. Wisp stopped at Google's consent redirect. No consent was given. Combined time including network loads and the blocked redirect was 1,014.2 ms at p50 and 4,227.9 ms at p95 and worst. YouTube took 511.2 ms to plan and 1,620.0 ms to navigate and verify.

During development, the first local checker looked for a heading in the wrong container. The corrected checker requires a visible header and result cards. The first public run also flagged Wikipedia's canonical title dropping the initial article. The revised check requires a matching path and visible heading for this redirect. The public cases and local fixture were used during development. Treat these numbers as regression results.

Recompute the local table from the synthetic rows, without using a model or the network.

```sh
python3 scripts/browser-report.py Benchmarks/results/browser/*.jsonl
```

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

## Live Bluetooth input

Powerbeats Pro delivered the first buffer in 181.6 ms from one cold microphone start. The next 151 packet intervals had p50/p95/maximum of 20.00/20.15/20.31 ms. Measured from the end of the frame timestamp to the callback, 152 frames took 0.90/1.08/2.53 ms. This clock excludes unknown acoustic and Bluetooth buffering before the timestamp.

One real speaker completed all 50 practice prompts on 0.1.1. Parakeet TDT v3 and restricted Qwen rechecks matched **41 of 50** action plans. Nine failed, none were skipped. Background speech or noise was reported during the run, so a recorded response need not be the speaker's intended utterance. This prompted test had no negative control period, no measurement of false activations in normal conversation and no saved audio for rescoring. It precedes the correction and timing changes in 0.1.2.

| Estimated last speech frame to plan | n | p50 ms | p95 ms | Worst ms |
|---|---:|---:|---:|---:|
| All prompts | 50 | 323.9 | 1375.1 | 4787.4 |
| Matched only | 41 | 279.8 | 500.0 | 886.6 |
| Matched without a GPU repair | 39 | 277.9 | 484.8 | 500.0 |

35/50 prompts matched within 400 ms and 39/50 within 700 ms. No desktop action followed these prompts. The live process footprint sampled during this run was 82.6 MiB for Swift and 2.4 GiB for its GPU worker. Per-process peaks were 85.9 MiB and 3.2 GiB. System swap usage was 1815 MiB. An isolated sample cannot measure a swap rate. Individual reports remain outside the repository.

## Pauses within a phrase

Two local voices each read five pairs of fragments with added gaps of 100, 300, 400 and 600 ms. The two fragments were synthesized independently. The 0.1.1 decoder matched 14/40 whole plans, with 22 wrong nonempty plans. Protecting numbered openings and selected continuations and recognizing sentence punctuation improved this to 28/40, with 12 wrong nonempty plans. “Open five in a new tab” improved from 2/8 to 6/8. All ten 600 ms cases still split. With long deliberate pauses use push-to-talk. Neither these synthetic timings nor reinterpreting a saved transcript demonstrates a new live score.

~~~sh
python3 scripts/continuations.py
TDT=1 .build/release/Wisp --replay .bench/continuations/clips/*/*/*.wav > .bench/continuations.log
.build/release/Wisp --score .bench/continuations.log
~~~

## Installed 0.1.2 checks

The updated installed bundle passed all 157 typed commands, the 50-prompt scorecard and private-file checks, gesture simulation, 100 cancellation races, simulated readiness and URL validation. The separate WebKit fixture saw 192/192 expected activations in 12 shuffled trials. Two archived synthetic speech workflows using the same fixture yielded eight more expected activations. WebKit synthetic event dispatch through receipt took 0.18/1.04/6.47 ms (p50/p95/maximum).

| Decoder on the same 210 difficult synthetic clips | Correct plans | Wrong nonempty plans | Background activations | Estimated speech end to final, p50 / p95 / max (ms) |
|---|---:|---:|---:|---:|
| Parakeet TDT v3 | 141/162 | 2 | 0/48 | 272.9 / 490.4 / 559.2 |
| Add Qwen on unrecognized speech and allow early interrupts | 148/162 | 2 | 0/48 | 273.9 / 790.2 / 1089.4 |

Qwen provided seven accepted repairs in 45 rechecks. Recheck latency was 287.0/404.8/625.5 ms. The two wrong plans in the combined run came from “there” becoming a reference to the first result and “open Safari” becoming a target search. This test has no active motion and never clicks. The earlier combined replay scored the same but had a higher p95 of 887.1 ms. System load varied. Do not attribute that difference to the changes in the app.

## Adaptive endpoint sweep

The 210 difficult clips plus 40 continuation probes were replayed on the same installed build with only the base pause setting changed. These rows exclude Qwen. Timings use 164 clips shorter than one second. The longer suite includes deliberately split phrases, so its early endpoints cannot be treated as valid final latencies.

| Base pause | Exact plans | Wrong nonempty plans | Negative clips activated | Short p50 / p95 / max (ms) |
|---|---:|---:|---:|---:|
| 280 ms | 168/202 | 15 | 0/48 | 224.0 / 489.3 / 500.2 |
| 300 ms | 168/202 | 15 | 0/48 | 239.0 / 489.3 / 500.3 |
| 320 ms | 169/202 | 14 | 0/48 | 261.4 / 489.3 / 500.1 |

The shorter thresholds both created one extra final on the same “show numbers” clip. The existing 320 ms adaptive setting was retained. Recognized interruptions still use a separate path. Reproduce after preparing the clips above.

~~~sh
for delay in 280 300 320; do
  log=".bench/end-$delay.log"
  SILENCE="$delay" TDT=1 .build/release/Wisp --replay .bench/voices/*/*.wav .bench/{quiet,pauses,Thomas}/*.wav .bench/continuations/clips/*/*/*.wav > "$log"
  .build/release/Wisp --score "$log"
  tail -8 "$log"
done
~~~

## Native lab status

The first 0.1.0 lab attempt lost foreground focus. The second stopped at a check that combined the AXPress return code, sender and arrival time. The old diagnostic reported “Wrong button” for any of the three. It cannot establish that a different button fired. Version 0.1.2 tracks the exact sender, callback count and transport status. It never retries an unacknowledged press. The new signed bundle requires macOS Accessibility approval before this test can run. No native success or physical hotkey delivery can be inferred from replay.

## Limits of this run

There is no acoustic echo benchmark, physical hotkey timing, live voice-to-visible timing, measured frame rate, public-site session, multi-display field test or sleep/wake trial. The local goal executor uses a bounded grammar and readiness checks. It does not run a general-purpose LLM.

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
# With the menu app quit and synthetic clips generated by scripts/synthesize.py Samantha
scripts/live-test.sh --lab --controls "$PWD/.bench/Samantha"
```

The two live diagnostics require existing user approvals. The first samples three seconds of microphone timing without saving sound. The second brings an isolated test window forward, verifies 20 AX presses with AppKit redraw timing, and attempts 10 screen captures if authorized. It stops on a focus change. The optional --controls phase takes over the pointer for fixed commands in that same test window. It measures the app’s actual button callback, text value, scroll offset, pointer position and window frame. It checks speed changes and stops separately. Give it a few seconds without moving the mouse. Any physical takeover or loss of focus stops the test. Passing the clips folder adds a paced, fixed-phrase synthetic replay after the direct text trials. Use the standard benchmarks for unattended testing without any native actions.

For human evaluation use **50-command test** from the menu bar and choose **Start & save results**. Use **That was noise** for an unintended response, **Mark missed** for a silent miss and **Undo last** only to correct an accidental advance. The private report lists prompts, transcripts, results, false starts and timing. Repeat under ordinary browser playback with headphones and with speakers. Keep results separate for each input device, language, accent and distance. No training data is collected automatically.
