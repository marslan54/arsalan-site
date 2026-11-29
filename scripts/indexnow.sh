#!/bin/sh
# Tell the search engines a page changed, instead of waiting to be crawled.
#
#   sh scripts/indexnow.sh                       # every URL in sitemap.xml
#   sh scripts/indexnow.sh /audit.html /         # just these
#   sh scripts/indexnow.sh --dry-run             # show what would be sent
#
# IndexNow is one ping shared by Bing, Yandex, Seznam and Naver: whichever
# engine receives it passes it to the others, so one call covers them all.
# Google does not take part, and still has to be asked through Search Console.
#
# Ownership is proved by a key file served from the site root. The key is
# public by design — it is readable at https://<domain>/<key>.txt — so it is
# committed with the site and is not a secret. Losing it costs nothing:
# generate another with `openssl rand -hex 16`, write it to <key>.txt, and
# delete the old file.
#
# Submitting a URL is a request, not a command. The engines decide whether to
# crawl it, and a 200 here only means the request was well formed and the key
# checked out. Re-submitting an unchanged page repeatedly is treated as spam,
# so run this when something has actually changed.
set -eu

cd "$(dirname "$0")/.."

DOMAIN=$(cat CNAME 2>/dev/null || echo marslan54.github.io)
ENDPOINT=https://api.indexnow.org/indexnow

# The key file is the only 32-hex-character .txt file at the root.
KEYFILE=$(ls -1 | grep -E '^[0-9a-f]{8,128}\.txt$' | head -1 || true)
[ -n "$KEYFILE" ] || { echo "no IndexNow key file at the repo root." >&2
  echo "make one:  KEY=\$(openssl rand -hex 16); printf '%s' \"\$KEY\" > \"\$KEY.txt\"" >&2
  exit 1; }
KEY=${KEYFILE%.txt}

DRY=0
case "${1:-}" in --dry-run) DRY=1; shift ;; esac

# URLs come from the arguments, or from the sitemap when there are none.
if [ $# -gt 0 ]; then
  urls=""
  for u in "$@"; do
    case "$u" in
      https://*) urls="$urls$u
" ;;
      /*)        urls="${urls}https://$DOMAIN$u
" ;;
      *)         urls="${urls}https://$DOMAIN/$u
" ;;
    esac
  done
else
  urls=$(grep -o '<loc>[^<]*</loc>' sitemap.xml | sed 's#</*loc>##g')
fi

count=$(printf '%s' "$urls" | grep -c . || true)
[ "$count" -gt 0 ] || { echo "no URLs to submit" >&2; exit 1; }

# Every URL has to sit on the host that owns the key, or the whole batch is
# rejected with 422 rather than the offending URL being skipped.
bad=$(printf '%s\n' "$urls" | grep . | grep -v "^https://$DOMAIN/" || true)
[ -z "$bad" ] || { echo "these are not on $DOMAIN, so the batch would be refused:" >&2
  printf '%s\n' "$bad" >&2; exit 1; }

list=$(printf '%s\n' "$urls" | grep . | sed 's/.*/"&"/' | paste -sd, -)
body=$(printf '{"host":"%s","key":"%s","keyLocation":"https://%s/%s","urlList":[%s]}' \
  "$DOMAIN" "$KEY" "$DOMAIN" "$KEYFILE" "$list")

echo "host:  $DOMAIN"
echo "key:   https://$DOMAIN/$KEYFILE"
echo "urls:  $count"
printf '%s\n' "$urls" | grep . | sed 's/^/       /'

if [ "$DRY" -eq 1 ]; then echo; echo "(dry run, nothing sent)"; exit 0; fi

echo
code=$(curl -sS -o /tmp/indexnow.out -w '%{http_code}' -X POST "$ENDPOINT" \
  -H 'Content-Type: application/json; charset=utf-8' --data "$body")

case "$code" in
  200|202) echo "$code — accepted. The engines crawl in their own time." ;;
  400) echo "400 — the request body was malformed." >&2 ;;
  403) echo "403 — the key was rejected. Is https://$DOMAIN/$KEYFILE live and does it contain exactly $KEY?" >&2 ;;
  422) echo "422 — a URL does not belong to $DOMAIN, or the key does not match it." >&2 ;;
  429) echo "429 — too many requests. Submit only what changed, and wait." >&2 ;;
  *)   echo "$code — unexpected." >&2 ;;
esac
[ -s /tmp/indexnow.out ] && { echo "response:"; cat /tmp/indexnow.out; echo; }
case "$code" in 200|202) exit 0 ;; *) exit 1 ;; esac
