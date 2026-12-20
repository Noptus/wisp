# Apple’s on-device model in Wisp

On **20 December 2026**, the development Mac mini (M4, 16 GB, macOS 27.3 build 26C62) reported **AFM 3 Core Advanced**, available, with an **8,192-token context window**. This came from a runtime check of `SystemLanguageModel.default`. The earlier [planner logs](benchmarks.md#written-browser-and-desktop-tasks) identify the backend as Apple without recording the variant.

Wisp uses this model to interpret text. If “click” disappears from the transcript or “stop” comes through as another word, start with the [microphone test](troubleshooting.md#the-50-command-test). The Apple planner receives text after speech recognition finishes.

## Check your Mac

Run this with the [Wisp Tasks](planner.md#install-just-the-test-window) launcher installed. For the main app, substitute `WhisperMouse.app` for `Wisp Tasks.app`.

```sh
wisp="$HOME/Applications/Wisp Tasks.app/Contents/MacOS/WhisperMouse"
"$wisp" --model-info
```

With a macOS 27 SDK build on macOS 27 or later, Wisp reads [`variant.displayName`](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/variant-swift.struct) and `contextSize` when the model is available. The original Swift probe works independently of Wisp with the macOS 27 SDK and matching toolchain.

```sh
swift -e 'import FoundationModels; let m=SystemLanguageModel.default; print(m.isAvailable,m.variant,m.contextSize)'
```

Apple’s [compatibility and availability guide](https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models) lists Core Advanced for M3 and later Macs with at least 12 GB of unified memory on macOS 27. Other supported Macs can have Core. Both variants can report an 8K window, so use the variant to identify them. macOS supplies one version at a time and may update it. Apps cannot pin a particular checkpoint. On macOS 26, Wisp reports a generic Apple model name. If the model is unavailable after an OS update, allow time for asset preparation and check again.

## Model card for this integration

- **Architecture.** Apple’s [third-generation technical overview](https://machinelearning.apple.com/research/introducing-third-generation-of-apple-foundation-models) describes a sparse model with 20 billion parameters and 1–4 billion active depending on the request. Those figures do not tell us how much RAM Wisp uses. This integration card draws on that overview and developer documentation. A separate Apple-issued card for AFM 3 Core Advanced could not be verified. Apple’s [2025 technical report](https://arxiv.org/abs/2507.13575) covers an earlier generation.
- **Input and privacy.** [LocalPlanner](../Sources/Wisp/LocalPlanner.swift) starts a fresh session with Apple’s [on-device model](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel). It supplies instructions, a schema and the current request. Screen contents, benchmark answers and past conversations stay outside the prompt. Wisp makes no Private Cloud Compute request. An approved web search still discloses its query to the destination.
- **Output and limits.** Wisp accepts up to 400 input characters, uses greedy decoding and caps responses at 150 tokens. The [context budget](https://developer.apple.com/documentation/foundationmodels/managing-the-context-window) also has to fit instructions, schema and input. Apple warns that a [response cap](https://developer.apple.com/documentation/foundationmodels/generationoptions/maximumresponsetokens) can cut generation short without an error.
- **Authority.** Common voice commands bypass the planner. For eligible unmatched final transcripts, Automatic prefers Apple and can use local MLX if Apple is unavailable. Swift offers [candidate operations](../Sources/Wisp/ToolPalette.swift). Apple’s [guided generation](https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation) constrains the response to zero to four steps. The model can still omit or misorder steps. Wisp [validates the proposal](../Sources/Wisp/TaskPlan.swift), checks the active window and [asks for review](../Sources/Wisp/ReviewedPlan.swift). Say “Confirm action” only if the complete sequence is right.

## Experiments worth running next

1. **Check completeness.** The [100-task run](benchmarks.md#written-browser-and-desktop-tasks) included a valid plan that omitted a requested jump to the bottom. Test a Swift check for explicit clauses missing from the proposal. Score incomplete plans, false activations and unnecessary refusals separately on fresh paraphrases and reported speech.
2. **Reduce decoding work.** Compare full operation strings with short constrained IDs mapped back to the same Swift candidates. Check exact matches and p50/p95 latency on both [test sets](planner.md#compare-runs). Test [prewarming](https://developer.apple.com/documentation/foundationmodels/languagemodelsession/prewarm%28promptprefix%3A%29) separately, only when a request is likely at least a second ahead. Never delay a command to prewarm.
3. **Retest after OS updates.** Record the variant, OS build, prompt revision and context size with each run. Follow Apple’s [prompt migration guidance](https://developer.apple.com/documentation/foundationmodels/updating-prompts-for-new-model-versions). Before adding a French planner, check [locale support](https://developer.apple.com/documentation/foundationmodels/systemlanguagemodel/supportslocale%28_%3A%29) and test the French command parser and candidate list independently.
