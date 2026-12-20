# Troubleshooting

If the Mac is moving or scrolling unexpectedly, press **Control–Option–Escape** first. Moving the physical mouse or pressing a key can also interrupt a control session. Speak only after the listening indicator appears.

## A word is wrong or missing

Start with **Settings → Start → Practice without controlling other apps**. Leave **Voice → Show live transcript** on for this check. Try “Click”, “Stop”, “Six”, “Show grid” and “Move left” with the same microphone and distance you plan to use. Check the final text. Early words can change when TDT finishes.

| Symptom | Try this |
|---|---|
| The first word disappears | Wait for the microphone to become ready before speaking. Bluetooth devices can take time to switch into input mode. Try conversation mode to keep the stream open across commands. |
| Short words are missing | Keep **Models → Use TDT v3 for final commands** enabled. Under **Voice**, try **Distant voice** for quiet speech and compare a closer microphone. Hold push-to-talk through the final sound. |
| One phrase repeatedly becomes the same wrong words | In practice, choose **Correct…** after a final transcript. Assign the recognized phrase to the command you intended and save. Review or remove saved phrases under **Shortcuts**. |
| A phrase splits into two actions | Pause listening, lengthen **Voice → End pause**, or disable **Shorter pauses for brief commands**. For a deliberate pause mid-sentence, keep push-to-talk held. |
| Commands arrive late | Compare the capture, pause and recognition timings in practice. For long pauses, try adaptive timing or a shorter end pause. For high capture delay, try a wired or USB input. |
| Room voices or playback trigger commands | End conversation mode. Try headphones, a close microphone, **Noisy room** sensitivity and push-to-talk. There is no speaker authentication. |
| The text is correct but nothing happens | Check that practice is off, Accessibility is allowed, and the intended app is in front. Look for an approval prompt. Compare your wording with the [command guide](commands.md). |

The practice meter is a relative signal indicator. Watch for a change when you speak. Comparing it across microphones is more useful than aiming for a universal dB value.

## The microphone never starts

- On the **Start** tab, choose **Set up** for Microphone and approve the prompt. After a denial, enable WhisperMouse under **System Settings → Privacy & Security → Microphone**.
- Pause the session. Check **Voice → Input**. A disconnected device may remain selected. Reconnect it or choose **System default**, then start a new session.
- A session can time out from inactivity, loss of audio frames or an overly long utterance. After sleep or a device change, check the selected input and start again if necessary.
- For a shortcut conflict, change **Voice → Hold to talk**. The emergency and conversation shortcuts are fixed. Resolve any system shortcut conflict before using automation.

## Clicking, typing or moving a window fails

Choose **Start → Check again**. If Accessibility is missing, enable the installed app under **System Settings → Privacy & Security → Accessibility**. Use **+** and select `~/Applications/WhisperMouse.app` if needed. Reopen the app when prompted. A locally signed rebuild may need fresh approval. Make sure macOS lists the installed copy instead of a development build under `dist/`.

- **No matches** · Use “Show buttons” or “Show links” after the screen settles. Numbers page through visible controls, and “More numbers” advances a page. For canvas content, try “Show grid”.
- **Target moved** · Stop. Let animations or scrolling finish and repeat the original selection. A confirmation can expire or be dismissed by an app change.
- **Protected app or field** · Complete the task manually. Credential dialogs, security settings and known sensitive apps are excluded from normal control.
- **Window cannot be moved** · Exit full screen and try again. Some apps enforce a minimum size or prohibit resizing.
- **Visual search unavailable** · Check the optional Screen Recording permission, restart if macOS asks and enable visual search under **Models**. Visual search requires an identifiable foreground window. If the optional UI-Venus toggle is unavailable, check that `scripts/vision.sh` finished successfully.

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
- If verification fails, reconnect to the internet and use **Models → Download & verify**. Only missing or invalid speech files need replacing. Keep checksum verification enabled.
- To reopen the menu bar app, run `open "$HOME/Applications/WhisperMouse.app"`. To update, quit the running copy from the waveform menu and run `scripts/install.sh` again.
- The default build is signed locally and has no distribution notarization. Build trusted source on your Mac. Do not remove quarantine attributes or disable Gatekeeper.

For a reproducible issue, include the macOS and Swift versions, microphone type, whether you used push-to-talk or conversation mode, the expected action, and a short non-sensitive test phrase. Leave personal recordings, screenshots and transcripts out of public reports.
