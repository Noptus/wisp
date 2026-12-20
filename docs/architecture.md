# How a spoken command becomes input

WhisperMouse is a Swift Package Manager executable called `Wisp`. The [build script](../scripts/build.sh) packages it as the `WhisperMouse` executable inside a menu bar app. [App.swift](../Sources/Wisp/App.swift) owns the application lifecycle, microphone sessions, hotkeys, model loading and user feedback. [Settings.swift](../Sources/Wisp/Settings.swift) is the SwiftUI control surface.

## Speech and interruption

1. [Speech.swift](../Sources/Wisp/Speech.swift) uses AVFoundation to capture mono 16 kHz floating-point samples on a dedicated queue. A bounded asynchronous stream connects capture to one decoder per session. The consumer splits packets into 20 ms frames, including larger packets from Bluetooth devices. Overflow or a frame more than one second behind ends the session.
2. The decoder uses frame energy, a noise estimate and the selected sensitivity to detect speech. Once input is running, a rolling 200 ms buffer helps preserve word onsets. FluidAudio streams the 160 ms Parakeet Realtime model. Its partial transcripts can interrupt automation or start an Accessibility lookup for highlighting. When idle, the app waits for the full phrase before treating “cancel” or “stop” as an interrupt. A listening pause is always available.
3. By default Parakeet TDT v3 decodes the complete utterance. Push-to-talk waits for release, captures at least 105 ms more audio to accommodate delayed packets and flushes the last partial frame. Conversation mode waits for a configurable quiet interval. The streaming model can also finalize alone.
4. The app suppresses duplicate dispatch after a partial interrupt. A command belongs to the app that had focus at speech onset. Switching away and back invalidates the utterance. Interrupts remain available across app changes. Practice mode sends the result to the walkthrough. Each consumer checks its session identifier before updating state. A new consumer waits for its predecessor before resetting the shared model.

With adaptive timing enabled in conversation, TDT can draft a result after 180 ms of quiet. New speech discards that draft. With the default 320 ms setting, a short recognized command can finish after 260 ms of quiet. Stop and pause-listening commands can finish after 200 ms. Unrecognized phrases, incomplete prefixes, dictation, “Search for” queries and potentially unfinished commands such as “Click” or “Pause” get at least 480 ms. “Scroll down” gets at least 360 ms. Potential multi-step commands and openings that could continue with “in a new tab” get at least 540 ms. These are silence thresholds. Device buffering, model time and dispatch also affect what the user experiences.

The default Right Shift tap is recognized by passive input monitors. The optional F6 shortcut and Control–Option–C are registered hotkeys. These controls toggle conversation or, after the user opts in, pause and resume the 50-command test.

The emergency hotkey takes a separate path. It calls the main-actor stop handler directly. The handler stops the motor, releases a synthetic drag, revokes pending approvals, cancels asynchronous work, forgets session context and requests microphone shutdown. Swift task cancellation is cooperative. A Core ML prediction may finish in the background. Results must still pass cancellation, session or generation checks before dispatch.

## Optional GPU speech recheck

When the primary final transcript is empty or has no recognized command after corrections and aliases, [SecondPass.swift](../Sources/Wisp/SecondPass.swift) can send the utterance to a warm [Qwen3-ASR worker](../Resources/recognize.py) through standard input. It requires TDT, at least 80 ms of detected speech, less than ten seconds of buffered audio, no pending approval and no detected sensitive phrase. The worker skips longer phrases over four words and phrases that start with an interrupt word followed by more words. The worker receives mono samples and a flag selecting a fixed command or number vocabulary. A valid primary command skips this step even when it was misheard.

The primary decoder keeps listening. A new utterance cancels the recheck. Before dispatch, the app checks session, command generation, frontmost app, practice state and a 1.6 second time limit. When motion is idle, the pointer must still be within three points of its starting position.

A recheck may stop or pause, adjust active movement speed, toggle media playback or precision, change overlays or select a grid cell. It cannot confirm, learn, type, start motion, click a control or run a sequence. Practice shows a suggestion for other recognized commands so the user can explicitly save a correction. A 150 second timer checks whether listening has stopped before releasing the worker. Memory pressure can also unload it. Primary speech stays available while it reloads.

## Routing and execution

[Intent.swift](../Sources/Wisp/Intent.swift) normalizes a command, handles reserved phrases and expands an exact saved alias once. The grammar produces an array of typed `Action` values. User spellings are applied to a single typed text payload only after routing. It rejects unsupported steps or plans longer than four actions. The engine executes sequentially and stops at unresolved selections or approvals. A final command that misses this grammar may enter the local planner if a compatible model is available. Interrupts, explicit actions and saved commands do not wait for inference.

[ToolPalette.swift](../Sources/Wisp/ToolPalette.swift) extracts candidate actions, literal query spans and ordering cues from the request. [LocalPlanner.swift](../Sources/Wisp/LocalPlanner.swift) uses an on-device Foundation Models session or an optional MLX worker. [TaskPlan.swift](../Sources/Wisp/TaskPlan.swift) checks allowed operations, bounded arguments and evidence in the request. [ReviewedPlan.swift](../Sources/Wisp/ReviewedPlan.swift) translates to existing native routes. The speaker must approve the displayed proposal in the original window. A new utterance during planning cancels the worker and changes the generation. The [benchmark](planner.md) uses the validator and route compiler without dispatching the result.

| Layer | Responsibility |
|---|---|
| [Engine.swift](../Sources/Wisp/Engine.swift) | Owns active work, approval expiry, repeats, grid levels and candidate pages. It checks the active app and dispatches typed actions. |
| [Input.swift](../Sources/Wisp/Input.swift) | Registers Carbon hotkeys and observes manual input. It tags generated CGEvents, pairs key down/up events and runs a timer only during motion. Elapsed time determines distance. Fractional scroll deltas carry over to the next tick. |
| [Access.swift](../Sources/Wisp/Access.swift) | Walks a bounded part of the foreground Accessibility tree in an actor. It matches labels, common synonyms and near spellings. Before a click, it checks ownership, role, label, center movement and the live hit at the point. |
| [Context.swift](../Sources/Wisp/Context.swift) | Stores a bounded set of recent window contexts, ordered candidates, recent targets, navigation snapshots, prior actions and movement. A stored bookmark describes a target by label, role and bounds. Resolving a reference requires fresh controls. |
| [Overlay.swift](../Sources/Wisp/Overlay.swift) | Presents nonactivating panels that pass mouse input through to the active app. It converts global top-left screen points to each display’s local coordinates. |

The index can answer repeated queries for up to 1.6 seconds while the app, window and bounds match. Explicit number requests refresh it. App changes and several actions invalidate it. Large pages can outgrow the traversal budget. The cache is a hint, and a visible badge never guarantees a successful click.

## Multi-step commands

[Goals.swift](../Sources/Wisp/Goals.swift) recognizes complete phrases before the parser splits generic sequences at “and”. A malformed goal yields no native steps. A local proposal, if available, requires fresh confirmation. Each accepted goal is a single typed action outside the repeat list. [GoalRoute.swift](../Sources/Wisp/GoalRoute.swift) expands it into at most four steps. The engine tracks command generation and foreground process across steps. [GoalCheck.swift](../Sources/Wisp/GoalCheck.swift) polls read-only conditions with bounded backoff, discarding cancelled or late observations. A failed check ends the route without retrying an input event.

- **Windows and files** · Pin the active window after launching each app, then check its position and width after tiling. Before Get Info, match Finder’s selected file URLs against the requested PDFs.
- **Browsing** · Use the foreground supported browser, its supported system default or Safari. The app checks the browser signature and allows only known HTTPS destinations on this path. The overlay step checks the active document host, requested path or topic, and window identity. It adopts the browser scene before displaying numbered targets. A site search requires approval in the original window before opening an HTTPS URL with an encoded query. The query stays data throughout.
- **YouTube** · [VideoResults.swift](../Sources/Wisp/VideoResults.swift) checks the page URL and query, filters visible Accessibility links by role, label, size and direct watch URL, sorts by screen position and deduplicates video IDs. The requested position must yield the same URL on two observations. Before clicking once, the engine rechecks the window, page, target and destination. This path does not substitute an OCR or vision guess.

## Browser task validation

[BrowserSession](../Sources/Wisp/BrowserSession.swift) runs the selected local model on a fixed phrase. The prompt receives no benchmark answers. Swift validates the returned plan, compares the full sequence with the reference and compiles it using ReviewedPlan. A separate [oracle](../Sources/Wisp/BrowserOracle.swift) checks the compiled URLs, queries, key order, overlay host, scroll direction and video ordinal against the original reference. An explicit new tab before a search is handled separately because desktop URL launches already use the target browser’s tab policy.

[TaskBrowser](../Sources/Wisp/TaskBrowser.swift) owns the WebKit views. It prepares each task outside the execution timer. Fixed scripts in a separate JavaScript content world inspect state and perform bounded operations. No page content enters the planner. [Local sample pages](../Sources/Wisp/BrowserFixture.swift) use an in-memory URL scheme and a content security policy that disables network requests and page scripts. Public mode checks six specific operations, never selects a public result and releases public tabs at completion. Cancellation invalidates the run and stops loading. The [report](../Sources/Wisp/BrowserReport.swift) separates browser, desktop and refusal counts.

## Practice results

[PracticeSession.swift](../Sources/Wisp/PracticeSession.swift) scores plans without invoking desktop execution. [PracticeRun.swift](../Sources/Wisp/PracticeRun.swift) tracks matches, misses, skips and false starts. **That was noise** removes the last recorded answer and its timing, increments the false-start count and restores that prompt. After opt-in, [PracticeReport.swift](../Sources/Wisp/PracticeReport.swift) atomically replaces a private text report with the current results. See [retention and removal](privacy.md#optional-practice-reports).

## Following a reference

The engine keys context by process and focused Accessibility window. It keeps up to six window records. A record tracks six recent targets, up to 64 ordered alternatives before ordinal selection, four link selections with their alternatives for Back, and recent action and movement state. Switching apps clears live selections and pending approvals. Returning to a window can restore the descriptions. Records older than two minutes are discarded on restore. Two minutes without a command also clears the engine’s working context.

A relative command requests a fresh Accessibility list. Bookmarks match by name and role, with the closest prior position first. Multiple matches can yield numbered choices. Unlabeled controls and visual suggestions are poor references. A confirmed click still runs target validation. See [the command guide](commands.md#corrections-and-repeats) for an example.

## Optional screen analysis

If a named target has no Accessibility match and visual search is enabled, [Vision.swift](../Sources/Wisp/Vision.swift) uses ScreenCaptureKit to isolate the foreground window. Apple Vision recognizes text on demand. Bounding boxes are mapped from image coordinates to global screen points. This avoids including WhisperMouse’s own overlay windows.

If OCR fails and the user has enabled UI-Venus, the app starts [ground.py](../Resources/ground.py) in a private Python environment. It passes the image and target phrase over pipes. The worker loads local weights with remote model code disabled, downsizes the image and returns a point or no match. Swift accepts only coordinates in the normalized 0–1000 range. After confirmation, the app compares a new pixel crop against the original fingerprint and checks window ownership again. The worker is released on idle or memory pressure. Neither OCR text nor model output enters the voice parser.

## Extending the project

- **New phrase** · Add an example and expected plan to [commands.tsv](../Benchmarks/commands.tsv), update the parser and run the [checks](benchmarks.md). Prefer an alias if the action already exists.
- **New action** · Define a typed case. Decide whether it needs a scene, confirmation, a replay restriction and a cancellation check after each suspension. Test an app switch, a stale target and a rejected command.
- **New recognizer** · Keep the microphone and the final dispatch gate. Compare the candidate on the same recorded inputs, measuring false actions and endpoint delay separately. Do not mix synthetic results with live microphone results.
- **Future learning** · Keep demonstrations and training samples outside normal sessions. Require explicit opt-in, a preview and deletion controls before introducing any persistent recorder.
