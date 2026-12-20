# Privacy and safe operation

**Control–Option–Escape** stops automation and ends listening. Stop before opening a login page, password manager, payment flow or permissions dialog. Use the keyboard and mouse for those tasks.

## What stays on the Mac

| Data | Handling |
|---|---|
| Microphone audio | Speech capture runs during a held shortcut or a listening session, with a short tail on release. The decoder keeps a rolling buffer and the current utterance in memory. It does not write microphone recordings. |
| Speech | Local Core ML models produce partial and final text. The app can show these on screen. Ordinary sessions and the short command drill do not save a transcript log. Turn off **Voice → Show live transcript** when sharing a screen. Approval prompts, target labels and the separate 50-command test can still show text. |
| GPU speech | When installed and enabled, the local Qwen worker can receive a short unclear utterance in memory and a flag for number vocabulary. It runs offline. No app content or saved shortcuts are added to its prompt. |
| Controls and history | Recent control labels, positions, movement and navigation candidates can stay in memory across commands and app switches. “Stop” and releasing push-to-talk preserve this context. “Pause listening” or the emergency shortcut clears it. |
| Screenshots | Optional visual search processes a foreground window in memory. Local OCR and the optional vision worker can see content throughout that image. No screenshot archive is created. |
| Preferences | macOS preferences store shortcut choice, input, speed, model options and explicitly saved phrases and spellings. Corrections and their replacements are plain text. Remove them under **Shortcuts**. |
| Planner | For unmatched commands, Automatic can pass the last eligible utterance to an available local text model. The prompt includes no screen content or command history. A model proposal always needs confirmation. Disable suggestions under **Start → Local planner**. |
| Browser tests | **Browser test** uses isolated WebKit windows and local sample pages. **Public sites…** or the explicit CLI public mode sends [fixed requests](planner.md#browser-test) to live websites. Sites and their resource providers can observe normal web traffic including the IP address. Wisp uses a nonpersistent cookie store separate from the user's browser. Public tabs close at the end of the run. The report saves synthetic task data, timings, plans and check outcomes. It omits page text, cookies, audio and screenshots. |
| Planner tests | The [benchmark](planner.md) saves the fixed synthetic phrases, expected and actual plans, model, prompt and timings under `~/Library/Application Support/WhisperMouse/TaskTests/`. The planner-only mode never opens a site or executes a plan. The separate `--text --execute` diagnostic is explicit permission to open Calculator or one named public search. |
| Models | Speech files, optional vision weights and private Python environments live under `~/Library/Application Support/WhisperMouse/`. They remain after quitting. |

The optional speech, text and vision workers communicate through local pipes. A worker can retain its most recent request in memory until the next request or shutdown. Pausing listening does not guarantee immediate erasure of memory buffers.

WhisperMouse has no remote control server, cloud inference fallback, analytics or background training. It has no speaker verification. Anyone speaking within range, including someone in a video, may trigger actions while listening. For a shared room, use headphones and push-to-talk. Pause before leaving the Mac. An active conversation can attempt to resume after sleep.

## Optional practice reports

Opening **50-command test…** stops desktop automation. The test starts only after **Start & save results**. It uses the microphone to score commands without executing them. Each answer, manual skip or undo updates a private text file in `~/Library/Application Support/WhisperMouse/Practice/`. The report includes the time, a shortened microphone name, prompts, recognized words, the original transcript when a GPU correction is used, results and timing estimates. No microphone audio is saved or used for training.

If a nearby voice advances the test, **That was noise** removes the latest recorded answer and its timing from the updated report. Only the false-start count remains for that attempt. The earlier report may already have contained the words. **Undo last** removes the last answer or manual skip without increasing that count.

The app limits each report to owner read and write access. It tries to redact sensitive phrases, but unexpected words and nearby voices can appear. Keep the room quiet, pause before talking to someone and check the file before sharing. **Show report** reveals it in Finder. Reports remain after the test closes. To remove one, close the test and move the corresponding `.md` file to the Trash.

## What goes online

The initial build retrieves Swift dependencies and the installer downloads pinned speech artifacts from Hugging Face. The optional speech, text and vision installers download Python packages and model files. **Models → Download & verify** may fetch missing or damaged Parakeet files. Benchmark comparison and setup scripts can download additional models and build dependencies. These downloads expose the normal request metadata to their hosts.

Opening a site sends a browser request. For “Search YouTube for Roman history”, WhisperMouse first shows the site and query. Saying “Confirm action” in the same window authorizes opening a search URL in a supported browser such as Comet or Safari. The destination receives the query and the browser may keep it in history. If the command also requests a numbered YouTube video, the same approval covers opening that video. Say “Cancel” if any part is wrong.

“Search for Roman history” uses the focused text field. It types before asking to press Return. Sites can send suggestions or autosave while you type. Keep private information out of searches. Opening websites, attachments or documents can have side effects independently of WhisperMouse.

## Permissions

- [Microphone](https://support.apple.com/en-us/guide/mac-help/mchla1b1e1fe/mac) enables voice input, including practice.
- [Accessibility](https://support.apple.com/en-ie/guide/mac-help/mh43185/27/mac/27) permits desktop control and inspection of interface elements. WhisperMouse observes physical input to stop automation and detect an isolated Right Shift tap. It does not save key or pointer activity. Under **Settings → Voice**, the Right Shift tap is on by default and F6 is optional. Neither setting changes the emergency shortcut. During a site command, WhisperMouse can inspect the active document URL and visible link destinations through Accessibility.
- [Screen & System Audio Recording](https://support.apple.com/en-us/guide/mac-help/mchld6aa7d23/mac) enables optional window screenshots. The visual search path does not record system audio.
- Selecting recent PDFs reads filenames and modification dates in Downloads. The combined Get Info command also checks the selected file URLs in Finder. macOS may ask for access to that folder when you use this command.

Use **System Settings → Privacy & Security** to review or revoke permissions. Grant access only to a copy of the app you trust. No administrator privileges, Full Disk Access or cloud Speech Recognition permission are needed for the normal setup.

## Safeguards and limits

The app skips controls marked secure or protected and blocks known sensitive apps and phrases. It verifies the focused field before typing. Screens and accessible labels come from other apps and can be misleading or incomplete. A custom widget can hide its purpose, and visible secrets elsewhere in a window could be included in a screenshot. Avoid these situations by pausing and handling sensitive work manually.

Only a final command or an explicit control should authorize a click. Partial transcripts can stop ongoing work or highlight candidates. Labels, webpage text and model replies are treated as data. The optional vision model can propose a location only.

A spoken confirmation is bound to the specific approval visible before the first voiced audio frame. It expires after 12 seconds. Switching applications or stopping cancels it. WhisperMouse asks for separate confirmation for model proposals, site searches, visual clicks, risky labels, right and double clicks, drag starts, closing a tab and pressing Return for a search. Some links, fields and recognized controls can activate directly. A site may attach an unexpected action to an ordinary-looking link. Always inspect the target. “Cancel” discards a pending request. A stop cannot retract an event already sent or reverse a drag after releasing it.

## Testing and removal

The optional replay tools read clips you specify and can print both filenames and transcripts. The synthetic benchmark writes generated WAV files and replay logs under `.bench/`. The explicit `scripts/live-test.sh --mic-test` diagnostic captures microphone timing with no recognition or saved audio. The `--lab` option opens an isolated test window and can exercise screen capture with existing permissions. Both diagnostics collect output in a temporary directory, then move the logs to `.bench/`. Review logs before sharing and keep private recordings, screenshots and transcripts out of Git.

To uninstall, turn off **Control → Launch at login** if enabled, quit from the menu bar, revoke permissions and move `~/Applications/WhisperMouse.app` to the Trash. Save any practice reports you want to keep before removing WhisperMouse’s Application Support folder to reclaim model space. Remove saved phrases in Settings before uninstalling if you do not want them retained in preferences. Build products and update backups in `dist/`, and any benchmark data in `.bench/`, remain in your project folder.
