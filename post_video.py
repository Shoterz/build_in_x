#!/usr/bin/env python3
"""Post a video to X via Playwright using a persistent browser profile.

Usage:
    python post_video.py --video /path/to/clip.mp4 --caption "hello world"

Output:
    JSON object on stdout: {"success": bool, "status_url": str|null, "error": str|null, ...}
    Exit code 0 on success, 2 on declared failure, 1 on exception.
"""
import argparse
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright, TimeoutError as PWTimeout, Page

X_COMPOSE_URL = "https://x.com/compose/post"
DEFAULT_PROFILE = str(Path.home() / ".x-automation-profile")

DISMISS_LABELS = [
    "Got it",
    "Dismiss",
    "Continue",
    "Yes, that's correct",
    "Not now",
    "Maybe later",
]


def dismiss_overlays(page: Page) -> None:
    for label in DISMISS_LABELS:
        try:
            btn = page.get_by_role("button", name=label, exact=True).first
            if btn.is_visible(timeout=300):
                btn.click(timeout=2000)
                page.wait_for_timeout(400)
        except Exception:
            pass


def extract_status_url(page: Page, caption: str, handle: str | None) -> str | None:
    snippet = (caption or "").strip()[:30]
    try:
        if snippet:
            time_el = page.locator(
                f'article:has-text("{snippet}") a[href*="/status/"] time'
            ).first
        elif handle:
            time_el = page.locator(
                f'article a[href*="/{handle}/status/"] time'
            ).first
        else:
            return None
        href = time_el.evaluate("el => el.closest('a').getAttribute('href')")
        return f"https://x.com{href}" if href else None
    except Exception:
        return None


def post_video(
    video: str,
    caption: str,
    user_data_dir: str,
    headless: bool,
    upload_timeout_ms: int = 180_000,
    dry_run: bool = False,
) -> dict:
    with sync_playwright() as p:
        ctx = p.chromium.launch_persistent_context(
            user_data_dir=user_data_dir,
            headless=headless,
            viewport={"width": 1280, "height": 900},
            args=["--disable-blink-features=AutomationControlled"],
        )
        try:
            page = ctx.pages[0] if ctx.pages else ctx.new_page()
            page.goto(X_COMPOSE_URL, wait_until="domcontentloaded", timeout=30_000)
            page.wait_for_timeout(1500)

            if "/login" in page.url or "/onboarding" in page.url:
                return {
                    "success": False,
                    "error": "not_logged_in",
                    "message": f"Redirected to {page.url}. Run interactive login first.",
                }

            dismiss_overlays(page)

            modal = page.locator('div[role="dialog"][aria-labelledby]')
            modal.first.wait_for(state="visible", timeout=15_000)

            with page.expect_file_chooser() as fc_info:
                modal.get_by_role("button", name="Add photos or video").click()
            fc_info.value.set_files(video)

            page.get_by_text("Uploaded (100%)").first.wait_for(timeout=upload_timeout_ms)

            if caption:
                textbox = modal.locator('[data-testid="tweetTextarea_0"]')
                textbox.click()
                textbox.fill(caption)

            dismiss_overlays(page)

            post_btn = modal.locator('button[data-testid="tweetButton"]').first
            post_btn.wait_for(state="visible", timeout=10_000)
            for _ in range(20):
                if post_btn.is_enabled():
                    break
                page.wait_for_timeout(250)

            if dry_run:
                return {
                    "success": True,
                    "dry_run": True,
                    "ready_to_post": post_btn.is_enabled(),
                    "caption": caption,
                }

            post_btn.click()

            try:
                page.wait_for_url("**/home", timeout=30_000)
            except PWTimeout:
                if "/compose" in page.url:
                    return {
                        "success": False,
                        "error": "post_did_not_submit",
                        "url": page.url,
                    }

            page.wait_for_timeout(2000)
            handle = None
            try:
                href = page.locator('a[aria-label="Profile"]').first.get_attribute("href")
                if href:
                    handle = href.strip("/").split("/")[0]
            except Exception:
                pass

            status_url = extract_status_url(page, caption, handle)
            return {
                "success": True,
                "status_url": status_url,
                "handle": handle,
                "caption": caption,
            }
        finally:
            ctx.close()


def main() -> int:
    ap = argparse.ArgumentParser(description="Post a video to X via Playwright")
    ap.add_argument("--video", required=True, help="Path to video file (mp4/mov)")
    ap.add_argument("--caption", default="", help="Post caption text")
    ap.add_argument(
        "--user-data-dir",
        default=DEFAULT_PROFILE,
        help=f"Persistent browser profile dir (default: {DEFAULT_PROFILE})",
    )
    ap.add_argument("--headless", action="store_true", help="Run without visible window")
    ap.add_argument("--dry-run", action="store_true", help="Stop before clicking Post")
    ap.add_argument(
        "--upload-timeout",
        type=int,
        default=180,
        help="Seconds to wait for upload + transcode",
    )
    args = ap.parse_args()

    video_path = Path(args.video).expanduser().resolve()
    if not video_path.exists():
        print(json.dumps({"success": False, "error": "video_not_found", "path": str(video_path)}))
        return 1

    profile_path = Path(args.user_data_dir).expanduser()
    profile_path.mkdir(parents=True, exist_ok=True)

    try:
        result = post_video(
            video=str(video_path),
            caption=args.caption,
            user_data_dir=str(profile_path),
            headless=args.headless,
            upload_timeout_ms=args.upload_timeout * 1000,
            dry_run=args.dry_run,
        )
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("success") else 2
    except Exception as exc:
        print(json.dumps({"success": False, "error": "exception", "message": str(exc)}))
        return 1


if __name__ == "__main__":
    sys.exit(main())
