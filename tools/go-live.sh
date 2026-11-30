#!/usr/bin/env bash
# One command to go live. Run on the server, inside the bloxtv folder:  bash tools/go-live.sh
# It asks for the coin and the pump.fun stream details (press Enter to keep what's there),
# rebuilds the site, records a 20 second test of the stream, then starts the stream when you say so.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f .env ] || cp .env.example .env
[ -f coin.config.json ] || cp coin.config.example.json coin.config.json

cfg() { python3 -c 'import json,sys; d=json.load(open("coin.config.json")); k=sys.argv[1]; print(d["links"].get("x","") if k=="x" else d.get(k,""))' "$1"; }
envget() { grep -E "^$1=" .env | tail -1 | cut -d= -f2- || true; }
ask() { # ask <label> <current value> [secret]; prints the answer, or the current value on Enter
  local shown="$2" a; [ -n "${3:-}" ] && [ -n "$2" ] && shown="(saved, hidden)"
  read -r -p "$1 [${shown:-empty}]: " a </dev/tty; echo "${a:-$2}"
}

echo; echo "== 1/4 The coin (press Enter to keep the value in brackets)"
NCUR=$(cfg name); TCUR=$(cfg ticker)   # the show was renamed: offer the new name in place of the old one
[ "$NCUR" = "BloxTV" ] && NCUR="TownTV"; [ "$TCUR" = "BLOXTV" ] && TCUR="TOWNTV"
NAME=$(ask "Coin name" "$NCUR")
TICKER=$(ask "Ticker, without the \$" "$TCUR")
MINT=$(ask "Mint address (from the coin's pump.fun URL)" "$(cfg mint)")
WALLET=$(ask "Creator wallet (the wallet that made the coin)" "$(cfg creatorWallet)")
XCUR=$(cfg x); case "$XCUR" in *BloxTV_Sol*|"") XCUR="https://x.com/townTV_sol";; esac   # the old account is gone
XLINK=$(ask "X link" "$XCUR")
cp coin.config.json "coin.config.json.bak"
python3 - "$NAME" "$TICKER" "$MINT" "$WALLET" "$XLINK" <<'PY'
import json, sys
name, ticker, mint, wallet, x = [a.strip() for a in sys.argv[1:6]]
d = json.load(open("coin.config.json"))
d.update(name=name, ticker=ticker.lstrip("$").upper(), mint=mint, creatorWallet=wallet)
d.setdefault("links", {})["x"] = x
json.dump(d, open("coin.config.json", "w"), indent=2); open("coin.config.json", "a").write("\n")
PY

echo; echo "== Website address (the domain must already point at this server's IP in your DNS settings)"
DOMAIN_NEW=$(ask "Domain, without https://" "$(envget DOMAIN)")
DOMAIN_NEW=$(echo "$DOMAIN_NEW" | sed -E 's#^https?://##; s#/.*$##; s#^www\.##' | tr 'A-Z' 'a-z')

echo; echo "== 2/4 The stream (pump.fun > your coin > Start Livestream > Generate RTMP credentials)"
RTMP=$(ask "Stream address (RTMP URL)" "$(envget RTMP_URL)")
KEY=$(ask "Stream key" "$(envget STREAM_KEY)" secret)
cp .env .env.bak
python3 - "$RTMP" "$KEY" "$DOMAIN_NEW" <<'PY'
import sys
vals = {"RTMP_URL": sys.argv[1].strip(), "STREAM_KEY": sys.argv[2].strip()}
if sys.argv[3].strip(): vals.update(DOMAIN=sys.argv[3].strip(), PUBLIC_URL="https://" + sys.argv[3].strip())
lines = [l for l in open(".env").read().splitlines() if l.split("=", 1)[0] not in vals]
open(".env", "w").write("\n".join(lines + [f"{k}={v}" for k, v in vals.items()]) + "\n")
PY

echo; echo "== 3/4 Rebuilding the site and recording a 20 second test (a few minutes the first time)"
docker compose stop streamer >/dev/null 2>&1 || true   # nothing goes out while we test
docker compose up -d --build web caddy
mkdir -p data/episodes/stream-test && chmod 777 data/episodes/stream-test
docker compose build streamer
docker compose run --rm -e SELFTEST_SECONDS=20 -e RTMP_URL= -e STREAM_KEY= streamer || { echo "The test recording failed. Nothing was streamed. Send the lines above to whoever maintains this."; exit 1; }
DOMAIN=$(envget DOMAIN)
echo; echo "Test recorded. Watch it here and check the picture and the sound:"
echo "   https://${DOMAIN:-your-site}/episodes/stream-test.mp4"

echo; echo "== Restart the show (optional)"
echo "This hides every episode and queues them to premiere again from episode 1 when you go live."
echo "It clears the fund, the fee list and the votes. The episode videos are kept."
read -r -p "Restart from episode 1? Type restart (or press Enter to skip): " rs </dev/tty
if [ "$rs" = "restart" ]; then docker compose exec -T web node tools/restart.mjs; fi

echo; echo "== 4/4 Go live"
if [ -z "$RTMP" ] || [ -z "$KEY" ]; then echo "No stream address/key yet, so the stream was not started. Run this again when you have them."; exit 0; fi
read -r -p "Start the live stream now? Type yes: " go </dev/tty
[ "$go" = "yes" ] || { echo "Not started. Run this again when you're ready."; exit 0; }
docker compose up -d streamer
# Episodes waiting in the queue premiere one at a time: the first now, then one every few minutes.
if docker compose exec -T web node tools/release.mjs status | grep -q "^Queued"; then
  read -r -p "Minutes between episode premieres [5]: " every </dev/tty
  sleep 20   # let the stream come up so the first premiere is seen
  docker compose exec -T web node tools/release.mjs start "${every:-5}"
fi
echo "Stream starting. The log follows for 40 seconds (the stream keeps running after):"
timeout 40 docker compose logs -f --since 5s streamer || true
echo; echo "Done. The stream should show on the coin's pump.fun page within a minute."
