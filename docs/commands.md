# Speaking to WhisperMouse

Wait for **Listening** or **Practice** before speaking. **Control–Option–Escape** is the emergency stop, even during recognition.

- **One command** · Hold **Control–Option–Space** until the last sound. Releasing it finalizes the command and can leave movement running.
- **Conversation** · Tap **Right Shift** alone for less than 450 ms. Leave a short pause between commands. Tap again to end listening. **Control–Option–C** works too. Under **Settings → Voice** you can disable **Tap Right Shift to start or pause listening** or enable **Also use F6 as a listening toggle**. F6 is off by default.
- **Practice** · Choose **50-command test…** from the menu bar and select **Start & save results** for a [local scorecard](troubleshooting.md#the-50-command-test). During the test, commands are scored without controlling the Mac. Use Right Shift or F6 if enabled to pause or resume the test. Choose **That was noise** if background sound advanced a prompt. Close the test window to return to Settings.

## Stop, pause or approve

| Say | Effect |
|---|---|
| “Stop”, “There”, “Freeze”, “Cancel”, “Never mind” | Stop movement, release a held mouse button, dismiss overlays and cancel pending work. Conversation stays open. |
| “Pause listening”, “Stop listening” | End the session and forget recent targets and movement. |
| “Confirm action” | Approve the highlighted request in the same app. The request expires after 12 seconds. |

“Pause” by itself is a media command. “Yes” does not confirm. If you have any doubt about a target, say “Cancel” and pick again. An interruption cannot undo input already delivered.

## Pointer and scroll

| Task | Examples |
|---|---|
| Start continuous movement | “Move left”, “Move down”, “Go diagonally down right”, “Move up left” |
| Nudge | “Up a little”, “Move slightly to the right” |
| Adjust movement | “Faster”, “Slower”, “Half speed”, “Precision mode”, “Normal speed” |
| Continue in the last direction | “Keep going”, “A little further” |
| Click at the pointer | “Click”, “Double click”, “Right click” |
| Drag | “Drag this”, then “Confirm action”, “Move left”, “Drop it here” |
| Scroll continuously | “Scroll down”, “Scroll up”, “Start scrolling” |
| Scroll a short distance | “Scroll down a little”, “Scroll up a little” |
| Seek a section | “Scroll to the comments”, “Scroll to the top”, “Scroll to the bottom” |

The wheel scrolls the area under the pointer. To move it over the article first, use the grid. “Scroll down to the comments” looks for a visible English comments heading or label exposed through Accessibility. It stops on a match or after about nine seconds. Say “Stop” to end the search early. “A little further” makes one small movement. “Keep going” starts continuous movement again. Stopping a drag releases the button where the pointer is.

**Settings → Control** adjusts pointer speed, acceleration and scroll speed. Optional landing assistance can center the pointer on a nearby verified control when stopping. Leave it off for exact positioning.

## Find a target

- **By name** · “Click Settings”, “Select the search bar”, “Click Roman roads”, “Open the second result”. An ordinal depends on the order and labels of visible controls. For “Open the second video” and “Open the second result”, the app estimates which links represent content.
- **By number** · “Show numbers”, “Show buttons”, “Show links” or “Show clickable things”. Say “Seven”, “Click twelve”, “Double click three” or “Open five in a new tab”. Each page has up to 24 badges. The same number can point to a different control after paging. Say “More numbers” for another page, “Back one level” for the previous page or “Hide numbers” to dismiss.
- **By position** · Say “Show grid” for the display under the pointer or “Focus on current window” for the active window. “Next display” changes displays. The cells run from 1 at top left to 9 at bottom right. Say “Six”, pause, then “Two”, pause, then “Nine”. Each step moves the pointer into a smaller region. Say “Click” when aligned. Use “Back one level” to widen the area or “Hide grid” to leave it.
- **By appearance** · With visual search enabled, try “Click the blue button”. Check the highlight. Every OCR or model suggestion requires “Confirm action”. Use the grid if visual search is unavailable or inaccurate.

A numbered badge selects a control. A grid number only moves the pointer. A click may be blocked when the app cannot verify the control or location.

## Corrections and repeats

| Say | Meaning |
|---|---|
| “The other one”, “The second one” | Choose from recent candidates. Several choices can produce another set of badges. |
| “The one below”, “The one above”, “No, I meant the left one” | Look for a nearby control or disambiguate visible choices. |
| “That button again”, “Open it in a new tab” | Try to find the recent control again in the active window. |
| “Same thing”, “Do that twice” | Repeat a supported movement, speed, window, zoom, tab navigation, seek or volume command. |

Try “Open the second result”, then “Go back”. Wait for the list to reappear and say “No, the other one”. If more than one alternative remains, pick a badge by number. If you meant a neighbor in the list, try “The one below”.

During continuous movement a relative selection stops the motor first. Repeat the selection while stationary. Switching apps dismisses the active selection and cancels pending confirmations. Return to the same window within two minutes to try a follow-up. WhisperMouse looks for the earlier controls again using their labels, roles and positions. If names changed or a new window opened, use “Show links” to start over. Visual suggestions are excluded from this history.

## Multi-step commands

Speak a complete phrase in one turn. If you like to pause between clauses, keep push-to-talk held through the last word. Watch the step indicator and say “Stop” to cancel remaining work. Earlier steps can leave a window open or a page loaded.

| Say | What happens |
|---|---|
| “Search YouTube for Roman history” or “Find Roman history on YouTube” | Asks before sending the query. Also supports Google, GitHub and English Wikipedia. Try “Look up Roman roads on Wikipedia”. |
| “Search YouTube for Roman history and open the second video” | After confirmation, searches YouTube and tries to open the second qualifying video. Specify first through tenth. |
| “Open GitHub and show links” | Opens the site and checks the page before showing badges. Also try “Go to Google and show the grid”. Links, buttons, numbers and grid are supported on the four sites above. |
| “Put Safari and Notes side by side” or “Open Safari on the left and Notes on the right” | Opens two different supported apps and fits their active windows to opposite halves of the display under the pointer. |
| “Show me the three most recent PDFs in Downloads” | Opens Downloads in Finder and selects the requested number by modification date. Use one through ten. |
| “Show me information about the three most recent PDFs in Downloads” | Also sends Get Info if Finder exposes the exact selection. |

**Before a site search**, check the displayed site, query and any requested video number. Say “Confirm action” in the same window within 12 seconds or “Cancel”. One approval covers the search and requested video. The browser sends the query to the site. These site commands use the supported browser in front, including Comet, then the supported default browser or Safari. Keep queries short, up to 120 normalized characters. Sensitive phrases, long digit sequences and extra action clauses can be rejected.

The combined YouTube command counts visible, labeled links to distinct YouTube watch pages in screen order. It needs the matching search URL and a stable video link exposed by Accessibility. Shorts, duplicates and some promoted links are filtered, so numbering can differ from the page. If the choice matters, leave off the video step and say “Show links” after the results appear.

## Local suggestions

Try “Could you find mechanical keyboard firmware on GitHub?” or “Bring up Notes and put it on the right side of the screen.” If the native commands miss, an available local model may propose a short plan. Check each step and say “Confirm action” within 12 seconds or “Cancel”. A new utterance while the model is working discards the unfinished proposal. The display, window and active browser must still support the proposed actions.

Choose **Settings → Start → Local planner** to select Apple, optional Qwen3 MLX, or Off. Automatic prefers Apple when available. Model requests use final speech only. This feature supports named sites, simple browser navigation, bounded scrolling, overlays, video selection and a small set of apps. Browser policy determines whether an external URL opens in a tab or window. A model cannot submit a form, type arbitrary text or run a shell command. Try the [100 written tasks](planner.md) to compare plans.

## Browsing, text and apps

| Task | Examples and limits |
|---|---|
| Open an installed app or folder | “Open Safari”, “Switch to Finder”, “Open Preview”, “Go to Downloads”, “Open Documents”, “Open Desktop”. The launch list is in [Intent.swift](../Sources/Wisp/Intent.swift). |
| Open a site | “Go to YouTube”, “Open Wikipedia”, “Go to example dot com”. This opens an HTTPS domain. |
| Browse | “Go back”, “Forward”, “Refresh”, “Address bar”, “Find”, “Next tab”, “Previous tab”, “New tab”, “Close tab”. Close tab requires a supported browser and confirmation. If the cursor is in an editable field, Back or Forward may move the insertion point instead of navigating. |
| Display and media | “Zoom in”, “Zoom out”, “Full screen”, “Play”, “Pause”, “Volume up”, “Volume down”, “Skip forward a little”, “Rewind”. Play and pause both toggle macOS media playback. Seeking sends an arrow key in a browser and depends on player focus. |
| Enter text | Focus a regular editable field first. “Type local voice control” inserts words. “Search for Roman roads” types the query, then asks before pressing Return. Sites can send suggestions while you type. |
| Work with selections | “Select all”, “Copy”. In Finder, “Select the three most recent PDFs” requires three PDFs in Downloads and selects them by modification date. “Show me their information” sends Get Info. |
| Arrange windows | “Put this window on the left”, “Move window right”, “Center window”, “Maximize this window”, “Open Preview on the right”, “Switch applications”. Some windows restrict resizing. Preview may need a document open before it has a window to move. |

Direct dictation and searches in an editable field preserve recognized capitalization and accents when the prefix is clear. Site searches above use normalized text. A final period is removed. “Type coffee and then click” inserts those words as text. In **Shortcuts → Spelling in searches and dictated text**, map “whisper mouse” to “WhisperMouse” to preserve a name. The replacement is applied after classifying the command. It cannot add actions. Keep confidential information out of dictated text and saved phrases.

## Personal shortcuts

In **Settings → Shortcuts**, enter a phrase such as “Reading mode” and a supported command such as “Enter full screen and start scrolling”. Save it, then use the phrase on its own. You can also say “When I say dashboard, open this application” while a supported application is active. Check the prompt and say “Confirm action”.

Join up to four supported actions with “and” or “and then”. The app checks the plan before executing it. If a step needs confirmation or numbered selection, the sequence stops there. Issue the remaining commands separately. Allow pages and apps to load between commands.

If the transcript repeatedly shows the same wrong words, enable **Show live transcript** under **Voice**. In **Settings → Start → Practice without controlling other apps**, say the troublesome phrase and choose **Correct…** after it finishes. This pauses listening and fills **When I say** with the recognized phrase. Enter a supported command under **Do this** and choose **Save**. This creates a shortcut for the whole phrase without training the speech model. Choose distinctive phrases that are unlikely to occur in ordinary conversation. To undo a correction, choose **Shortcuts → Remove** for that phrase.

## Basic French commands

With TDT v3 active, enable **Voice → Recognize basic French commands**. Try “Ouvre Safari”, “Affiche la grille”, “Deux”, “Clique”, “Défile vers le bas”, “Moins vite”, “Arrête” and “Retour”. This is a small translation table for final transcripts. English remains available. Use “Confirm action” for confirmations and the emergency shortcut for immediate cancellation.
