# Build in X

A native macOS app that turns a dropped selfie video into a posted X (Twitter) update — locally transcribed, AI-captioned in your voice, and posted via a bundled headless browser.

The full daily build-in-public loop in one window: drop video → transcribe → generate three caption options → pick and edit → post.

## What's inside

| Layer | Tech |
|---|---|
| GUI | SwiftUI, single window, dark Linear/Raycast-style theme |
| Transcription | `mlx-whisper` (Apple Silicon Metal-accelerated) running locally, bundled Whisper `small.en` |
| Caption generation | Claude CLI (`claude -p --output-format json --json-schema`) using a user-defined voice profile + per-content-type presets |
| Posting | Playwright driving a bundled Chromium session with a persistent profile (login once, reuse forever) |
| Packaging | Hand-rolled `.app` bundle with Python interpreter, packages, Chromium, ffmpeg, and Whisper model all bundled. Distributed as a DMG |

## Architecture

```
.
├── app/                            SwiftUI app
│   ├── Package.swift               SPM manifest
│   ├── Sources/BuildInX/           Swift sources (views, AppState, PythonRunner)
│   ├── build_app.sh                Full bundle build (downloads deps, ~5-10 min)
│   ├── rebuild_fast.sh             Incremental rebuild (Swift + scripts only, ~5s)
│   ├── build_dmg.sh                DMG packaging via create-dmg
│   └── HOW_TO_BUILD.md             Decision table of which script when
├── transcribe.py                   mlx-whisper wrapper, JSON output
├── gen_captions.py                 Claude CLI wrapper, voice + preset aware, JSON-schema enforced
├── post_video.py                   Playwright X-poster, persistent profile
├── pipeline.py                     CLI orchestrator (drop video → post end-to-end)
├── voice/
│   ├── style_distilled.md          Voice profile (tone, cadence, register)
│   ├── anti_patterns.md            LLM tells to ban (em-dashes, "delve", etc)
│   ├── bip_research.md             Cross-creator BIP convention notes
│   └── examples_master.example.jsonl   Template — populate your own `examples_master.jsonl` (gitignored)
├── presets/
│   ├── workflow.md                 "Shipped X" / process posts
│   ├── tool.md                     Recommending tools
│   ├── book.md                     Book quotes + reactions
│   ├── technews.md                 Hot takes on news
│   └── perspective.md              Opinions / takes
└── SELECTOR_MAP.md                 X.com DOM selectors + gotchas
```

## Requirements

- Apple Silicon Mac (arm64). x86_64 not currently supported.
- macOS 14 (Sonoma) or newer.
- Claude Code CLI installed and logged in OR `ANTHROPIC_API_KEY` env var set.
- For the dev path: `homebrew` + `ffmpeg` (the bundled `.app` ships its own ffmpeg).

## Quick start (dev)

```bash
# 1. Clone
git clone <this-repo>
cd build_in_x

# 2. Create venv + install Python deps for the standalone scripts
python3 -m venv venv
./venv/bin/pip install playwright mlx-whisper
./venv/bin/playwright install chromium

# 3. Populate your voice profile (see below)
cp voice/examples_master.example.jsonl voice/examples_master.jsonl
# edit voice/examples_master.jsonl with your own past posts/journal entries
# (optionally) edit voice/style_distilled.md to describe your tone

# 4. Use the CLI pipeline
./venv/bin/python pipeline.py \
    --video path/to/clip.mp4 \
    --type auto \
    --topic "what the post is about"
```

## Building the macOS .app

```bash
cd app

# Full bundle (downloads python-build-standalone, installs deps, bundles Chromium + ffmpeg + Whisper)
# ~5-10 minutes. Output: .build/BuildInX.app
bash build_app.sh

# Fast incremental rebuild after Swift / script edits (~5s)
bash rebuild_fast.sh

# Wrap into a distributable DMG (~30s)
bash build_dmg.sh
```

See [`app/HOW_TO_BUILD.md`](app/HOW_TO_BUILD.md) for the full decision table.

## Voice profile — make it sound like you

The model imitates `voice/examples_master.jsonl` + the rules in `voice/style_distilled.md`. Without populating these, captions come out generic.

Workflow:
1. Drop 5-30 of your own past writing samples (journal entries, old posts, chat messages) into `voice/examples_master.jsonl`. Each line is `{"text": "...", "mode": "casual|analytical", "topic": "..."}`. Mode and topic are optional but help.
2. Refine `voice/style_distilled.md` to describe your distinctive patterns (run-ons, lowercase habits, specific words you reach for, etc).
3. Refine `voice/anti_patterns.md` with phrases you specifically hate from AI output.

The distinction matters: `voice/` describes *how* you write. `presets/` describes *what type of post* you're making. Both apply to every generation.

## Distribution caveats

The bundled `.app` ships everything except:
- The recipient's Claude CLI login.
- macOS Gatekeeper trust (first launch requires right-click → Open on unsigned builds).

To go signed + notarized, you need an Apple Developer Program membership ($99/yr) and `codesign` / `xcrun notarytool` integration in `build_app.sh`.

## License

MIT. See `LICENSE`.
