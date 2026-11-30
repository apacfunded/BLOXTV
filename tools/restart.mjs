// Restarts the show from episode 1 and keeps the finished episodes: they go back into the hidden release
// queue, and votes, the fee log and the fund are cleared. Run on the server:
//   docker compose exec web node tools/restart.mjs
// Then release them again:  docker compose exec web node tools/release.mjs start 5
for (let i = 0; i < 60; i++) { try { await fetch("http://localhost:3000/api/state"); break; } catch { if (i === 0) console.log("Waiting for the server to start…"); await new Promise((r) => setTimeout(r, 1000)); } }
const res = await fetch("http://localhost:3000/api/admin/reset", { method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ confirm: "RESET", keepEpisodes: true }) });
const out = await res.json();
console.log(out.ok ? `Restarted: ${out.queued} episode(s) queued and hidden, fund and votes cleared.` : `Restart failed: ${out.error}`);
if (!out.ok) process.exit(1);
