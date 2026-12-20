# Privacy and safe operation

**Control–Option–Escape** stops automation and ends listening. Stop before opening a login page, password manager, payment flow or permissions dialog. Use the keyboard and mouse for those tasks.

## What stays on the Mac

| Data | Handling |
|---|---|
| Microphone audio | Speech capture runs during a held shortcut or a listening session, with a short tail on release. The decoder keeps a rolling buffer and the current utterance in memory. It does not write microphone recordings. |
| Speech | Local Core ML models produce partial and final text. The app can show these on screen. It does not maintain a transcript log. Turn off **Voice → Show live transcript** when sharing a screen. |
| Controls and history | Current and recent control names, positions, action state and navigation candidates can stay in memory during the session. Ending the session clears working context. |
| Screenshots | Optional visual search processes a foreground window in memory. Local OCR and the optional vision worker can see content throughout that image. No screenshot archive is created. |
| Preferences | macOS preferences store shortcut choice, input, speed, model options and explicitly saved phrases. A saved phrase and its command are plain text. Remove them under **Shortcuts**. |
| Models | Speech files, optional vision weights and the Python environment live under `~/Library/Application Support/WhisperMouse/`. They remain after quitting. |

WhisperMouse has no remote control server, cloud inference fallback, analytics or background training. It has no speaker verification. Anyone speaking within range, including someone in a video, may trigger actions while listening. For a shared room, use headphones and push-to-talk. Pause before leaving the Mac. An active conversation can attempt to resume after sleep.

## What goes online

The initial build retrieves Swift dependencies and the installer downloads pinned speech artifacts from Hugging Face. The optional vision installer downloads Python packages and model files. **Models → Download & verify** may fetch missing or damaged files. These downloads expose the normal request metadata to their hosts.

Commands can interact with online apps. Opening a site sends a browser request. Typing in a search field can trigger suggestions or autosave before you press Return. The receiving app controls those behaviors. Opening websites, attachments or documents can have side effects independently of WhisperMouse.

## Permissions

- [Microphone](https://support.apple.com/en-us/guide/mac-help/mchla1b1e1fe/mac) enables voice input, including practice.
- [Accessibility](https://support.apple.com/en-ie/guide/mac-help/mh43185/27/mac/27) permits desktop control and inspection of interface elements. WhisperMouse observes physical input to stop automation. It does not save key or pointer activity.
- [Screen & System Audio Recording](https://support.apple.com/en-us/guide/mac-help/mchld6aa7d23/mac) enables optional window screenshots. The visual search path does not record system audio.
- Selecting recent PDFs reads file metadata in Downloads. macOS may ask for access to that folder when you use this command.

Use **System Settings → Privacy & Security** to review or revoke permissions. Grant access only to a copy of the app you trust. No administrator privileges, Full Disk Access or cloud Speech Recognition permission are needed for the normal setup.

## Safeguards and limits

The app skips controls marked secure or protected and blocks known sensitive apps and phrases. It verifies the focused field before typing. Screens and accessible labels come from other apps and can be misleading or incomplete. A custom widget can hide its purpose, and visible secrets elsewhere in a window could be included in a screenshot. Avoid these situations by pausing and handling sensitive work manually.

Only a final command or an explicit control should authorize a click. Partial transcripts can stop ongoing work or highlight candidates. Labels, webpage text and model replies are treated as data. The optional vision model can propose a location only.

WhisperMouse asks for separate confirmation for visual clicks, risky labels, right and double clicks, drag starts, closing a tab and pressing Return for a search. Some links, fields and recognized controls can activate directly. A site may attach an unexpected action to an ordinary-looking link. Always inspect the target. “Cancel” discards a pending request. A stop cannot retract an event already sent or reverse a drag after releasing it.

## Testing and removal

The optional replay tools read clips you specify and can print both filenames and transcripts. The synthetic speech script writes generated WAV files under `.bench/`. Do not commit recordings, screenshots or diagnostic logs containing private information.

To uninstall, turn off **Control → Launch at login** if enabled, quit from the menu bar, revoke permissions and move `~/Applications/WhisperMouse.app` to the Trash. To reclaim the model space, remove only WhisperMouse’s Application Support folder. Remove saved phrases in Settings before uninstalling if you do not want them retained in preferences.

When GPU speech is installed and enabled, one unclear utterance can be sent in memory to the local Qwen Python process. The worker runs offline. It has no network listener. A fixed numbered vocabulary is selected while the grid or badges are visible. No app content or saved aliases are sent to the model. The microphone timing diagnostic runs only when invoked and records numerical delays, with no recognition or saved audio.
