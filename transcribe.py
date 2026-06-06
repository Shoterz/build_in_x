#!/usr/bin/env python3
"""Transcribe a video file via mlx-whisper.

Usage:
    python transcribe.py --video clip.mp4

Output:
    JSON on stdout: {"success": bool, "transcript": str, "language": str, "duration_s": float, ...}
"""
import argparse
import json
import sys
import time
from pathlib import Path

DEFAULT_MODEL = "mlx-community/whisper-base.en-mlx"


def transcribe(video: str, model_repo: str) -> dict:
    import mlx_whisper

    start = time.time()
    result = mlx_whisper.transcribe(
        video,
        path_or_hf_repo=model_repo,
        verbose=False,
    )
    elapsed = round(time.time() - start, 2)

    text = (result.get("text") or "").strip()
    lang = result.get("language") or ""
    return {
        "success": True,
        "transcript": text,
        "language": lang,
        "duration_s": elapsed,
        "model": model_repo,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Transcribe a video file with mlx-whisper")
    ap.add_argument("--video", required=True, help="Path to video/audio file")
    ap.add_argument("--model", default=DEFAULT_MODEL, help="MLX whisper HF repo or local path")
    args = ap.parse_args()

    path = Path(args.video).expanduser().resolve()
    if not path.exists():
        print(json.dumps({"success": False, "error": "file_not_found", "path": str(path)}))
        return 1

    try:
        result = transcribe(str(path), args.model)
    except Exception as exc:
        result = {"success": False, "error": "exception", "message": str(exc)}

    print(json.dumps(result, ensure_ascii=False))
    return 0 if result.get("success") else 2


if __name__ == "__main__":
    sys.exit(main())
