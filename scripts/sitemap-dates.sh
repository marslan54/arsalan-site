#!/bin/sh
# Keep every <lastmod> in sitemap.xml true to the day that page last changed.
# A lastmod that claims a date the page did not change on is worse than none:
# crawlers learn to distrust the whole file.
#
#   sh scripts/sitemap-dates.sh            # resync every date from git history
#   sh scripts/sitemap-dates.sh --staged   # pages in the commit being made get today
#
# The --staged form runs by itself from .githooks/pre-commit, so the sitemap
# lands in the same commit as the page change and is right before it is pushed.
set -eu
cd "$(dirname "$0")/.."
MODE="${1:-all}" python3 - <<'PY'
import os, re, subprocess, pathlib, datetime
mode = os.environ["MODE"]
p = pathlib.Path("sitemap.xml"); s = p.read_text(); n = 0
today = datetime.date.today().isoformat()
staged = set()
if mode == "--staged":
    r = subprocess.run(["git", "diff", "--cached", "--name-only", "--diff-filter=ACMR"],
                       capture_output=True, text=True)
    staged = set(r.stdout.split())
def day(path):
    if mode == "--staged":
        return today if path in staged else None
    r = subprocess.run(["git", "log", "-1", "--format=%cs", "--", path],
                       capture_output=True, text=True)
    return r.stdout.strip()
def fix(m):
    global n
    page = m.group(2) or "index.html"
    d = day(page)
    if not d or d == m.group(3):
        return m.group(0)
    n += 1
    return f"{m.group(1)}{m.group(2)}</loc>\n    <lastmod>{d}</lastmod>"
s = re.sub(r'(<loc>https://agentfoundry\.studio/)([^<]*)</loc>\s*<lastmod>([^<]*)</lastmod>', fix, s)
p.write_text(s)
if n or mode != "--staged":
    print(f"sitemap: updated {n} lastmod date{'s' if n != 1 else ''}")
PY
