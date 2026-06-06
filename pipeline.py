#!/usr/bin/env python3
"""Orchestrate: video -> transcribe -> generate captions -> pick -> post to X.

Usage:
    python pipeline.py --video clip.mp4 --type workflow --topic "shipped X"
    python pipeline.py --video clip.mp4 --type technews --topic "..." --remarks "punchier"
    python pipeline.py --video clip.mp4 --type tool --topic "..." --links https://...
    python pipeline.py --video clip.mp4 ... --dry-run         # skip the actual Post click
    python pipeline.py --video clip.mp4 ... --skip-transcribe # don't call whisper

Output:
    Human-readable progress on stderr.
    Final JSON result on stdout.
"""
import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
PYTHON = sys.executable
PRESETS_DIR = ROOT / "presets"


def log(msg: str) -> None:
    print(msg, file=sys.stderr, flush=True)


def list_presets() -> list[str]:
    return sorted(p.stem for p in PRESETS_DIR.glob("*.md"))


def run_subscript(script: str, args: list[str]) -> dict:
    proc = subprocess.run(
        [PYTHON, str(ROOT / script), *args],
        capture_output=True,
        text=True,
        timeout=600,
    )
    try:
        result = json.loads(proc.stdout.strip().splitlines()[-1])
    except (json.JSONDecodeError, IndexError):
        return {
            "success": False,
            "error": "subscript_output_parse_failed",
            "script": script,
            "stdout": proc.stdout[-500:],
            "stderr": proc.stderr[-500:],
            "code": proc.returncode,
        }
    if proc.returncode != 0 and result.get("success", True):
        result["success"] = False
        result["exit_code"] = proc.returncode
    return result


def transcribe(video: str) -> dict:
    log(f"[transcribe] running mlx-whisper on {video} ...")
    result = run_subscript("transcribe.py", ["--video", video])
    if result.get("success"):
        transcript = result.get("transcript", "")
        log(f"[transcribe] done in {result.get('duration_s')}s, {len(transcript)} chars")
    else:
        log(f"[transcribe] FAILED: {result.get('error')} {result.get('message','')}")
    return result


def generate_captions(
    type_name: str,
    topic: str,
    transcript: str,
    links: list[str],
    remarks: str,
    count: int,
    model: str,
) -> dict:
    log(f"[captions] generating {count} options (type={type_name}, model={model}) ...")
    args = [
        "--type", type_name,
        "--topic", topic,
        "--count", str(count),
        "--model", model,
    ]
    if transcript:
        args.extend(["--transcript", transcript])
    if remarks:
        args.extend(["--remarks", remarks])
    if links:
        args.append("--links")
        args.extend(links)
    result = run_subscript("gen_captions.py", args)
    if result.get("success"):
        log(f"[captions] done in {result.get('duration_ms')}ms, cost ${result.get('cost_usd', 0):.4f}")
    else:
        log(f"[captions] FAILED: {result.get('error')} {result.get('message','')}")
    return result


def post_to_x(video: str, caption: str, dry_run: bool) -> dict:
    log(f"[post] {'DRY RUN — ' if dry_run else ''}posting to X ...")
    args = ["--video", video, "--caption", caption]
    if dry_run:
        args.append("--dry-run")
    result = run_subscript("post_video.py", args)
    if result.get("success"):
        if dry_run:
            log(f"[post] dry run OK. Ready to post: {result.get('ready_to_post')}")
        else:
            log(f"[post] posted. status_url: {result.get('status_url')}")
    else:
        log(f"[post] FAILED: {result.get('error')} {result.get('message','')}")
    return result


def prompt_choice(captions: list[str]) -> str | int:
    """Print captions and ask user to pick. Returns int index, or 'r' / 'q'."""
    print("\n" + "=" * 70, file=sys.stderr)
    print("CAPTION OPTIONS", file=sys.stderr)
    print("=" * 70, file=sys.stderr)
    for i, c in enumerate(captions, 1):
        print(f"\n--- Option {i} ---\n{c}", file=sys.stderr)
    print("\n" + "=" * 70, file=sys.stderr)

    while True:
        try:
            ans = input("Pick [1/2/3], (r)egenerate, or (q)uit: ").strip().lower()
        except EOFError:
            return "q"
        if ans in ("1", "2", "3"):
            return int(ans) - 1
        if ans in ("r", "q"):
            return ans
        print("Invalid. Type 1, 2, 3, r, or q.", file=sys.stderr)


def main() -> int:
    presets = list_presets()
    ap = argparse.ArgumentParser(description="Pipeline: video -> transcript -> captions -> pick -> post")
    ap.add_argument("--video", required=True, help="Path to selfie video to post")
    ap.add_argument("--type", default="workflow", choices=presets, help=f"Content preset (one of: {', '.join(presets)})")
    ap.add_argument("--topic", required=True, help="What the post is about (text)")
    ap.add_argument("--remarks", default="", help="Free-form extra instructions for caption gen")
    ap.add_argument("--links", nargs="*", default=[], help="URLs to include")
    ap.add_argument("--count", type=int, default=3)
    ap.add_argument("--model", default="haiku")
    ap.add_argument("--skip-transcribe", action="store_true", help="Skip whisper step")
    ap.add_argument("--dry-run", action="store_true", help="Stop before actually posting")
    ap.add_argument("--auto-pick", type=int, default=None, help="Skip prompt, pick option 1/2/3 (for batch use)")
    args = ap.parse_args()

    video_path = Path(args.video).expanduser().resolve()
    if not video_path.exists():
        print(json.dumps({"success": False, "error": "video_not_found", "path": str(video_path)}))
        return 1

    # 1. Transcribe
    transcript = ""
    if not args.skip_transcribe:
        t_result = transcribe(str(video_path))
        if t_result.get("success"):
            transcript = t_result.get("transcript", "")
        else:
            log("[pipeline] continuing without transcript")

    # 2. Generate captions (with regen loop)
    chosen_caption = None
    last_caption_result = None
    while chosen_caption is None:
        c_result = generate_captions(
            type_name=args.type,
            topic=args.topic,
            transcript=transcript,
            links=args.links,
            remarks=args.remarks,
            count=args.count,
            model=args.model,
        )
        last_caption_result = c_result
        if not c_result.get("success"):
            print(json.dumps({"success": False, "error": "captions_failed", "details": c_result}))
            return 2
        captions = c_result.get("captions", [])

        if args.auto_pick is not None:
            if 1 <= args.auto_pick <= len(captions):
                chosen_caption = captions[args.auto_pick - 1]
                break
            else:
                print(json.dumps({"success": False, "error": "auto_pick_out_of_range"}))
                return 2

        choice = prompt_choice(captions)
        if choice == "q":
            print(json.dumps({"success": False, "error": "user_quit"}))
            return 0
        if choice == "r":
            log("[pipeline] regenerating ...")
            continue
        chosen_caption = captions[choice]

    log(f"[pipeline] chosen caption: {chosen_caption!r}")

    # 3. Post
    p_result = post_to_x(str(video_path), chosen_caption, args.dry_run)
    if not p_result.get("success"):
        print(json.dumps({
            "success": False,
            "error": "post_failed",
            "chosen_caption": chosen_caption,
            "post_result": p_result,
        }))
        return 2

    print(json.dumps({
        "success": True,
        "chosen_caption": chosen_caption,
        "status_url": p_result.get("status_url"),
        "dry_run": args.dry_run,
        "caption_cost_usd": last_caption_result.get("cost_usd"),
        "type": args.type,
        "transcript_chars": len(transcript),
    }))
    return 0


if __name__ == "__main__":
    sys.exit(main())
