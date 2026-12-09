# Telegraph MCP (`tools/telegraph-mcp`)

The **Engine Order Telegraph** between the **Bridge** (Claude, Codex/ChatGPT, Gemini, Grok, T3) and the **Engine Room** (Apple Health + Apple Watch via `Knurl`, `Tare`, and `Gram`).

- **Reads (0 ms local):** Incremental HealthKit delta snapshots from the user's iCloud Ubiquity Container (workouts + per-lap splits, sleep stages, HRV/RHR, body composition from `Tare`, nutrition from `Gram`, and Phase 2 strength logs).
- **Writes (agent → Watch):** Enqueues `PlannedWatchWorkout` records (`packages/BulkheadHealth`) into iCloud + Private CloudKit silent push so `Knurl` schedules them natively into Apple Watch Workout via `WorkoutScheduler`.
- **Transport:** Local `stdio` MCP + optional private Streamable HTTP over localhost/Tailscale. Zero cloud servers.
