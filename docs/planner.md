# Test the local command planner

Choose **Test 50 browser tasks…** in the WhisperMouse menu to see how a local model would interpret written requests. The initial planner test is a **dry run**. Select [Browser test](#browser-test) separately to execute matching plans in a private browser. The planner and browser tests need no microphone, screen capture or desktop input. For spoken commands, use the separate [50-command microphone test](troubleshooting.md#the-50-command-test).

## Install just the test window

Run `scripts/install-tasks.sh` to install **Wisp Tasks.app** under `~/Applications`. Open the app to start a 50-task test immediately. This separate launcher leaves any existing WhisperMouse installation and its permissions alone. It uses the same local planner and reports as the main app. No speech models or microphone permissions are needed. For the terminal examples below, substitute `$HOME/Applications/Wisp Tasks.app/Contents/MacOS/WhisperMouse` for the executable path.

## Choose a model

- **Apple** uses the on-device system model when the build includes Foundation Models and macOS 26 or later reports it available. If the picker says **Apple (unavailable)**, you can use MLX. The [Apple integration guide](apple-model.md) links to the technical overview and explains how to identify your model with Wisp’s `--model-info` option.
- **MLX** uses Qwen3-1.7B in 4-bit precision. This is a separate text model from Qwen3-ASR, the optional speech recognizer. Installing one does not install the other.

To add MLX after [installing WhisperMouse](../README.md#install-from-source), install [uv](https://docs.astral.sh/uv/getting-started/installation/) and run this from the project directory while online.

```sh
scripts/planner.sh
```

The [installer](../scripts/planner.sh) sets up Python 3.12 and MLX LM 0.32.2 in `~/Library/Application Support/WhisperMouse/planner/`. It verifies files against the pinned [Qwen model revision](../Resources/ThirdParty.md#optional-text-planner) and stores them in the sibling `qwen-planner/` folder. Reopen the test after installation. Rerun the script to repair missing or damaged files. The [MLX worker](../Resources/plan.py) runs offline and communicates through local pipes.

## Compare runs

1. Choose **Test 50 browser tasks…** for a one-click run with the available default model. You can also open **Test 50.command** in Finder after installation. The initial run uses **Guided** and **1–50**. If the selected model is unavailable, choose an installed model and click **Start test**.
2. Click **Compare all** for a full comparison on the current phrase set. It replaces a single run, tests each available model and prompt in sequence, then ranks complete runs by exact matches. Select a column to sort by timing or accuracy. Use **Review** for individual answers and **All runs** to return.
3. Select **Failures only** to inspect mismatches. Each row shows the phrase, expected and actual steps, and elapsed time. **Stop** cancels the run. **Show report** reveals a completed report in Finder.
4. Keep the same **Prompt** and **Test phrases**, change **Model**, and click **Start test**. Each completed run gets a separate report. To compare prompts, keep the same model and change only **Prompt**.
5. Repeat with **51–100** to check different wording. **All 100** combines both sets.

| Prompt | What the model receives |
|---|---|
| **Guided** | Swift extracts candidate operations, literal topic spans and numeric choices. It groups alternatives by where their cues occur. The model selects an ordered subset. Apple uses a constrained schema. Qwen3 selects letter codes for the same menu so it need not reproduce each argument. This score measures the rules and model together. |
| **Direct** | The full set of operations and output format. |
| **Careful** | The Direct instructions plus examples and guidance on keeping search terms and requested steps in order. |

Each model sees the [prompt](../Sources/Wisp/LocalPlanner.swift) and the current phrase. The expected answer, category, browser contents and desktop state stay outside the prompt.

## Browser test

1. Open **Wisp Tasks** and click **Browser test**. It replaces the automatically started single planner run. For a different configuration, click **Stop** in the planner window, choose your model, prompt and phrase set, then click **Browser test**. Close the browser window to return to the planner. The [Test Browser.command](../Test%20Browser.command) shortcut goes straight to the first half with Guided and the available default model.
2. Watch each task in a private WebKit window. Expand a result to inspect the requested and actual steps, the observed effect and timings. **Stop** or Escape cancels the active run. **Run again** restarts a local run. **Show report** reveals the completed Markdown report.
3. For an optional live check, choose **Public sites…** in the planner and review the six fixed checks. Confirm with **Run checks**. The public set always uses rows 1, 5, 8, 9, 25 and 40, regardless of the phrase range. It uses the chosen model and prompt. Wisp visits the Wikipedia and GitHub homepages, labels Wikipedia links and sends these searches.

| Destination | Query |
|---|---|
| YouTube | the roman empire |
| Google | how to photograph the northern lights |
| Wikipedia | the antikythera mechanism |
| GitHub | offline trail maps |

Only an exact plan that passes validation and a separate [route check](../Sources/Wisp/BrowserOracle.swift) may run. The correct answer is withheld from the model. A rejected or different plan for a browser request counts as a miss. No-action trials report refusals, validation blocks or errors separately. Desktop trials are skipped. The denominator is 42 browser tasks per half or 84 for both halves.

**Local pages.** The app serves sample documents directly from memory with the `wisp-test` scheme. No server listens. Each task starts with fresh documents and any necessary history or neighboring tabs. Checks include exact queries, the selected tab, reloads, changed zoom, scroll offsets, visible labels and the watch-page ID after a numbered link is clicked. These pages use the same sample results for different queries. The test stops at the watch page without media playback. Full screen expands the web view inside the test window. Badges use the document layout. The test does not measure microphone recognition, OS-level full screen, the user's browser profile or native Accessibility dispatch.

**Public pages.** Only the six listed tasks can run. Wisp checks the final URL and hit-tests visible results. It allows known canonical redirects such as a Wikipedia article title dropping an initial “the”. The main frame accepts HTTPS GET navigation to the test host and the GitHub homepage alias. Pages can load external resources. Wisp neither signs in nor responds to consent dialogs. Site changes, network problems and blocked redirects can cause failures. Public pages are closed automatically.

Run the same tests from Terminal in a logged-in graphical session. The last line below opts into contacting the listed sites. Remove `--quit-after` to leave the window open. The CLI prints JSON rows, a summary and a report path. A completed run can include failures. Inspect each status for automation.

```sh
wisp="$HOME/Applications/Wisp Tasks.app/Contents/MacOS/WhisperMouse"
"$wisp" --browser-test apple guided 2 local --quit-after
"$wisp" --browser-test mlx guided 2 local --quit-after
"$wisp" --browser-test apple guided 2 public --quit-after
```

To compare complete browser logs, redirect each CLI run to its own file and run `python3 scripts/browser-report.py first.log second.log`. The script rejects partial logs, unexpected dispatch, duplicate rows and changes to the task file. The report path in CLI output may identify your account. Keep raw logs private.

## Read the score

[The test file](../Benchmarks/tasks.tsv) contains 100 fixed phrases. Each half has 42 browser tasks, four desktop tasks and four requests that should produce no action. Each half includes 14 single-step, 25 two-step and seven three-step requests. The browser tasks include searches, numbered videos, comparisons across two sites, overlays, navigation and reading controls.

A pass requires the entire ordered array to match after [Swift validation](../Sources/Wisp/TaskPlan.swift). Nonempty answers must compile to native routes. An exact match does not establish that a site loaded or a click succeeded. A proposal can have up to four distinct steps. The validator checks allowed operations, their order and evidence in the request. Search terms must come from the normalized request. For example, the expected answer to “search youtube for the roman empire” is `["search:youtube:the roman empire"]`. Dropping “the” fails the comparison.

- **Refusal** means an empty array, `[]`. A valid nonempty plan on a refusal case counts as a false activation, even though the benchmark never executes it.
- **Invalid** means Swift rejected the proposal. **Error** means inference or decoding failed. Both count as failures, including on refusal cases. Three errors at the start stop the run.
- **p50, p95 and max** summarize available times in milliseconds, including failures. The first request can include model loading. These timings cover planning and validation. They exclude speech recognition, desktop actions and visible responses.

Completed tests save private Markdown reports under `~/Library/Application Support/WhisperMouse/TaskTests/`. Each report includes the model, prompt, phrase range, category totals and individual answers. You can delete reports from Finder.

See [measured results and failure analysis](benchmarks.md#written-browser-and-desktop-tasks) for the development Mac.

## Terminal

Use the executable inside the installed app so the test phrases and MLX helper come from the same build. The optional `--task-bench` shortcut opens the test window and starts a run without microphone or desktop permission checks.

```sh
wisp="$HOME/Applications/WhisperMouse.app/Contents/MacOS/WhisperMouse"
"$wisp" --task-bench
```

For a single dry run, `--text` reads one line of standard input and prints a proposed plan. Custom inputs are screened before inference. The benchmark also sends its fixed refusal cases to the model to check how it handles them.

```sh
printf '%s\n' 'search youtube for the roman empire' | "$wisp" --text apple guided
printf '%s\n' 'Open Notes on the right' | "$wisp" --text mlx direct
```

`--tasks` takes the model, prompt and set number. It prints a JSON result for each phrase, then a summary and report path.

| Set | Phrases |
|---|---|
| `0` | 1–50 |
| `1` | 51–100 |
| `2` | All 100 |

```sh
"$wisp" --tasks apple guided 0
"$wisp" --tasks mlx direct 1
```

For a side-by-side comparison from the project directory, save the CLI output from each run and use [task-report.py](../scripts/task-report.py). **Raw** counts exact answers before validation. **Pass** counts exact answers that passed validation. `--common` restricts the comparison to identical cases present in every log. The logs include the local report path, so check them before sharing.

```sh
mkdir -p .bench/tasks
"$wisp" --tasks apple guided 0 > .bench/tasks/apple.log
"$wisp" --tasks mlx guided 0 > .bench/tasks/mlx.log
python3 scripts/task-report.py --common .bench/tasks/apple.log .bench/tasks/mlx.log
```

## Explicit execution

**Only `--text` accepts `--execute`.** Adding that flag after the prompt explicitly authorizes one real action. The command can open Calculator or send a single search to YouTube, Google, GitHub or Wikipedia. The single action must agree with the native command check, the same app must be in front when dispatch begins, and planning must finish in under 12 seconds. Multi-step plans, arbitrary URLs, keyboard input, clicks and shell commands cannot run through this option.

```sh
printf '%s\n' 'Open Calculator' | "$wisp" --text apple careful --execute
```

A live search discloses the query to the browser and site and can appear in history. There is no separate spoken confirmation in this CLI path. Browser activation does not verify the resulting page. Use only your own non-sensitive requests. Keep `--execute` off when reviewing model output, and never pipe webpage or document text into a live command.
