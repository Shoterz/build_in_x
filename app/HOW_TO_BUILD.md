# How to build & launch BuildInX

All commands run from `&lt;project-root&gt;/app/`.

```bash
cd app  # from the cloned project root
```

## Three scripts, three jobs

| Script | What it does | When to use | Time |
|---|---|---|---|
| `bash rebuild_fast.sh` | Recompile Swift + recopy Python scripts/voice/presets into .app | You edited any `.swift` or `.py` or `voice/`/`presets/` file | ~5s |
| `bash build_app.sh` | Full rebuild from scratch. Re-downloads Python deps + Chromium + Whisper model. | You added/upgraded a Python package, OR first ever build | ~5-10 min |
| `bash build_dmg.sh` | Wrap the `.app` into a `.dmg` for installing or sharing | After build_app.sh or rebuild_fast.sh, when you want a distributable | ~30s |

## Launch options

After any rebuild, three ways to run:

```bash
# 1. Run the bundled .app directly (uses bundled Python + Chromium)
open .build/BuildInX.app

# 2. Run the dev binary (fast iteration, uses your project's venv at ../venv)
.build/debug/BuildInX

# 3. Open the installed copy (if you dragged the DMG-installed .app to /Applications)
open -a "Build in X"
```

## The "I just made a small change" loop (90% of the time)

You edit a Swift view or a Python script. You want to see the change.

```bash
bash rebuild_fast.sh
open .build/BuildInX.app
```

That's it. ~7 seconds total.

## The "I want to share / re-install" loop

Need a new DMG with your latest changes.

```bash
bash rebuild_fast.sh    # or build_app.sh if deps changed
bash build_dmg.sh
open .build/BuildInX.dmg
```

## When you actually need build_app.sh (full rebuild)

- First time ever building on this machine
- You ran `pip install` to add a new Python dep
- You upgraded mlx-whisper or playwright
- You deleted `.build/` or `build_assets/`
- Something broke and you want a clean slate

Otherwise rebuild_fast.sh is enough.

## Using Xcode IDE if you prefer

```bash
open Package.swift   # Xcode opens the SPM project
```

In Xcode:
- Cmd+B compiles
- Cmd+R runs the raw binary (dev mode, uses project venv)
- Breakpoints + debugger work

Xcode WON'T produce the bundled .app — you still need `rebuild_fast.sh` or `build_app.sh` for that.

## Permanent install

```bash
# Once, after building DMG:
open .build/BuildInX.dmg
# drag "Build in X" to /Applications, eject DMG

# First launch on this Mac: right-click Build in X.app → Open → Open (Gatekeeper warning, one-time)

# After install, open anytime via:
open -a "Build in X"
# or Spotlight: Cmd+Space → "Build in X" → Enter
```

## Quick reference

```bash
# Edit Swift / Python → see it
bash rebuild_fast.sh && open .build/BuildInX.app

# Edit Python deps → see it
bash build_app.sh && open .build/BuildInX.app

# Share / re-install
bash rebuild_fast.sh && bash build_dmg.sh && open .build/BuildInX.dmg
```

## What you did → which command to run

The most important table in this doc. Print it. Stick it to the wall.

| What you did | Run this | Why |
|---|---|---|
| Edited a `.swift` view, fixing a bug | `bash rebuild_fast.sh && open .build/BuildInX.app` | Swift code changes only. Skip Python re-bundling. ~5s. |
| Edited `gen_captions.py` to tweak the prompt | `bash rebuild_fast.sh && open .build/BuildInX.app` | Python script edits ≠ Python dep change. Scripts are copied fresh. ~5s. |
| Edited `voice/style_distilled.md` or any preset MD | `bash rebuild_fast.sh && open .build/BuildInX.app` | Voice / preset assets re-copied into the bundle. ~5s. |
| Ran `pip install some_new_lib` to add a package | `bash build_app.sh && open .build/BuildInX.app` | Site-packages must be rebuilt with the new dep. ~5-10 min. |
| Upgraded mlx-whisper or playwright | `bash build_app.sh && open .build/BuildInX.app` | Same as above. Re-installs deps in the bundle. ~5-10 min. |
| Want fresh DMG to install on another Mac or re-install on this one | `bash rebuild_fast.sh && bash build_dmg.sh && open .build/BuildInX.dmg` | rebuild_fast first to get latest changes into .app, then DMG-package it. ~30s. |
| Want fresh DMG AND you just changed Python deps | `bash build_app.sh && bash build_dmg.sh && open .build/BuildInX.dmg` | Full rebuild + DMG. Use after pip changes. ~5-10 min. |
| Just want to relaunch the app you already built | `pkill -f BuildInX; open .build/BuildInX.app` | Kill existing instance first so you don't run a stale copy. |

### Rule of thumb

**`rebuild_fast.sh` is the answer 90% of the time.**

`build_app.sh` only when you ran `pip install`. Most days, you won't.

**Python dependency change** means: you added a NEW package (`pip install foo`) or upgraded an EXISTING package (`pip install --upgrade foo`). Editing `.py` script files = NOT a dep change.
