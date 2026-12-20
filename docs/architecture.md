# How a spoken command becomes input

WhisperMouse is a Swift Package Manager executable called `Wisp`. The [build script](../scripts/build.sh) packages it as the `WhisperMouse` executable inside a menu bar app. [App.swift](../Sources/Wisp/App.swift) owns the application lifecycle, microphone sessions, hotkeys, model loading and user feedback. [Settings.swift](../Sources/Wisp/Settings.swift) is the SwiftUI control surface.

## Speech and interruption

1. [Speech.swift](../Sources/Wisp/Speech.swift) uses AVFoundation to capture mono 16 kHz floating-point samples on a dedicated queue. A bounded asynchronous stream connects capture to one decoder per session. Overflow ends the session to avoid acting on a backlog.
2. The decoder uses frame energy, a noise estimate and the selected sensitivity to detect speech. A rolling buffer preserves the beginning of a word. FluidAudio streams the 160 ms Parakeet Realtime model. Its partial transcripts can interrupt the motor or start an Accessibility lookup for highlighting.
3. Conversation mode ends a command after a configurable quiet interval. Adaptive timing shortens the wait for brief controls and allows extra time after incomplete prefixes. Push-to-talk waits for release and captures a short tail. By default TDT v3 decodes the complete utterance. The streaming model can also finalize alone.
4. App forwards a final transcript once, suppressing a second action when an interrupt already fired. Practice mode sends the result to the walkthrough. Each consumer checks its session identifier before updating state. A new consumer waits for its predecessor before resetting the shared model.

The emergency hotkey takes a separate path. It calls the main-actor stop handler directly. The handler stops the motor, releases a synthetic drag, revokes pending approvals, cancels asynchronous work, forgets session context and requests microphone shutdown. Swift task cancellation is cooperative. A Core ML prediction may finish in the background. Results must still pass cancellation, session or generation checks before dispatch.

## Routing and execution

[Intent.swift](../Sources/Wisp/Intent.swift) normalizes a command, handles reserved phrases and expands an exact saved alias once. The grammar produces an array of typed `Action` values. It rejects unsupported steps or plans longer than four actions. The engine executes sequentially and stops at unresolved selections or approvals. There is no general-purpose planner or command interpreter.

| Layer | Responsibility |
|---|---|
| [Engine.swift](../Sources/Wisp/Engine.swift) | Owns active work, approval expiry, repeats, grid levels and candidate pages. It checks the active app and dispatches typed actions. |
| [Input.swift](../Sources/Wisp/Input.swift) | Registers Carbon hotkeys and observes manual input. It tags generated CGEvents, pairs key down/up events and runs a timer only during motion. Elapsed time determines distance. Fractional scroll deltas carry over to the next tick. |
| [Access.swift](../Sources/Wisp/Access.swift) | Walks a bounded part of the foreground Accessibility tree in an actor. It matches labels, common synonyms and near spellings. Before a click, it checks ownership, role, label, center movement and the live hit at the point. |
| [Context.swift](../Sources/Wisp/Context.swift) | Stores a bounded set of recent window contexts, ordered candidates, recent targets, navigation snapshots, prior actions and movement. A stored bookmark describes a target by label, role and bounds. Resolving a reference requires fresh controls. |
| [Overlay.swift](../Sources/Wisp/Overlay.swift) | Presents nonactivating panels that pass mouse input through to the active app. It converts global top-left screen points to each display’s local coordinates. |

A recent index can satisfy repeated queries for the same app and window geometry. Explicit number requests refresh it. App changes and several actions invalidate it. Large pages can outgrow the traversal budget. The cache is a hint, and a visible badge never guarantees a successful click.

## Optional screen analysis

If a named target has no Accessibility match and visual search is enabled, [Vision.swift](../Sources/Wisp/Vision.swift) uses ScreenCaptureKit to isolate the foreground window. Apple Vision recognizes text on demand. Bounding boxes are mapped from image coordinates to global screen points. This avoids including WhisperMouse’s own overlay windows.

If OCR fails and the user has enabled UI-Venus, the app starts [ground.py](../Resources/ground.py) in a private Python environment. It passes the image and target phrase over pipes. The worker loads local weights with remote model code disabled, downsizes the image and returns a point or no match. Swift accepts only coordinates in the normalized 0–1000 range. After confirmation, the app compares a new pixel crop against the original fingerprint and checks window ownership again. The worker is released on idle or memory pressure. Neither OCR text nor model output enters the voice parser.

## Extending the project

- **New phrase** · Add an example and expected plan to [commands.tsv](../Benchmarks/commands.tsv), update the parser and run the [checks](benchmarks.md). Prefer an alias if the action already exists.
- **New action** · Define a typed case. Decide whether it needs a scene, confirmation, a replay restriction and a cancellation check after each suspension. Test an app switch, a stale target and a rejected command.
- **New recognizer** · Keep the microphone and the final dispatch gate. Compare the candidate on the same recorded inputs, measuring false actions and endpoint delay separately. Do not mix synthetic results with live microphone results.
- **Future learning** · Keep demonstrations and training samples outside normal sessions. Require explicit opt-in, a preview and deletion controls before introducing any persistent recorder.

## GPU speech recheck

[SecondPass.swift](../Sources/Wisp/SecondPass.swift) sends ambiguous audio under ten seconds to a warmed [Qwen worker](../Resources/recognize.py) through standard input. A frame-energy threshold and minimum voiced duration precede this step. The worker sees mono samples and a boolean selecting a fixed command or number vocabulary. Neither app text nor the screen enters this prompt. The main decoder keeps listening. A new utterance, interruption, app switch, newer command or late result prevents dispatch.

The second pass may stop or pause, adjust active movement speed, toggle media playback or precision, change overlays or select a grid cell. It cannot confirm, learn, type, issue a named or numbered click or run a sequence. Practice accepts a wider set for feedback without dispatch. GPU speech can unload after 150 seconds outside listening or on memory pressure. The next session falls back to primary speech while it reloads.
