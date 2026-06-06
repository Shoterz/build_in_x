#!/usr/bin/env python3
"""Generate caption options for an X post via Claude CLI, in user voice + per-type preset.

Loads voice profile and per-content-type preset, optionally folds in video transcript +
links + free-form remarks, then asks Claude (with JSON-schema enforced output) for
3 caption options across distinct angles.

Usage:
    python gen_captions.py --type workflow --topic "shipped X tool"
    python gen_captions.py --type technews --topic "..." --transcript /path/transcript.txt
    python gen_captions.py --type perspective --topic "..." --remarks "make option 1 punchier"
    python gen_captions.py --type tool --topic "..." --links https://x.com/foo https://blog.bar
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path
from urllib.parse import unquote


_URL_RE = re.compile(r"https?://[^\s,]+")


def clean_url(raw: str) -> str | None:
    """Decode percent-encoding and extract first http(s) URL, stripping trailing punctuation."""
    decoded = unquote(raw).strip()
    match = _URL_RE.search(decoded)
    if not match:
        return None
    url = match.group(0).rstrip(".,;:)]}>\"'")
    return url or None


def sanitize_links(raw_links: list[str]) -> list[str]:
    out: list[str] = []
    for token in raw_links:
        for piece in re.split(r"[\s,]+", unquote(token).strip()):
            if not piece:
                continue
            cleaned = clean_url(piece)
            if cleaned and cleaned not in out:
                out.append(cleaned)
    return out

ROOT = Path(__file__).resolve().parent
VOICE_DIR = ROOT / "voice"
PRESETS_DIR = ROOT / "presets"

STYLE_FILE = VOICE_DIR / "style_distilled.md"
ANTI_PATTERNS_FILE = VOICE_DIR / "anti_patterns.md"


def load_text(path: Path) -> str:
    if not path.exists():
        return ""
    return path.read_text(encoding="utf-8").strip()


def list_presets() -> list[str]:
    return sorted(p.stem for p in PRESETS_DIR.glob("*.md"))


def build_schema(count: int, auto: bool = False) -> dict:
    props = {
        "captions": {
            "type": "array",
            "items": {"type": "string"},
            "minItems": count,
            "maxItems": count,
        }
    }
    required = ["captions"]
    if auto:
        props["detected_type"] = {
            "type": "string",
            "enum": sorted(p.stem for p in PRESETS_DIR.glob("*.md")),
        }
        required.append("detected_type")
    return {"type": "object", "properties": props, "required": required}


def build_system_prompt(preset_text: str, style_text: str, anti_text: str, count: int) -> str:
    return f"""You generate Twitter/X post captions in the user's voice.

Return JSON {{"captions": [...]}} with exactly {count} captions. Each caption follows a DIFFERENT angle as described in the preset below. Stay under 280 characters per caption.

Read the STYLE PROFILE and ANTI-PATTERNS carefully. They override generic LLM defaults. EMBODY the voice, don't announce it.

================ PRESET (content type) ================
{preset_text}

================ STYLE PROFILE (the voice) ================
{style_text}

================ ANTI-PATTERNS (NEVER EMIT) ================
{anti_text}

================ FINAL REMINDERS ================
- NO em-dashes anywhere
- NO emoji unless absolutely fitting (default zero)
- NO hashtags ever
- NO banned words from the anti-patterns list
- Each of the {count} captions takes a DIFFERENT angle from the preset
- Stay under 280 chars
"""


def build_auto_system_prompt(all_presets: dict[str, str], style_text: str, anti_text: str, count: int) -> str:
    presets_section = "\n\n".join(
        f"---------- preset: {name} ----------\n{body}"
        for name, body in all_presets.items()
    )
    return f"""You generate Twitter/X post captions in the user's voice. Auto-detect mode.

You will:
1. Read the topic and video transcript provided by the user.
2. Choose exactly ONE of the available content-type presets below that best fits the content.
3. Generate exactly {count} captions following THAT preset's angle definitions.
4. Return JSON: {{"detected_type": "<preset-name>", "captions": [c1, c2, c3]}}.

Pick the preset that best matches the content. Don't default to a single preset out of habit.

================ AVAILABLE PRESETS ================
{presets_section}

================ STYLE PROFILE (the voice — applies to ALL presets) ================
{style_text}

================ ANTI-PATTERNS (NEVER EMIT) ================
{anti_text}

================ FINAL REMINDERS ================
- detected_type must be one of: {", ".join(sorted(all_presets.keys()))}
- NO em-dashes anywhere
- NO emoji unless absolutely fitting (default zero)
- NO hashtags ever
- NO banned words from the anti-patterns list
- Each of the {count} captions takes a DIFFERENT angle from the CHOSEN preset
- Stay under 280 chars
"""


def build_user_prompt(topic: str, transcript: str, links: list[str], remarks: str) -> str:
    parts: list[str] = []
    topic = topic.strip()
    if topic:
        parts.append(f"Topic: {topic}")
    if transcript:
        parts.append(f"\nVideo transcript (use to ground content alignment):\n```\n{transcript.strip()}\n```")
    if not topic and not transcript:
        parts.append("Topic: Generate captions based on what the user might post next.")
    elif not topic:
        parts.append("\n(No explicit topic provided. Infer the subject from the transcript above.)")
    if links:
        joined = "\n".join(f"  - {url}" for url in links)
        parts.append(
            "\nLinks to include in caption (place naturally; last link gets the preview card if at end):\n"
            f"{joined}\n"
            "\nIMPORTANT about links: These URLs are EXTERNAL references the user is sharing — tools, repos, articles, or projects made by OTHER people, UNLESS the transcript or topic EXPLICITLY states 'I built X', 'I shipped X', 'my project', or similar first-person ownership. "
            "Do NOT claim the user created, shipped, or owns these linked things unless the source material says so word-for-word. "
            "Frame them as the user RECOMMENDING, SHARING, or POINTING TO external resources. Include the URLs verbatim — do not rephrase them."
        )
    if remarks:
        parts.append(f"\nExtra instructions for this post: {remarks.strip()}")
    return "\n".join(parts)


def run(
    type_name: str,
    topic: str,
    transcript: str,
    links: list[str],
    remarks: str,
    count: int,
    model: str,
) -> dict:
    if not shutil.which("claude"):
        return {"success": False, "error": "claude_cli_not_found"}

    style_text = load_text(STYLE_FILE)
    anti_text = load_text(ANTI_PATTERNS_FILE)

    if not style_text or not anti_text:
        return {"success": False, "error": "voice_profile_missing", "expected_dir": str(VOICE_DIR)}

    if not topic.strip() and not transcript.strip():
        return {"success": False, "error": "topic_or_transcript_required"}

    auto_mode = type_name == "auto"
    if auto_mode:
        all_presets = {p.stem: load_text(p) for p in PRESETS_DIR.glob("*.md")}
        if not all_presets:
            return {"success": False, "error": "no_presets_found", "expected_dir": str(PRESETS_DIR)}
        system_prompt = build_auto_system_prompt(all_presets, style_text, anti_text, count)
    else:
        preset_path = PRESETS_DIR / f"{type_name}.md"
        if not preset_path.exists():
            return {
                "success": False,
                "error": "unknown_preset",
                "requested": type_name,
                "available": list_presets(),
            }
        preset_text = load_text(preset_path)
        system_prompt = build_system_prompt(preset_text, style_text, anti_text, count)

    clean_links = sanitize_links(links)
    user_prompt = build_user_prompt(topic, transcript, clean_links, remarks)
    schema_json = json.dumps(build_schema(count, auto=auto_mode))

    cmd = [
        "claude", "-p",
        "--model", model,
        "--output-format", "json",
        "--json-schema", schema_json,
        "--append-system-prompt", system_prompt,
        user_prompt,
    ]

    proc = subprocess.run(cmd, capture_output=True, text=True, timeout=180)
    if proc.returncode != 0:
        return {
            "success": False,
            "error": "claude_cli_failed",
            "code": proc.returncode,
            "stderr": proc.stderr.strip()[:500],
        }

    try:
        envelope = json.loads(proc.stdout)
    except json.JSONDecodeError as e:
        return {"success": False, "error": "envelope_parse_failed", "message": str(e)}

    if envelope.get("is_error"):
        return {
            "success": False,
            "error": "claude_returned_error",
            "message": envelope.get("result", "")[:500],
        }

    structured = envelope.get("structured_output") or {}
    captions = structured.get("captions")
    if not isinstance(captions, list) or len(captions) != count:
        return {
            "success": False,
            "error": "schema_violation",
            "structured_output": structured,
        }

    result = {
        "success": True,
        "captions": captions,
        "type": type_name,
        "cost_usd": envelope.get("total_cost_usd"),
        "duration_ms": envelope.get("duration_ms"),
        "model": model,
    }
    if auto_mode:
        result["detected_type"] = structured.get("detected_type")
    return result


def main() -> int:
    ap = argparse.ArgumentParser(description="Generate caption options in user voice")
    ap.add_argument("--type", default="auto", help=f"Content type preset, or 'auto' (one of: auto, {', '.join(list_presets())})")
    ap.add_argument("--topic", default="", help="What the post is about (optional if --transcript provided)")
    ap.add_argument("--transcript", default="", help="Video transcript text OR path to .txt file")
    ap.add_argument("--links", nargs="*", default=[], help="URLs to include in caption")
    ap.add_argument("--remarks", default="", help="Free-form extra instructions")
    ap.add_argument("--count", type=int, default=3, help="Number of caption options")
    ap.add_argument("--model", default="haiku", help="Claude model alias")
    args = ap.parse_args()

    transcript = args.transcript
    if transcript and len(transcript) < 1024 and "\n" not in transcript:
        try:
            p = Path(transcript).expanduser()
            if p.exists():
                transcript = p.read_text(encoding="utf-8")
        except (OSError, ValueError):
            pass

    try:
        result = run(
            type_name=args.type,
            topic=args.topic,
            transcript=transcript,
            links=args.links,
            remarks=args.remarks,
            count=args.count,
            model=args.model,
        )
    except subprocess.TimeoutExpired:
        result = {"success": False, "error": "claude_cli_timeout"}
    except Exception as exc:
        result = {"success": False, "error": "exception", "message": str(exc)}

    print(json.dumps(result, ensure_ascii=False))
    return 0 if result.get("success") else 2


if __name__ == "__main__":
    sys.exit(main())
