# Contributor roadmap

The first priority is dependable short commands in a real room. Measure each change against the [same command set](../Benchmarks/commands.tsv) and the [benchmark protocol](benchmarks.md). Report misses, unintended actions and tail latency alongside successful examples.

## 1. Speech and interruption

- Compare Bluetooth, USB and wired microphones with the same English commands, including French-accented English, at desk and couch distances. Use consented recordings only. Separate first-buffer delay, last-word cutoff, silence detection, final recognition and dispatch.
- Compare TDT alone with the optional Qwen recheck on short words, single numbers, hesitations, playback leakage and background conversation. Score the final action after safety checks. Track valid but wrong primary commands separately from empty transcripts. Evaluate echo suppression against both false activation and missed stops.
- Test cancellation during every model and Accessibility operation, physical takeover during drag, lost microphone input and wake after long sleep. Check for late clicks, stuck buttons and unintended microphone restarts.

## 2. Target selection and context

- Compare a bounded Accessibility walk with targeted queries and window notifications on large pages. Verify that updates remove stale controls even when a window’s size is unchanged.
- Improve link and result grouping. Recheck “second result → back → the other one” after navigation, reordering and app switches. Include a return after expiry, duplicate titles and a confirmation pending during a layout change.
- Evaluate cropped screen analysis near the pointer or a user-selected grid region. Require confirmation and fresh ownership checks for every visual suggestion. Test missing targets, repeated icons, scaling and mixed displays.

## 3. Interaction and distribution

- Expand French coverage only after comparing a separate French command set with English regression results. Keep English interruption latency independent of optional language features.
- Evaluate a lightweight local wake word with explicit opt-in, a visible microphone indicator and false-trigger measurements. Push-to-talk remains the default.
- Automate signing and notarization for a future release, document update behavior for permissions and verify license notices in the packaged app.

## 4. Optional learning

Build on the existing saved phrases by detecting conflicts between shortcuts and built-in commands before saving. A future demonstration recorder would need explicit opt-in for each capture, an on-device preview and a way to delete examples. Test any learned intent classifier against the typed action grammar and confirmation rules. Keep untrusted screen content out of the command channel.
