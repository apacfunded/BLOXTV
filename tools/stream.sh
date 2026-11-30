#!/usr/bin/env bash
# Start the pump.fun stream in one go. Run on the server, inside the bloxtv folder:
#   bash tools/stream.sh <stream address> <stream key>        start streaming, then premiere the queued episodes
#   bash tools/stream.sh                                      same, asks for the address and key
#   bash tools/stream.sh stop                                 stop the stream (the site stays up)
# Get the address and key on pump.fun: your coin > Start Livestream > Generate RTMP credentials.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${1:-}" = "stop" ]; then docker compose stop streamer; docker compose exec -T web node tools/release.mjs stop || true; echo "Stream stopped."; exit 0; fi
envget() { grep -E "^$1=" .env | tail -1 | cut -d= -f2- || true; }
RTMP=${1:-}; KEY=${2:-}; EVERY=${3:-5}
[ -n "$RTMP" ] || read -r -p "Stream address (RTMP URL) [$(envget RTMP_URL)]: " RTMP </dev/tty; RTMP=${RTMP:-$(envget RTMP_URL)}
[ -n "$KEY" ] || read -r -s -p "Stream key [$([ -n "$(envget STREAM_KEY)" ] && echo saved)]: " KEY </dev/tty; echo; KEY=${KEY:-$(envget STREAM_KEY)}
[ -n "$RTMP" ] && [ -n "$KEY" ] || { echo "Need both the stream address and the key."; exit 1; }
cp .env .env.bak
python3 - "$RTMP" "$KEY" <<'PY'
import sys
vals = {"RTMP_URL": sys.argv[1].strip(), "STREAM_KEY": sys.argv[2].strip()}
lines = [l for l in open(".env").read().splitlines() if l.split("=", 1)[0] not in vals]
open(".env", "w").write("\n".join(lines + [f"{k}={v}" for k, v in vals.items()]) + "\n")
PY
echo "Starting the stream..."
docker compose up -d streamer
# Give the stream 20 seconds to come up, then premiere episode 1 and one more every $EVERY minutes.
if docker compose exec -T web node tools/release.mjs status | grep -q "^Queued"; then
  echo "Episode 1 premieres in 20 seconds, then one every $EVERY minutes."
  sleep 20
  docker compose exec -T web node tools/release.mjs start "$EVERY"
fi
echo; echo "Stream log for 30 seconds (it keeps running after this). Look for 'starting ... encoder' and no 'exited' lines:"
timeout 30 docker compose logs -f --since 30s streamer || true
echo; echo "Live. Check the coin's pump.fun page. Stop with: bash tools/stream.sh stop"
