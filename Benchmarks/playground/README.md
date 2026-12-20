# Field Notes

Open [index.html](index.html) directly in a browser. All stories, styles and controls are local. The search form only filters four built-in stories. Play toggles a highlight. No microphone, account, server or internet connection is needed for the page itself.

## Voice walkthrough

1. Start a WhisperMouse conversation with this page in front. Say “Select the search bar”, “Type Roman Empire”, then “Click Search button”. Confirm only the intended action if prompted.
2. Say “Open the second result”, “Scroll down” and “Stop”. Try “Click Related story”, then “Go back” twice.
3. Say “Click Play”. Pick one of the identical buttons by number. Check the ID in the footer against the story title.
4. Use “Show grid” and a series of numbers to reach the blue square. Say “Click”. A successful hit displays `canvas-square`.
5. Try Help, the star labeled Pin, Tools → Filter by → Oldest, and Start motion. Shuffle changes the positions of stories and shapes. For a repeatable layout append `?seed=48271` to the page URL.

## Automated checks

Run `Benchmarks/playground/test.sh` from the repository root on macOS with Swift Command Line Tools. An optional trial count between 1 and 100 replaces the default of 12. The script creates and removes a temporary executable inside this directory.

The runner compiles the production parser, ranking and context code, loads the page into a hidden WebKit view with an ephemeral data store, and supplies DOM-derived target descriptions. It sends a synthetic mouse event to the hit-tested element and compares the page's receipt against independently expected IDs and order. The suite also exercises form focus, Back navigation, duplicate labels, modal dialogs, theme changes, a nested menu, scrolling, a small icon, pixel targeting on canvas, and reordering after a click. A forced position change checks the adapter's stale-target rejection. A disabled button must remain inert.

The measured interval starts immediately before the WebKit dispatch request and ends when the receipt returns. It excludes recognition, target lookup and painting. Desktop Accessibility, physical input and production click revalidation require separate live tests.
