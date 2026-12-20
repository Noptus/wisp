# Decisions on 20 December 2026

Inspected local shallow checkouts and GitHub release metadata before implementation. Revisions below identify the source inspected, releases are independent.

| Source | Revision · latest release · license | Decision |
|---|---|---|
| [OpenSkydive](https://github.com/Steelman-Labs/open-skydive) | 62e4c24 · no release returned · Apache-2.0 | app.py combines PySide, a Responses planner and Dexter. Avoid that planning round trip. |
| [Spacedive](https://github.com/abuzar0013/spacedive) | 0190333 · v0.1.0 · MIT | Computer.swift marks generated input, a useful pattern. LiveClient needs Gemini. |
| [Cursor Voice](https://github.com/cursorvoice/cursor-voice) | 7a9f6d8 · v0.8.1.0 · MIT | AXTree and ScreenCapture separate perception, but RealtimeClient requires OpenAI and the tool surface is too broad. |
| [FluidAudio](https://github.com/FluidInference/FluidAudio) | f63d74f · v0.18.7 · Apache-2.0 | StreamingEouAsrManager supports local directory loading, 160 ms chunks, incremental tokens and reset. Disable optional SwiftPM traits. |
| [AXorcist](https://github.com/openclaw/AXorcist) | 192906f · v0.2.5 · MIT | Element hierarchy and InputDriver are useful for general automation. A bounded read-only index with explicit field exclusions needs only a small subset of AX. |
| [MLX-VLM](https://github.com/Blaizzy/mlx-vlm) | 658fdab · v0.8.5 · MIT | generate/dispatch.py supports local image inference. Isolate Python and GPU allocation from voice. |
| [whisper.cpp](https://github.com/ggml-org/whisper.cpp) | c331e9c · v1.9.6 · MIT | stream.cpp reprocesses overlapping audio. A multilingual fallback candidate. |
| [WhisperKit](https://github.com/argmaxinc/WhisperKit) | 65e902c · v1.2.0 · MIT | AudioStreamTranscriber offers native mic streaming and hypothesis confirmation. Benchmark for French before adding another runtime. |

[Parakeet Realtime EOU](https://huggingface.co/FluidInference/parakeet-realtime-eou-120m-coreml) is English-only, lacks punctuation and has a separate NVIDIA Open Model License. Download just the compiled 160 ms graphs and vocabulary, about 224 MB. [TDT v3](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml) supports French under CC BY 4.0, with a larger 600M parameter encoder and different endpoint requirements.

For occasional screen pointing, [UI-Venus 1.5 2B MLX 6-bit](https://huggingface.co/mlx-community/UI-Venus-1.5-2B-6bit) (Apache-2.0) is a smaller Qwen3-VL option than BF16. [GUI-Owl 2B](https://huggingface.co/mPLUG/GUI-Owl-1.5-2B-Instruct) and [4B](https://huggingface.co/mPLUG/GUI-Owl-1.5-4B-Instruct) (MIT) target general multi-platform actions. [Offstage Ground v2](https://huggingface.co/exla-ai/offstage-macos-ground-v2-4b-mlx-8bit) (MIT) specializes the 4B model, but 4.8 GB of weights leaves less headroom on this already swapping Mini. Its published numbers use an M5 Max. [DeskMind Eyes](https://huggingface.co/deskmind/eyes-4b) (Apache-2.0) is another 4B point predictor. [Dexter-1](https://huggingface.co/SteelmanLabs/Dexter-1-0.8B) (Apache-2.0) predicts ongoing gestures, its own card warns of 700 ms or longer steps on Mac. Keep the pointer loop native. Treat all visual predictions as suggestions requiring human selection. No upstream app code or weights are vendored.

## Speech follow-up

The short-command comparison changed the design. Keep the 120M stream for interrupts. Use TDT v3 on each full utterance. On a pause, decode a provisional result early and discard it if new speech arrives. This lets a short “stop” finish faster than “click … twelve”. Compare [Ultra](https://huggingface.co/FluidInference/parakeet-ultra-coreml), English TDT v2 and Whisper against the [same test cases](benchmarks.md) before changing weights. Even a lower reported word error rate can hide a missed “stop”.

[Qwen3-ASR 1.7B](https://huggingface.co/mlx-community/Qwen3-ASR-1.7B-8bit) adds multilingual acoustic capacity at the cost of GPU memory. Use the 8-bit model on unclear speech with a small fixed command vocabulary or numbered choices. Only a narrow set of reversible controls can be recovered automatically. This keeps local browser control responsive and prevents the second decoder from escalating an ambiguous sound to a click. No screen content is used for speech prompts.
