# Troubleshooting

If the Mac is moving or scrolling unexpectedly, press **Control–Option–Escape** first. Moving the physical mouse or pressing a key can also interrupt a control session. Speak only after the listening indicator appears.

## A word is wrong or missing

Enable **Settings → Start → Practice without controlling other apps** and **Voice → Show live transcript**. Return to **Start** and choose **Short command drill**.

1. Use the same input and distance you plan to use. Tap **Right Shift** or press **Control–Option–C** and wait for **Practice**.
2. Say the prompt once. Pause and check the final words before moving on. Early text can change when TDT finishes. Repeat a missed prompt. The drill counts recognized mismatches, so keep track of silent misses separately.
3. Press **Control–Option–C** again before changing microphone or model settings. Choose **Restart drill** to repeat the comparison with a different input or sensitivity.

| Symptom | Try this |
|---|---|
| The first word disappears | Wait for the microphone to become ready before speaking. Bluetooth devices can take time to switch into input mode. Try conversation mode to keep the stream open across commands. |
| Short words are missing | Keep **Models → Use TDT v3 for final commands** enabled. Under **Voice**, try **Distant voice** for quiet speech and compare a closer microphone. Hold push-to-talk through the final sound. |
| One phrase repeatedly becomes the same wrong words | In practice, choose **Correct…** after a final transcript. Assign the recognized phrase to the command you intended and save. Review or remove saved phrases under **Shortcuts**. |
| A phrase splits into two actions | Pause listening, lengthen **Voice → End pause**, or disable **Shorter pauses for brief commands**. For a deliberate pause mid-sentence, keep push-to-talk held. |
| Commands arrive late | Compare the capture, pause and recognition timings in practice. For long pauses, try adaptive timing or a shorter end pause. For high capture delay, try a wired or USB input. |
| Room voices or playback trigger commands | End conversation mode. Try headphones, a close microphone, **Noisy room** sensitivity and push-to-talk. There is no speaker authentication. |
| The text is correct but nothing happens | Check that practice is off, Accessibility is allowed, and the intended app is in front. Look for an approval prompt. Compare your wording with the [command guide](commands.md). |

Watch for a change in the practice meter when you speak.

- **Mic startup** in push-to-talk includes the wait for the first processed audio. **Capture** estimates delivery lag once input is running.
- **Pause** measures quiet audio before conversation finalization. **Recognition** measures primary final recognition, which can overlap that quiet interval.
- **To plan** estimates time from the end of detected speech to routing a conversation command, including an optional GPU recheck. The desktop action and visible response come later.

To isolate microphone startup and delivery lag, run `scripts/live-test.sh --mic-test` from the project folder. This opens a diagnostic copy of the installed app for about three seconds and requires existing Microphone permission. It measures timing without transcribing or saving the audio.

## The 50-command test

Choose **50-command test…** from the waveform menu to score speech without operating other apps. This test needs Microphone permission. It loads Parakeet Realtime and TDT v3. If you want to include the optional GPU recheck, wait for **Parakeet + Qwen** before starting.

1. Choose your microphone, then **Start & save results**. Wait for **Speak now** before each phrase, including after a pause.
2. Say the prompt once. The test advances after each scored answer, including a wrong one. Choose **Mark missed** while listening if a word never registers. This counts as a manual skip. If background sound advances a prompt, choose **That was noise** before the next answer. It counts a false start separately, removes the latest answer and its timing from the report, and restores the prompt. **Undo last** lets you retry an answer or skip without adding a false start.
3. Tap **Right Shift** or press **F6** if enabled to pause or resume after starting. You can also use **Pause** and **Resume test**. The test pauses after 90 seconds of inactivity. Closing the window ends the run.
4. Choose **Review results** to check individual answers. **Show report** reveals the [private Markdown report](privacy.md#optional-practice-reports) in Finder. Each answer updates the same file. Leave it in place until the test ends. If a write fails, check free space and choose **Retry save**.

A match means the planned action was correct. Different words can produce the same action, and saved corrections affect the score. The test simulates grid and movement context from the prompts, even if an earlier answer was missed. Compare misses and manual skips separately. The p50, p95 and maximum values summarize available estimates from the end of speech to a command plan. They exclude desktop execution. For a useful comparison, repeat the test at the same distance and change only one setting or microphone.

## Right Shift or F6 does nothing

Check **Settings → Voice → Tap Right Shift to start or pause listening**. Tap and release the right-hand Shift key in less than 450 ms, with no other key, mouse movement, click or scroll. Disable the gesture here if it starts sessions accidentally.

F6 is off by default. Pause listening and enable **Settings → Voice → Also use F6 as a listening toggle**. If **F6 is in use** appears, use Right Shift, **Control–Option–C** or the menu bar. **Control–Option–Escape** remains the emergency stop. In the 50-command test, start with **Start & save results** before using the tap gesture.

## The optional speech recheck

After the base [installation](../README.md#install-from-source), quit WhisperMouse, install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run `scripts/speech.sh` from the project folder. Reopen WhisperMouse. Under **Models**, enable **Use TDT v3 for final commands** and **Recheck unclear speech on the GPU**. Wait for **Qwen3-ASR ready**. **GPU speech idle** can appear between sessions. If the status says **GPU speech unavailable**, Parakeet still works. Rerun the speech script with internet access to repair the optional installation.

Qwen can recheck captured speech when Parakeet returns an empty or unrecognized command. A missing first word or a wrong but valid command can still slip through. In live use, a recheck can stop motion, pause listening, adjust active speed, switch precision, toggle playback, change overlays or pick a grid cell. The short command drill can show extra suggestions without treating them as successful commands. A corrected “Click” or badge number in practice will need a primary recognition or a saved matching shortcut to activate a control in live use.

## The microphone never starts

- On the **Start** tab, choose **Set up** for Microphone and approve the prompt. After a denial, enable WhisperMouse under **System Settings → Privacy & Security → Microphone**.
- Pause the session. Check **Voice → Input**. A disconnected device may remain selected. Reconnect it or choose **System default**, then start a new session.
- A session can time out from inactivity, loss of audio frames or an overly long utterance. After sleep or a device change, check the selected input and start again if necessary.
- For a shortcut conflict, change **Voice → Hold to talk**. The emergency and Control–Option–C shortcuts are fixed. If the conversation shortcut is unavailable, choose **Start conversation** from the menu bar. Desktop automation requires the emergency shortcut to be available.

## Clicking, typing or moving a window fails

Choose **Start → Check again**. If Accessibility is missing, enable the installed app under **System Settings → Privacy & Security → Accessibility**. Use **+** and select `~/Applications/WhisperMouse.app` if needed. Reopen the app when prompted. A locally signed rebuild may need fresh approval. Make sure macOS lists the installed copy instead of a development build under `dist/`.

- **No matches** · Use “Show buttons” or “Show links” after the screen settles. Numbers page through visible controls, and “More numbers” advances a page. For canvas content, try “Show grid”.
- **Target moved** · Stop. Let animations or scrolling finish and repeat the original selection. A confirmation can expire or be dismissed by an app change. If **App changed** appears, wait for the intended app to come forward and repeat the command.
- **Protected app or field** · Complete the task manually. Credential dialogs, security settings and known sensitive apps are excluded from normal control.
- **Window cannot be moved** · Exit full screen and try again. Some apps enforce a minimum size or prohibit resizing.
- **Visual search unavailable** · Check the optional Screen Recording permission, restart if macOS asks and enable visual search under **Models**. Visual search requires an identifiable foreground window. If the optional UI-Venus toggle is unavailable, check that `scripts/vision.sh` finished successfully.

## A multi-step command stops early

Check the [supported phrases](commands.md#multi-step-commands) and the last step shown. Completed steps stay in effect.

- **Only the first part ran** · Hold push-to-talk until the end of the sentence. Avoid pausing after the site or app name.
- **Search expired or window changed** · Repeat the site search, check the displayed request and say “Confirm action” in the same window within 12 seconds. The command uses a supported foreground browser or launches Safari.
- **Can’t verify that video** · The combined search needs a matching YouTube results page and enough distinct, visible watch links exposed through Accessibility. Redirects, moving results or missing link URLs can prevent selection. Let the page settle and say “Show links” to choose a number yourself.
- **Couldn’t fit the window** · Make sure both apps have a resizable window open outside full screen. Move the pointer to the desired display before starting.
- **Too few PDFs or unverified selection** · Ask for fewer files or check Downloads in Finder. Get Info requires Finder to expose the selected file URLs. If it cannot, check the selection yourself before using Finder’s Get Info.

## Install, model and launch problems

Use Terminal in the project root for these checks.

```sh
swift --version
xcode-select -p
scripts/build.sh
scripts/models.sh
```

- A missing toolchain can be installed with `xcode-select --install`. Use a Swift 6.2 or newer toolchain. The build script includes a local workaround for a stale SwiftPM manifest interface found in some Command Line Tools upgrades.
- **Warming local speech** can take longer on first launch after a download or OS update. Wait for the app to report ready. After memory pressure, use **Models → Load**.
- If verification fails, reconnect to the internet and use **Models → Download & verify**. This checks the enabled Parakeet files. The optional speech and vision installers manage their own model files. Keep checksum verification enabled.
- To reopen the menu bar app, run `open "$HOME/Applications/WhisperMouse.app"`. To update, quit the running copy from the waveform menu and run `scripts/install.sh` again. Use `scripts/install.sh --no-launch` to install without opening the app. Updates archive the old bundle under `dist/Previous-*.zip` before replacing it.
- The default build is signed locally and has no distribution notarization. Build trusted source on your Mac. Do not remove quarantine attributes or disable Gatekeeper.

For a reproducible issue, include the macOS and Swift versions, microphone type, whether you used push-to-talk or conversation mode, the expected action, and a short non-sensitive test phrase. Leave personal recordings, screenshots and transcripts out of public reports.

## Testing browser requests

- **Test 50 browser tasks** is a written command benchmark. If a separate window is easier, open **Wisp Tasks.app** after running the [standalone installer](planner.md#install-just-the-test-window). **Compare all** runs each installed model with the three prompts. The per-task reports stay in the local TaskTests folder.
- **A site search appears to do nothing**. Wait for the approval and check its destination and query. Then say “Confirm action” in a separate utterance within 12 seconds, in the same window. With push-to-talk, press the shortcut again for that second utterance. Comet is supported. A browser can open the URL in a new tab or window according to its preferences.
- **The model suggests the wrong operation**. Say “Cancel” and issue shorter commands. Under **Settings → Start → Local planner**, use Automatic for the on-device Apple model when available, or choose Off to use only native commands. The benchmark reports the ordered plan and time for each phrase. It cannot certify that a web page loaded.
