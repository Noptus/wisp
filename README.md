# Wisp · WhisperMouse for macOS

Control a Mac by voice from the menu bar. Say “Scroll down,” adjust the speed with “Slower,” then say “Stop.” Select visible controls by name, by number or by narrowing a grid around the pointer.

This is an early Apple silicon build. Speech recognition, command matching and optional screen analysis run on your Mac after setup. No account or API key is required. Recognition errors can cause real actions. Start in practice mode and keep **Control–Option–Escape** within reach.

![WhisperMouse settings and permission checks](docs/onboarding.png)

## Install from source

Use an Apple silicon Mac with macOS 14 or later, a microphone, and Swift 6.2 or newer. [Apple’s Command Line Tools](https://developer.apple.com/documentation/xcode/installing-the-command-line-tools) are enough if they include that Swift version. If you have an older SDK, check that it supports your target OS.

Before installing, read the [model licenses](Resources/ThirdParty.md). Setup downloads approximately 707 MB of speech weights from Hugging Face in addition to the build dependencies.

[Download the source](https://github.com/Noptus/wisp/archive/refs/heads/main.zip), unzip it and double-click **Install.command** in Finder while connected to the internet. You can also clone and install from Terminal.

```sh
git clone https://github.com/Noptus/wisp.git
cd wisp
scripts/install.sh
```

The installer builds a release app, verifies speech files, installs to `~/Applications/WhisperMouse.app` and launches it. To update, quit WhisperMouse from its menu and rerun the installer. To launch again, double-click the app or run `open "$HOME/Applications/WhisperMouse.app"`. Look for the circular waveform in the menu bar.

For more recognition help, install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run `scripts/speech.sh`. This adds Qwen3-ASR 1.7B to a separate local Python environment and verifies 2.46 GB of 8-bit MLX weights. On the next launch, **Models → Recheck unclear speech on the GPU** controls this extra pass. The primary models can start listening while Qwen warms.

## First minute

1. Open **Settings → Start**. Choose **Set up** for Microphone and approve the macOS prompt. Wait for **On-device voice control** to appear.
2. Enable **Practice without controlling other apps**. Hold **Control–Option–Space**, wait for the practice indicator, say “Show grid” and release. Repeat for “Six” and “Stop.” Practice checks recognition without driving another app.
3. Turn practice off. Enable **WhisperMouse** under **System Settings → Privacy & Security → Accessibility**. Use **Check again** in the app, or reopen it if macOS asks. Leave Screen Recording off unless you want visual search.
4. Open [the local practice page](Benchmarks/playground/index.html) in Safari. From the project folder you can run `open -a Safari Benchmarks/playground/index.html`. Tap **Right Shift** once and wait for **Listening**. Try “Select the search bar,” “Search for the history of the Roman Empire,” then “Confirm action” if the field and request are correct. Try “Show links” and say a badge number. The page footer reports the last control activated.
5. Say “Pause listening” to end the session. Use **Control–Option–Escape** to stop automation and listening immediately. Physical input can also interrupt a session.

| Control | Behavior |
|---|---|
| Hold Control–Option–Space | Speak one command, release to finalize. Change the shortcut under **Voice**. |
| Tap Right Shift | Start or pause conversation. Tap it alone for less than 450 ms. Enabled by default under **Settings → Voice**. |
| Control–Option–C | Also starts or pauses conversation, even with Right Shift disabled. |
| F6 | Optional. Enable **Settings → Voice → Also use F6 as a listening toggle**. |
| “Stop” | Stop movement, release a drag and cancel pending work. Conversation stays active. |
| “Confirm action” | Approve the current request after checking the highlighted target. Say “Cancel” if unsure. |
| Control–Option–Escape | Emergency stop. Cancels pending actions and listening. |

## Try a longer command

- “Put Safari and Notes side by side” arranges two resizable windows on the display under the pointer.
- “Show me information about the three most recent PDFs in Downloads” selects files by modification date and asks Finder for details after verifying the selection.
- “Search YouTube for Roman history and open the second video” asks for confirmation before sending the query to YouTube. Check the entire request, then say “Confirm action” or “Cancel”. It uses the active supported browser, including Comet, then your supported default browser or Safari.

The combined YouTube command counts distinct, visible video links exposed by Accessibility. If the page or video can’t be verified, try “Show links” and choose a badge. See [multi-step commands](docs/commands.md#multi-step-commands) for limits and more examples.

## Check your microphone

For a quick check without saving a report, enable **Settings → Start → Practice without controlling other apps** and choose **Short command drill**. These 15 prompts help isolate [wrong words and missed short commands](docs/troubleshooting.md#a-word-is-wrong-or-missing). Use **Correct…** to save a recurring mishearing as a shortcut. Under **Shortcuts**, save spellings for names in dictated text and search fields.

For a record of what worked, choose **50-command test…** from the waveform menu. It uses Parakeet Realtime and TDT v3 with the optional Qwen recheck. The test scores speech without clicking, typing or opening apps.

1. Select the microphone and choose **Start & save results**. Wait for **Speak now** before each phrase.
2. Say the prompt once. If nothing registers, choose **Mark missed** to skip it. If background sound advances the test, choose **That was noise**. **Undo last** lets you retry an answer without counting a false start. After starting, pause or resume with **Right Shift** or **F6** if enabled.
3. Choose **Review results** or **Show report**. Each answer updates one private Markdown file under `~/Library/Application Support/WhisperMouse/Practice/`. It contains recognized words and timings. No microphone audio is saved. [Learn how to read the report](docs/troubleshooting.md#the-50-command-test).

## Test the local planner

For the test window alone, run `scripts/install-tasks.sh` and open **Wisp Tasks** in your Applications folder. This leaves an existing voice installation untouched.

Choose **Test 50 browser tasks…** in the menu bar, or open **Test 50.command** after installation. The app starts the first 50 written tasks automatically. **Compare all** runs the selected set against every installed model and prompt. You can also choose the second 50 or all 100. Review errors and exact ordered actions for each task. The [planner test](docs/planner.md) scores ordered steps without executing them.

**Try it in a browser.** Choose **Browser test** in Wisp Tasks or open [Test Browser.command](Test%20Browser.command) for one click with the first 50 phrases. Follow each task in a private WebKit window using local sample pages. **Public sites…** separately offers six live checks on YouTube, Google, Wikipedia and GitHub. It shows the exact queries before going online. See the [browser instructions](docs/planner.md#browser-test), [measurements](docs/benchmarks.md#live-browser-checks) and [Apple model guide](docs/apple-model.md).

Try “Search YouTube for the Roman Empire” and say “Confirm action” after checking the query. Standard commands stay on the native path. For a request the grammar misses, a local model can suggest a sequence for review. Choose **Settings → Start → Local planner** to change models or turn suggestions off. The optional [Qwen3 planner](docs/planner.md#choose-a-model) has its own installer.

## Optional visual search

Names and numbered badges use macOS Accessibility. The grid works without a vision model. For labels missed by Accessibility, allow **Screen & System Audio Recording** for WhisperMouse and enable **Apple Vision** under **Models**.

For unlabeled icons, install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run `scripts/vision.sh`. This adds a private Python environment and the optional UI-Venus 2B model, about 2.5 GB of weights. Enable UI-Venus under **Models**. The first request loads the model. Check each highlighted point before confirming.

## What the tests show

The [local measurements](docs/benchmarks.md) include six English synthesis voices, stressed audio, a French synthesizer reading English, visual targeting and randomized WebKit controls. The results vary substantially by voice. Use the short command drill before trusting a new microphone or accent. The emergency shortcut remains available even if a model is busy.

## Limits

- Conversation can pick up speakers or other people. Use headphones or push-to-talk when playing media. Releasing push-to-talk finalizes the command. Say “Stop” to end continuous motion.
- “Open the second result” depends on how an app exposes its links. Page chrome, ads and repeated links can affect the count. “Show links” lets you check.
- Some apps expose few controls or restrict clicks and window movement. Even a grid click can be refused if WhisperMouse cannot verify its target.
- Keep passwords, authentication codes and financial decisions out of voice control. Read [privacy and safety](docs/privacy.md) before granting permissions.

## Project guide

[Commands](docs/commands.md) · [Troubleshooting](docs/troubleshooting.md) · [Architecture](docs/architecture.md) · [Research](docs/research.md) · [Benchmarks](docs/benchmarks.md) · [Roadmap](docs/roadmap.md)

WhisperMouse is licensed under [MIT](LICENSE). See [third-party notices and model licenses](Resources/ThirdParty.md) for FluidAudio, the separate model terms and optional dependencies.
