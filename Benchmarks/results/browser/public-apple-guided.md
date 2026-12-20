# WhisperMouse browser test · Public websites

Saved 2026-12-20T16:39:42Z · Model AFM 3 Core Advanced · 8192 tokens · Prompt guided

**5/6 browser states verified (83.3%) · 0 refused · 1 blocked · 0 skipped**

Only a pass verifies the requested browser state. The score excludes skipped tasks and the reject and desktop categories.

Local searches use sample pages. Video checks end at the correct watch page without media playback. Full screen expands the web view within the window. Overlays use the page layout. This test excludes microphone input and macOS Accessibility actions.

## Outcomes

| Status | All records | Browser tasks | Reject | Desktop |
|---|---:|---:|---:|---:|
| pass | 5 | 5 | 0 | 0 |
| mismatch | 0 | 0 | 0 | 0 |
| invalid | 0 | 0 | 0 | 0 |
| error | 0 | 0 | 0 | 0 |
| failed | 0 | 0 | 0 | 0 |
| blocked | 1 | 1 | 0 | 0 |
| skipped | 0 | 0 | 0 | 0 |
| refused | 0 | 0 | 0 | 0 |

Refused means the model correctly declined a negative test. Blocked means validation rejected a proposal or the browser blocked a destination. Skipped means intentionally excluded.

## Browser timing in milliseconds

| Phase | Samples | p50 | p95 | Max |
|---|---:|---:|---:|---:|
| Planning | 6 | 511.2 | 573.7 | 573.7 |
| Execution | 6 | 460.8 | 3654.2 | 3654.2 |
| Planning + execution | 6 | 1014.2 | 4227.9 | 4227.9 |

Nearest-rank percentiles include measured failures. A dash means no positive finite time was recorded. Combined times require both phases for the same task.

## Individual tasks

| # | Category | Input | Expected plan | Actual plan | Status | Observed state or reason | Planning (ms) | Execution (ms) |
|---:|---|---|---|---|---|---|---:|---:|
| 1 | search | search youtube for the roman empire | &#91;&#34;search&#58;youtube&#58;the roman empire&#34;&#93; | &#91;&#34;search&#58;youtube&#58;the roman empire&#34;&#93; | pass | Verified youtube results | 511.2 | 1620.0 |
| 5 | search | Run a Google search for how to photograph the northern lights&#46; | &#91;&#34;search&#58;google&#58;how to photograph the northern lights&#34;&#93; | &#91;&#34;search&#58;google&#58;how to photograph the northern lights&#34;&#93; | blocked | Consent redirect blocked&#44; no interaction | 499.9 | 142.4 |
| 8 | browse | Open Wikipedia and show me all the links&#46; | &#91;&#34;visit&#58;wikipedia&#34;&#44;&#34;show&#58;links&#34;&#93; | &#91;&#34;visit&#58;wikipedia&#34;&#44;&#34;show&#58;links&#34;&#93; | pass | Verified wikipedia home · Displayed 10 links | 556.5 | 457.7 |
| 9 | search | Could you look up the Antikythera mechanism on Wikipedia&#63; | &#91;&#34;search&#58;wikipedia&#58;the antikythera mechanism&#34;&#93; | &#91;&#34;search&#58;wikipedia&#58;the antikythera mechanism&#34;&#93; | pass | Verified wikipedia results | 573.7 | 3654.2 |
| 25 | search | On GitHub&#44; search for offline trail maps&#46; | &#91;&#34;search&#58;github&#58;offline trail maps&#34;&#93; | &#91;&#34;search&#58;github&#58;offline trail maps&#34;&#93; | pass | Verified github results | 523.2 | 1402.4 |
| 40 | browse | Take me to the GitHub homepage&#46; | &#91;&#34;visit&#58;github&#34;&#93; | &#91;&#34;visit&#58;github&#34;&#93; | pass | Verified github home | 455.8 | 460.8 |
