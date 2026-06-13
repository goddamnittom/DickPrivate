#!/usr/bin/env python3
"""
OSINT Username Research Tool - Check username presence across 500+ websites
Python port of OSINT-Username-Tool.ps1

Usage:
    python osint_username_tool.py johnsmith
    python osint_username_tool.py johnsmith --export-json results.json
    python osint_username_tool.py johnsmith --export-html results.html --threads 50
    python osint_username_tool.py johnsmith --filter "Social,Gaming"
    python osint_username_tool.py johnsmith --proxy http://127.0.0.1:8080
"""

import argparse
import csv
import getpass
import json
import os
import re
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from concurrent.futures import ThreadPoolExecutor, as_completed
from datetime import datetime
from html import escape
from typing import Any, Optional, Tuple

import requests

# ============================================================================
# CONFIG
# ============================================================================
CHECKMARK = "+"
CROSS = "x"
LINE = "-" * 60
DOUBLELINE = "=" * 60

# ============================================================================
# REVERSE IMAGE SEARCH ENGINES
# ============================================================================

REVERSE_ENGINES: dict[str, dict[str, str]] = {
    "google": {
        "name": "Google Lens",
        "url": "https://lens.google.com/uploadbyurl?url={}",
    },
    "tineye": {
        "name": "TinEye",
        "url": "https://tineye.com/search?url={}",
    },
    "yandex": {
        "name": "Yandex Images",
        "url": "https://yandex.com/images/search?rpt=imageview&url={}",
    },
    "bing": {
        "name": "Bing Images",
        "url": "https://www.bing.com/images/search?view=detailv2&iss=sbi&form=SBIVSP&sbisrc=UrlPaste&q=imgurl:{}",
    },
    "saucenao": {
        "name": "SauceNAO",
        "url": "https://saucenao.com/search.php?url={}",
    },
    "iqdb": {
        "name": "IQDB",
        "url": "https://iqdb.org/?url={}",
    },
}

# ============================================================================
# UTILITY
# ============================================================================

def ansi(code: str, text: str) -> str:
    """Wrap text in an ANSI color code."""
    colors = {
        "red": "91", "green": "92", "yellow": "93", "blue": "94",
        "magenta": "95", "cyan": "96", "white": "97", "dark_gray": "90",
        "dark_cyan": "36",
    }
    c = colors.get(code, "0")
    return f"\033[{c}m{text}\033[0m"


def print_colored(text: str, color: str = "white", end: str = "\n"):
    """Print text with ANSI color."""
    print(ansi(color, text), end=end)


def print_banner():
    """Display the startup banner."""
    os.system("cls" if os.name == "nt" else "clear")
    banner = [
        "",
        "  ===========================================",
        "     OSINT USERNAME RESEARCH TOOL v1.0",
        "  ===========================================",
        "",
    ]
    colors = ["red", "yellow", "green", "cyan", "magenta"]
    for i, line in enumerate(banner):
        c = colors[min(i, len(colors) - 1)]
        print_colored(line, c)
        if i > 0 and i < len(banner) - 1:
            time.sleep(0.03)
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print()
    time.sleep(0.2)


# ============================================================================
# REVERSE IMAGE SEARCH
# ============================================================================

def upload_to_catbox(filepath: str) -> str:
    """Upload a local file to catbox.moe and return the public URL."""
    url = "https://catbox.moe/user/api.php"
    payload = {"reqtype": "fileupload"}

    with open(filepath, "rb") as f:
        files = {"fileToUpload": (os.path.basename(filepath), f, "application/octet-stream")}
        response = requests.post(url, data=payload, files=files, timeout=30)

    if response.status_code == 200:
        result = response.text.strip()
        if result.startswith("https://files.catbox.moe/"):
            return result
        raise Exception(f"Unexpected response: {result[:200]}")
    else:
        raise Exception(f"HTTP {response.status_code}: {response.text[:200]}")


def reverse_image_search(image_path: str,
                          selected_engines: Optional[list[str]] = None,
                          no_browser: bool = False,
                          export_path: Optional[str] = None):
    """Perform reverse image search using multiple engines.

    Accepts a local file path or a URL. Uploads local files to catbox.moe
    for hosting, then constructs search URLs for each engine.
    """
    print()
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print_colored("  REVERSE IMAGE SEARCH", "magenta")
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print()

    is_url = image_path.startswith(("http://", "https://"))

    if is_url:
        image_url = image_path
        print_colored(f"  [*] Using image URL directly", "cyan")
    else:
        if not os.path.exists(image_path):
            print_colored(f"  [ERROR] File not found: {image_path}", "red")
            return
        size_mb = os.path.getsize(image_path) / (1024 * 1024)
        if size_mb > 10:
            print_colored(f"  [WARN] File is {size_mb:.1f}MB — may take a while to upload", "yellow")
        print_colored(f"  [*] Uploading '{os.path.basename(image_path)}' ({size_mb:.1f}MB)...", "cyan")
        try:
            image_url = upload_to_catbox(image_path)
            print_colored(f"  [{CHECKMARK}] Uploaded to: {image_url}", "green")
        except Exception as e:
            print_colored(f"  [ERROR] Upload failed: {e}", "red")
            return

    print()
    print_colored(f"  {LINE}", "dark_gray")
    print_colored("  SEARCH ENGINES", "magenta")
    print_colored(f"  {LINE}", "dark_gray")

    engines_to_use = selected_engines or list(REVERSE_ENGINES.keys())
    opened = 0

    for key in engines_to_use:
        if key not in REVERSE_ENGINES:
            print(f"  {ansi('yellow', '[?]')} Unknown engine: {key} — skipping")
            continue
        engine = REVERSE_ENGINES[key]
        search_url = engine["url"].format(urllib.parse.quote(image_url, safe=""))

        print(f"  {ansi('cyan', '[' + CHECKMARK + ']')} {engine['name']}: ", end="")
        print_colored(search_url, "dark_gray")

        if not no_browser:
            try:
                webbrowser.open(search_url)
                opened += 1
            except Exception:
                pass

    if not no_browser and opened > 0:
        print()
        print_colored(f"  [{CHECKMARK}] Opened {opened} engine(s) in your browser", "green")

    # Export URLs to file if requested
    if export_path:
        try:
            lines = []
            lines.append("=" * 44)
            lines.append("  REVERSE IMAGE SEARCH URLS")
            lines.append("=" * 44)
            if is_url:
                lines.append(f"  Image: {image_path}")
            else:
                lines.append(f"  Image: {os.path.basename(image_path)}")
                lines.append(f"  Hosted: {image_url}")
            lines.append(f"  Generated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
            lines.append("=" * 44)
            lines.append("")
            for key in engines_to_use:
                if key not in REVERSE_ENGINES:
                    continue
                engine = REVERSE_ENGINES[key]
                search_url = engine["url"].format(urllib.parse.quote(image_url, safe=""))
                lines.append(f"  {engine['name']}")
                lines.append(f"  {search_url}")
                lines.append("")
            lines.append("=" * 44)

            with open(export_path, "w", encoding="utf-8") as f:
                f.write("\n".join(lines) + "\n")
            print()
            print_colored(f"  [{CHECKMARK}] Search URLs saved to: {export_path}", "green")
        except Exception as e:
            print()
            print_colored(f"  [ERROR] Failed to save URLs: {e}", "red")

    print()
    print_colored(f"  {LINE}", "dark_gray")
    print_colored("  TIP: Use --no-browser to print URLs without opening", "dark_gray")
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print()


# ============================================================================
# SITES.JSON PARSING
# ============================================================================

def parse_sites_json(path: str) -> list[dict]:
    """
    Parse the sites.json file which can contain concatenated JSON objects/arrays.

    Returns a list of site dicts with keys:
        Name, Category, UrlTemplate, ErrorType, ErrorText, ErrorResponse,
        Exceptions, ScrapableUrl
    """
    with open(path, "r", encoding="utf-8") as f:
        raw = f.read()

    all_sites: list[dict] = []

    # Split the raw content into individual JSON segments by tracking brace depth
    segments = []
    depth = 0
    in_string = False
    escaped = False
    segment_start = 0

    for i, ch in enumerate(raw):
        if escaped:
            escaped = False
            continue
        if ch == "\\":
            escaped = True
            continue
        if ch == '"' and not escaped:
            in_string = not in_string
            continue
        if not in_string:
            if ch in ("[", "{"):
                if depth == 0:
                    segment_start = i
                depth += 1
            elif ch in ("]", "}"):
                depth -= 1
                if depth == 0:
                    segment = raw[segment_start : i + 1].strip()
                    if len(segment) > 2:
                        segments.append(segment)

    for segment in segments:
        try:
            parsed = json.loads(segment)
        except json.JSONDecodeError:
            continue

        if isinstance(parsed, list):
            # Format: [ { "SiteName": { ... } }, ... ]
            for item in parsed:
                if not isinstance(item, dict):
                    continue
                for name, site_data in item.items():
                    if not isinstance(site_data, dict):
                        continue
                    entry = _extract_site_entry(name, site_data)
                    if entry:
                        all_sites.append(entry)
        elif isinstance(parsed, dict):
            # Check if it's a flat dict of "site": "url" or structured format
            # Heuristic: if any value is a dict, it's structured
            is_structured = any(isinstance(v, dict) for v in parsed.values())
            if is_structured:
                for name, site_data in parsed.items():
                    if not isinstance(site_data, dict):
                        continue
                    entry = _extract_site_entry(name, site_data)
                    if entry:
                        all_sites.append(entry)
            else:
                # Flat format: { "site_name": "https://url/{}", ... }
                for name, url in parsed.items():
                    if not isinstance(url, str) or "{}" not in url:
                        continue
                    # Skip subdomain-template URLs (DNS-level check)
                    if re.match(r"^https?://\{\}\.", url):
                        continue
                    all_sites.append({
                        "Name": name,
                        "Category": "General",
                        "UrlTemplate": url,
                        "ErrorType": "Status-Code",
                        "ErrorText": "",
                        "ErrorResponse": "",
                        "Exceptions": [" "],
                        "ScrapableUrl": "",
                    })

    print_colored(f"  [{CHECKMARK}] Loaded {len(all_sites)} sites from database", "green")
    return all_sites


def _extract_site_entry(name: str, site_data: dict) -> Optional[dict]:
    """Extract a single site entry from structured site data."""
    user_url = site_data.get("user", "")
    if not user_url:
        return None

    # Skip subdomain-template URLs (DNS-level check)
    if isinstance(user_url, str) and re.match(r"^https?://\{\}\.", user_url):
        return None

    exceptions = site_data.get("exception", [" "])
    if isinstance(exceptions, str):
        exceptions = [exceptions]

    tag = site_data.get("Tag", ["Uncategorized"])
    if isinstance(tag, list):
        category = ", ".join(tag)
    else:
        category = str(tag)

    return {
        "Name": site_data.get("name", name),
        "Category": category,
        "UrlTemplate": user_url,
        "ErrorType": site_data.get("Error", "Status-Code"),
        "ErrorText": site_data.get("text", ""),
        "ErrorResponse": site_data.get("response", ""),
        "Exceptions": exceptions,
        "ScrapableUrl": site_data.get("Scrapable_url", ""),
    }


# ============================================================================
# HTTP CHECKING
# ============================================================================

def _build_opener(proxy: Optional[str], no_verify: bool,
                  proxy_creds: Optional[Tuple[str, str]] = None):
    """Build a urllib opener with optional proxy, SSL, and proxy auth handlers."""
    handlers = []

    if no_verify:
        ctx = ssl.create_default_context()
        ctx.check_hostname = False
        ctx.verify_mode = ssl.CERT_NONE
        handlers.append(urllib.request.HTTPSHandler(context=ctx))

    if proxy:
        handlers.append(urllib.request.ProxyHandler({
            "http": proxy, "https": proxy
        }))

        if proxy_creds:
            # Use password manager + ProxyBasicAuthHandler for authenticated proxies
            pass_mgr = urllib.request.HTTPPasswordMgrWithDefaultRealm()
            pass_mgr.add_password(None, proxy, proxy_creds[0], proxy_creds[1])
            handlers.append(urllib.request.ProxyBasicAuthHandler(pass_mgr))

    return urllib.request.build_opener(*handlers) if handlers else urllib.request.build_opener()


# Cache the opener per thread to avoid re-building for every site check
import threading
_thread_local = threading.local()


def _get_opener(proxy: Optional[str], no_verify: bool,
                proxy_creds: Optional[Tuple[str, str]] = None):
    """Get or create a cached opener for this thread."""
    if not hasattr(_thread_local, 'opener'):
        _thread_local.opener = _build_opener(proxy, no_verify, proxy_creds)
    return _thread_local.opener


def check_site(site: dict, username: str, timeout: int,
               proxy: Optional[str] = None,
               no_verify: bool = False,
               proxy_creds: Optional[Tuple[str, str]] = None) -> dict:
    """
    Check if a username exists on a given site.
    Returns a result dict with Name, Category, Url, Status, Detail, Duration.
    """
    result = {
        "Name": site["Name"],
        "Category": site["Category"],
        "Url": site["UrlTemplate"].replace("{}", username),
        "Status": "Unknown",
        "Detail": "",
        "Duration": 0,
    }

    # Build the check URL (prefer scrapable URL)
    check_url_template = site.get("ScrapableUrl") or site["UrlTemplate"]
    check_url = check_url_template.replace("{}", username)

    start = time.time()

    try:
        req = urllib.request.Request(
            check_url,
            headers={
                "User-Agent": (
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                    "AppleWebKit/537.36 (KHTML, like Gecko) "
                    "Chrome/120.0.0.0 Safari/537.36"
                )
            },
        )

        opener = _get_opener(proxy, no_verify, proxy_creds)
        response = opener.open(req, timeout=timeout)
        elapsed = (time.time() - start) * 1000
        result["Duration"] = round(elapsed, 0)

        final_url = response.geturl()
        response_code = response.getcode()
        content = response.read().decode("utf-8", errors="replace")

        # Check Response-Url error type
        if site["ErrorType"] == "Response-Url" and site["ErrorResponse"]:
            if final_url.rstrip("/") == site["ErrorResponse"].rstrip("/"):
                result["Status"] = "NOT FOUND"
                result["Detail"] = "Redirected to error page"
                return result

        # Check Message error type (search text in content)
        if site["ErrorType"] == "Message" and site["ErrorText"]:
            if site["ErrorText"].lower() in content.lower():
                result["Status"] = "NOT FOUND"
                result["Detail"] = "Error text matched"
                return result

        # Determine status based on HTTP code
        if response_code == 200:
            result["Status"] = "FOUND"
            result["Detail"] = "HTTP 200"
        elif response_code == 404:
            result["Status"] = "NOT FOUND"
            result["Detail"] = "HTTP 404"
        else:
            result["Status"] = "POSSIBLE"
            result["Detail"] = f"HTTP {response_code}"

    except urllib.error.HTTPError as e:
        elapsed = (time.time() - start) * 1000
        result["Duration"] = round(elapsed, 0)
        status_code = e.code

        if site["ErrorType"] == "Status-Code":
            if status_code in (404, 410):
                result["Status"] = "NOT FOUND"
                result["Detail"] = f"HTTP {status_code}"
            elif status_code in (403, 401):
                result["Status"] = "POSSIBLE"
                result["Detail"] = f"HTTP {status_code} (protected)"
            elif status_code == 200:
                result["Status"] = "FOUND"
                result["Detail"] = "HTTP 200"
            elif status_code >= 500:
                result["Status"] = "ERROR"
                result["Detail"] = f"Server error ({status_code})"
            else:
                result["Status"] = "POSSIBLE"
                result["Detail"] = f"HTTP {status_code}"
        elif site["ErrorType"] == "Response-Url" and site["ErrorResponse"]:
            try:
                final_url = e.filename if hasattr(e, "filename") else str(e)
                if site["ErrorResponse"].rstrip("/") in final_url:
                    result["Status"] = "NOT FOUND"
                    result["Detail"] = "Redirected to error page"
                else:
                    result["Status"] = "POSSIBLE"
                    result["Detail"] = "Redirected elsewhere"
            except Exception:
                result["Status"] = "ERROR"
                result["Detail"] = "Redirect check failed"
        elif status_code == 404:
            result["Status"] = "NOT FOUND"
            result["Detail"] = "HTTP 404"
        elif status_code == 200:
            result["Status"] = "FOUND"
            result["Detail"] = "HTTP 200"
        else:
            result["Status"] = "ERROR"
            result["Detail"] = f"HTTP {status_code}"

    except urllib.error.URLError as e:
        elapsed = (time.time() - start) * 1000
        result["Duration"] = round(elapsed, 0)
        result["Status"] = "ERROR"
        result["Detail"] = f"Connection failed: {str(e.reason)[:80]}"

    except Exception as e:
        elapsed = (time.time() - start) * 1000
        result["Duration"] = round(elapsed, 0)
        result["Status"] = "ERROR"
        result["Detail"] = str(e)[:80]

    return result


# ============================================================================
# DISPLAY
# ============================================================================

def show_results(results: list[dict], username: str):
    """Display formatted results to the console."""
    found = sum(1 for r in results if r["Status"] == "FOUND")
    possible = sum(1 for r in results if r["Status"] == "POSSIBLE")
    not_found = sum(1 for r in results if r["Status"] == "NOT FOUND")
    errors = sum(1 for r in results if r["Status"] == "ERROR")
    checked = found + possible + not_found + errors

    print()
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print("  RESULTS FOR: ", end="")
    print_colored(f"{username}", "yellow")
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print()

    print("  ", end="")
    print_colored("[ FOUND ]", "green", end="")
    print_colored(f"     {found} profiles", "white")

    print("  ", end="")
    print_colored("[ MAYBE ]", "yellow", end="")
    print_colored(f"     {possible} profiles (protected/redirected)", "white")

    print("  ", end="")
    print_colored("[ NOT   ]", "red", end="")
    print_colored(f"     {not_found} profiles", "white")

    print("  ", end="")
    print_colored("[ ERROR ]", "dark_gray", end="")
    print_colored(f"     {errors} errors", "white")

    print()
    print_colored(f"  Total checked: {checked} / {len(results)}", "cyan")
    print()

    if found > 0:
        print_colored(f"  {LINE}", "green")
        print_colored("  PROFILES FOUND", "green")
        print_colored(f"  {LINE}", "green")
        for r in results:
            if r["Status"] != "FOUND":
                continue
            tag = r["Category"].split(",")[0].strip()
            print("  ", end="")
            print_colored(f"{CHECKMARK} ", "green", end="")
            print(f"{r['Name']} ", end="")
            print_colored(f"[{tag}] ", "dark_gray", end="")
            print_colored(r["Url"], "cyan")
        print()

    if possible > 0:
        print_colored(f"  {LINE}", "yellow")
        print_colored("  POSSIBLE MATCHES (protected pages)", "yellow")
        print_colored(f"  {LINE}", "yellow")
        for r in results:
            if r["Status"] != "POSSIBLE":
                continue
            print("  ", end="")
            print_colored("? ", "yellow", end="")
            print(f"{r['Name']} ", end="")
            print_colored(f"- {r['Detail']} ", "dark_gray", end="")
            print_colored(r["Url"], "dark_cyan")
        print()

    if errors > 0:
        print_colored(f"  {LINE}", "dark_gray")
        print_colored("  ERRORS", "dark_gray")
        print_colored(f"  {LINE}", "dark_gray")
        for r in results:
            if r["Status"] != "ERROR":
                continue
            print("  ", end="")
            print_colored("! ", "red", end="")
            print_colored(f"{r['Name']} ", "dark_gray", end="")
            print_colored(f"- {r['Detail']}", "dark_gray")
        print()


# ============================================================================
# EXPORT FUNCTIONS
# ============================================================================

def export_csv(results: list[dict], path: str):
    """Export results to CSV."""
    with open(path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["Name", "Category", "Status", "Detail", "Url", "Duration"])
        writer.writeheader()
        for r in results:
            writer.writerow({
                "Name": r["Name"],
                "Category": r["Category"],
                "Status": r["Status"],
                "Detail": r["Detail"],
                "Url": r["Url"],
                "Duration": r["Duration"],
            })
    print_colored(f"  [{CHECKMARK}] CSV report saved to: {path}", "green")


def export_html(results: list[dict], username: str, path: str):
    """Export results to a styled HTML report."""
    found = sum(1 for r in results if r["Status"] == "FOUND")
    possible = sum(1 for r in results if r["Status"] == "POSSIBLE")
    not_found = sum(1 for r in results if r["Status"] == "NOT FOUND")
    errors = sum(1 for r in results if r["Status"] == "ERROR")

    status_colors = {
        "FOUND": "#22c55e",
        "POSSIBLE": "#eab308",
        "NOT FOUND": "#ef4444",
        "ERROR": "#6b7280",
        "Unknown": "#6b7280",
    }

    rows = ""
    for r in results:
        color = status_colors.get(r["Status"], "#6b7280")
        emoji = {"FOUND": "&#10003;", "POSSIBLE": "?", "NOT FOUND": "&#10007;", "ERROR": "!"}.get(r["Status"], "!")
        link = f"<a href='{escape(r['Url'])}' target='_blank' rel='noopener'>{escape(r['Url'])}</a>" if r["Url"] else "-"
        rows += f"""\
            <tr>
                <td style="color:{color};font-weight:bold">{emoji}</td>
                <td>{escape(r['Name'])}</td>
                <td><span class="tag">{escape(r['Category'])}</span></td>
                <td style="color:{color}">{r['Status']}</td>
                <td>{escape(r['Detail'])}</td>
                <td>{link}</td>
                <td>{r['Duration']}ms</td>
            </tr>

"""

    timestamp = datetime.now().strftime("%Y-%m-%d %H:%M:%S")
    total = len(results)

    html = f"""\
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <title>OSINT Username Report: {escape(username)}</title>
    <style>
        * {{ margin:0; padding:0; box-sizing:border-box; }}
        body {{ font-family:'Segoe UI',system-ui,sans-serif; background:#0f172a; color:#e2e8f0; padding:20px; }}
        .container {{ max-width:1200px; margin:0 auto; }}
        h1 {{ color:#38bdf8; margin-bottom:5px; }}
        .username {{ color:#fbbf24; font-size:1.5em; margin-bottom:20px; }}
        .stats {{ display:flex; gap:15px; margin-bottom:25px; flex-wrap:wrap; }}
        .stat {{ background:#1e293b; padding:15px 20px; border-radius:10px; text-align:center; min-width:120px; }}
        .stat .num {{ font-size:2em; font-weight:bold; }}
        .stat .label {{ font-size:0.85em; color:#94a3b8; }}
        .found .num {{ color:#22c55e; }}
        .possible .num {{ color:#eab308; }}
        .notfound .num {{ color:#ef4444; }}
        .error .num {{ color:#6b7280; }}
        table {{ width:100%; border-collapse:collapse; background:#1e293b; border-radius:10px; overflow:hidden; }}
        th {{ background:#334155; padding:12px; text-align:left; font-weight:600; color:#94a3b8; }}
        td {{ padding:10px 12px; border-bottom:1px solid #334155; }}
        tr:hover {{ background:#2d3a4e; }}
        .tag {{ background:#334155; padding:2px 8px; border-radius:4px; font-size:0.8em; }}
        a {{ color:#38bdf8; text-decoration:none; }}
        a:hover {{ text-decoration:underline; }}
        .timestamp {{ color:#64748b; font-size:0.85em; margin-top:20px; }}
    </style>
</head>
<body>
    <div class="container">
        <h1>&#128269; OSINT Username Research Report</h1>
        <div class="username">Target: @{escape(username)}</div>
        <div class="stats">
            <div class="stat found"><div class="num">{found}</div><div class="label">Found</div></div>
            <div class="stat possible"><div class="num">{possible}</div><div class="label">Possible</div></div>
            <div class="stat notfound"><div class="num">{not_found}</div><div class="label">Not Found</div></div>
            <div class="stat error"><div class="num">{errors}</div><div class="label">Errors</div></div>
        </div>
        <table>
            <thead>
                <tr><th></th><th>Site</th><th>Category</th><th>Status</th><th>Detail</th><th>URL</th><th>Time</th></tr>
            </thead>
            <tbody>
{rows}
            </tbody>
        </table>
        <div class="timestamp">Generated: {timestamp} | Total sites: {total}</div>
    </div>
</body>
</html>"""

    with open(path, "w", encoding="utf-8") as f:
        f.write(html)
    print_colored(f"  [{CHECKMARK}] HTML report saved to: {path}", "green")


def export_json(results: list[dict], username: str, path: str,
                total_sites: int, scan_time: float):
    """Export results to a structured JSON report."""
    found = sum(1 for r in results if r["Status"] == "FOUND")
    possible = sum(1 for r in results if r["Status"] == "POSSIBLE")
    not_found = sum(1 for r in results if r["Status"] == "NOT FOUND")
    errors = sum(1 for r in results if r["Status"] == "ERROR")

    entries = [
        {
            "Name": r["Name"],
            "Category": r["Category"],
            "Status": r["Status"],
            "Detail": r["Detail"],
            "Url": r["Url"],
            "Duration": r["Duration"],
        }
        for r in results
    ]

    report = {
        "ScanMetadata": {
            "Username": username,
            "ScanDate": datetime.now().strftime("%Y-%m-%dT%H:%M:%S"),
            "TotalSites": total_sites,
            "SitesChecked": len(results),
            "ScanDuration": round(scan_time, 1),
        },
        "Summary": {
            "Found": found,
            "Possible": possible,
            "NotFound": not_found,
            "Errors": errors,
        },
        "Results": entries,
    }

    with open(path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, ensure_ascii=False)
    print_colored(f"  [{CHECKMARK}] JSON report saved to: {path}", "green")


def export_txt(results: list[dict], username: str, path: str):
    """Export results to a plain text report."""
    found = sum(1 for r in results if r["Status"] == "FOUND")
    possible = sum(1 for r in results if r["Status"] == "POSSIBLE")
    not_found = sum(1 for r in results if r["Status"] == "NOT FOUND")
    errors = sum(1 for r in results if r["Status"] == "ERROR")

    lines = []
    lines.append("=" * 44)
    lines.append("  OSINT USERNAME RESEARCH REPORT")
    lines.append("=" * 44)
    lines.append(f"  Target: @{username}")
    lines.append(f"  Generated: {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    lines.append("=" * 44)
    lines.append("")
    lines.append("  SUMMARY")
    lines.append("  " + "-" * 41)
    lines.append(f"  Found:      {found}")
    lines.append(f"  Possible:   {possible}")
    lines.append(f"  Not Found:  {not_found}")
    lines.append(f"  Errors:     {errors}")
    lines.append(f"  Total:      {len(results)}")
    lines.append("")

    if found > 0:
        lines.append("  PROFILES FOUND")
        lines.append("  " + "-" * 41)
        for r in results:
            if r["Status"] != "FOUND":
                continue
            lines.append(f"  [+] {r['Name']} [{r['Category']}]")
            if r["Url"]:
                lines.append(f"      {r['Url']}")
        lines.append("")

    if possible > 0:
        lines.append("  POSSIBLE MATCHES")
        lines.append("  " + "-" * 41)
        for r in results:
            if r["Status"] != "POSSIBLE":
                continue
            lines.append(f"  [?] {r['Name']} - {r['Detail']}")
            if r["Url"]:
                lines.append(f"      {r['Url']}")
        lines.append("")

    if errors > 0:
        lines.append("  ERRORS")
        lines.append("  " + "-" * 41)
        for r in results:
            if r["Status"] != "ERROR":
                continue
            lines.append(f"  [!] {r['Name']} - {r['Detail']}")
        lines.append("")

    lines.append("=" * 44)
    lines.append(f"  OSINT Username Research Tool v1.0")
    lines.append(f"  {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}")
    lines.append("=" * 44)

    with open(path, "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")
    print_colored(f"  [{CHECKMARK}] TXT report saved to: {path}", "green")


# ============================================================================
# MAIN
# ============================================================================

def main():
    parser = argparse.ArgumentParser(
        description="OSINT Username Research Tool - Check username presence across 500+ websites"
    )
    parser.add_argument("username", nargs="?", help="Username to search for")
    parser.add_argument("--threads", type=int, default=20, choices=range(1, 101),
                        metavar="[1-100]", help="Number of concurrent checks (default: 20)")
    parser.add_argument("--timeout", type=int, default=15, choices=range(3, 31),
                        metavar="[3-30]", help="Request timeout in seconds (default: 15)")
    parser.add_argument("--export-csv", help="Export results to a CSV file")
    parser.add_argument("--export-html", help="Export results to a styled HTML report")
    parser.add_argument("--export-json", help="Export results to a structured JSON file")
    parser.add_argument("--export-txt", help="Export results to a plain text report")
    parser.add_argument("--filter", help="Filter sites by tag (e.g. 'Social,Gaming,Programming')")
    parser.add_argument("--proxy", help="Proxy server URL (e.g. http://127.0.0.1:8080)")
    parser.add_argument("--proxy-username", help="Username for proxy authentication")
    parser.add_argument("--proxy-password", help="Password for proxy authentication (will prompt if omitted)")
    parser.add_argument("--no-verify", action="store_true",
                        help="Disable SSL certificate verification")
    parser.add_argument("--reverse-image",
                        help="Path or URL to an image for reverse image search")
    parser.add_argument("--search-engines",
                        help="Comma-separated engines: google,tineye,yandex,bing,saucenao,iqdb (default: all)")
    parser.add_argument("--no-browser", action="store_true",
                        help="Print reverse image search URLs without opening in browser")
    parser.add_argument("--export-image-urls",
                        help="Save reverse image search URLs to a text file")

    args = parser.parse_args()

    print_banner()

    # If reverse image search is requested, run it
    if args.reverse_image:
        engines = None
        if args.search_engines:
            engines = [e.strip().lower() for e in args.search_engines.split(",")]
        reverse_image_search(args.reverse_image, engines, args.no_browser,
                                args.export_image_urls)
        # If a username was also provided, continue with regular search
        if not args.username:
            sys.exit(0)
        print()

    # Locate sites.json
    script_dir = os.path.dirname(os.path.abspath(__file__))
    sites_path = os.path.join(script_dir, "sites.json")
    if not os.path.exists(sites_path):
        sites_path = os.path.join(os.getcwd(), "sites.json")
        if not os.path.exists(sites_path):
            print_colored("  [ERROR] sites.json not found!", "red")
            print_colored("  Place sites.json in the same directory as this script.", "yellow")
            sys.exit(1)

    print_colored("  [*] Loading site database...", "cyan")
    print()
    sites = parse_sites_json(sites_path)

    # Resolve proxy credentials
    proxy_creds = None
    if args.proxy and args.proxy_username:
        password = args.proxy_password
        if not password:
            password = getpass.getpass(f"  Proxy password for {args.proxy_username}: ")
        proxy_creds = (args.proxy_username, password)

    # Filter by category if requested
    if args.filter:
        filter_tags = [t.strip().lower() for t in args.filter.split(",")]
        before = len(sites)
        sites = [
            s for s in sites
            if any(ft in s["Category"].lower() for ft in filter_tags)
        ]
        print_colored(f"  [*] Filtered: {before} -> {len(sites)} sites (tags: {args.filter})", "yellow")
        print()

    # Get username if not provided
    if not args.username:
        args.username = input(f"  {ansi('yellow', '[?]')} Enter username to research: ").strip()

    if not args.username:
        print_colored("  [ERROR] No username provided!", "red")
        sys.exit(1)

    username = args.username.strip()

    print()
    print_colored(f"  {LINE}", "dark_gray")
    print("  Target: ", end="")
    print_colored(f"@{username}", "yellow")
    print(f"  Sites:  ", end="")
    print_colored(f"{len(sites)}", "cyan", end="")
    print_colored(f" ({args.threads} parallel threads)", "dark_gray")
    if args.proxy:
        proxy_display = f"  {args.proxy}"
        if proxy_creds:
            proxy_display += f" (authenticated as {proxy_creds[0]})"
        print("  Proxy:  ", end="")
        print_colored(proxy_display.strip(), "magenta")
    print_colored(f"  {LINE}", "dark_gray")
    print()

    # Pre-calculate clean usernames
    site_data_list = []
    for site in sites:
        clean_user = username
        for ex in site["Exceptions"]:
            clean_user = clean_user.replace(ex, "")
        site_data_list.append((site, clean_user))

    # Run checks with ThreadPoolExecutor for parallelism
    all_results: list[dict] = []
    found_live = 0
    total = len(site_data_list)
    start_time = time.time()

    # Process in batches matching the thread count
    with ThreadPoolExecutor(max_workers=args.threads) as executor:
        futures = {}
        for i, (site, clean_user) in enumerate(site_data_list):
            if not clean_user.strip():
                continue
            future = executor.submit(check_site, site, clean_user, args.timeout,
                                       args.proxy, args.no_verify, proxy_creds)
            futures[future] = (i, site)

        completed = 0
        for future in as_completed(futures):
            result = future.result()
            if result:
                all_results.append(result)
                if result["Status"] == "FOUND":
                    found_live += 1

            completed += 1
            pct = int(completed * 100 / total) if total > 0 else 100
            filled = int(pct * 40 / 100)
            empty = 40 - filled
            elapsed = round(time.time() - start_time, 1)

            bar = (
                f"\r  [{ansi('dark_gray', '')}"
                f"{ansi('cyan', '#' * filled)}"
                f"{ansi('dark_gray', '.' * empty)}"
                f"{ansi('dark_gray', ']')} "
                f"{pct}%"
                f" | {completed}/{total}"
                f" | Found: {found_live}"
                f" | {elapsed}s"
            )
            print(bar, end="", flush=True)

    print("\n")

    elapsed = round(time.time() - start_time, 1)

    # Sort: FOUND > POSSIBLE > NOT FOUND > ERROR
    status_order = {"FOUND": 0, "POSSIBLE": 1, "NOT FOUND": 2, "ERROR": 3, "Unknown": 4}
    sorted_results = sorted(all_results, key=lambda r: status_order.get(r["Status"], 4))

    print_colored(f"  [{CHECKMARK}] Scan complete in {elapsed}s!", "green")
    print()

    # Display results
    show_results(sorted_results, username)

    # Export
    if args.export_csv:
        export_csv(sorted_results, args.export_csv)
    if args.export_html:
        export_html(sorted_results, username, args.export_html)
    if args.export_json:
        export_json(sorted_results, username, args.export_json, len(sites), elapsed)
    if args.export_txt:
        export_txt(sorted_results, username, args.export_txt)

    # Footer
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print_colored("  OSINT Username Research Tool v1.0", "dark_gray")
    print_colored(f"  {datetime.now().strftime('%Y-%m-%d %H:%M:%S')}", "dark_gray")
    print_colored(f"  {DOUBLELINE}", "dark_gray")
    print()


if __name__ == "__main__":
    main()
