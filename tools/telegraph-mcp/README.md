<p align="center"><img src="../../assets/telegraph-banner.svg" width="820" alt="Telegraph MCP — Local Mac MCP bridge between AI agents and Apple Health" /></p>

# Telegraph MCP (`tools/telegraph-mcp`)

The **Engine Order Telegraph** between the **Bridge** (Claude, Codex/ChatGPT, Gemini, Grok, T3) and the **Engine Room** (Apple Health + Apple Watch via `Knurl`, `Tare`, and `Gram`).

- **Zero-dependency Swift 6 binary:** Directly links `../../packages/BulkheadCore` and `../../packages/BulkheadHealth` for zero schema drift and instant native startup.
- **Read tools:** `get_workouts` (with per-lap `workoutActivities`), `get_daily_summary` (sleep stages, HRV, RHR, VO2max, `Tare` body comp, `Gram` nutrition), `get_sync_status`.
- **Watch workout write tools:** `schedule_watch_workout` (validates via Apple `WorkoutKit` rules before writing to iCloud `inbox/planned-workouts/` + optional `--cloudkit-nudge`), `list_planned_workouts`, `cancel_planned_workout`.
- **Gram meal write tools:** `log_gram_meal` (validates macro points & writes to iCloud `inbox/gram-meals/` for idempotent `Gram` ingest + Apple Health `Dietary*` sync), `list_gram_meals`, `cancel_gram_meal`.
- **Run:**
  ```sh
  swift test
  swift run telegraph-mcp --container <path>                # stdio MCP (default)
  swift run telegraph-mcp --http 127.0.0.1:8787             # optional Streamable HTTP
  ```
