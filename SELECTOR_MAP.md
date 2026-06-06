# X.com Compose-Post Selector Map

Captured via Playwright MCP dev-time exploration on 2026-06-04.
Use these in the runtime Python/Node Playwright script.

## Page

```
https://x.com/compose/post
```

Loads the modal compose dialog directly. If not authenticated, X redirects to `/i/jf/onboarding/web?mode=login`.

## Critical gotcha: duplicate elements

The compose page renders **two** of each composer element — one inside the modal `<div role="dialog">` and one as the inline composer on the home feed background. Selectors must scope to the modal:

```js
// WRONG — strict-mode violation, 2 matches
page.getByRole('textbox', { name: 'Post text' })

// RIGHT — scoped to modal
page.locator('div[role="dialog"][aria-labelledby]')
    .getByRole('textbox', { name: 'Post text' })
```

The modal is uniquely identifiable by `div[role="dialog"][aria-labelledby]` (the inline composer has no enclosing dialog).

## Selectors

| Element | Selector |
|---|---|
| Modal root | `div[role="dialog"][aria-labelledby]` |
| Caption textarea | `[data-testid="tweetTextarea_0"]` scoped to modal |
| Add photos/video button | `getByRole('button', { name: 'Add photos or video' })` (opens OS file chooser) |
| Hidden file input | After clicking above, use `page.setInputFiles()` on the resulting chooser |
| Post button | `getByRole('button', { name: 'Post' })` scoped to modal |
| Close button | `getByRole('button', { name: 'Close' })` scoped to modal |
| Upload status text | `text=Uploaded (100%)` — appears when transcode done |
| Remove media button | `getByRole('button', { name: 'Remove media' })` |

## Stable test IDs (preferred over text labels for i18n safety)

- `data-testid="tweetTextarea_0"` — caption box
- (Other testids to discover when needed)

## First-run modals to dismiss

X shows educational modals once per profile. Runtime script needs a guard:

1. **Review your email** — `getByRole('button', { name: "Yes, that's correct" })`
2. **Introducing Downloadable Videos** — `getByRole('button', { name: 'Got it' })`
3. Likely more on different feature releases — script should poll for any visible `<button>Got it</button>` / `<button>Dismiss</button>` / `<button>Continue</button>` at startup.

Pattern:
```js
for (const label of ["Got it", "Dismiss", "Continue", "Yes, that's correct"]) {
  const btn = page.getByRole('button', { name: label });
  if (await btn.isVisible().catch(() => false)) await btn.click();
}
```

## File upload flow

1. Click **Add photos or video** → OS file chooser opens
2. `page.setInputFiles(path)` on the chooser (Playwright auto-intercepts)
3. Wait for status `Uploaded (100%)`
4. Post button transitions from `[disabled]` to enabled
5. Caption is optional — video alone enables Post

## Refs are dev-time only

Element refs like `[ref=e165]` change on every DOM mutation (any X re-render). **Never use refs in the runtime script.** Use role + name + scoping selectors only — they survive UI rewrites far longer.

## Confirmed end-to-end working

- ✅ Persistent profile auth (`~/.x-automation-profile`)
- ✅ Navigate to `/compose/post` without re-login
- ✅ Upload mp4 via Add photos or video button
- ✅ X transcodes to 100% in ~5s for a 66KB / 3s clip
- ✅ Type caption into modal textbox (scoped)
- ✅ Post button enables
- ✅ Final Post click submits and lands on timeline

## Success detection

After clicking Post, X may bounce through `/i/graduated-access?...` interstitial before landing on `/home`. Runtime script should NOT match exact redirect — instead:

```js
// Either of these signals success
await Promise.race([
  page.waitForURL('**/home', { timeout: 30000 }),
  page.waitForSelector(`article:has-text("${caption.slice(0, 40)}")`, { timeout: 30000 })
]);
```

Modal auto-closes on success. If it stays open with an error toast — capture text for diagnostics.

## Test video

```bash
ffmpeg -y -f lavfi -i testsrc=duration=3:size=640x360:rate=24 \
  -c:v libx264 -pix_fmt yuv420p -profile:v baseline -preset ultrafast \
  x-test.mp4
```

Output: 66KB H.264 baseline mp4, X-compatible.
