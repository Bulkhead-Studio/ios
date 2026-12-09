#!/usr/bin/env python3
"""Export incoming SMS/RCS rows from local macOS ~/Library/Messages/chat.db into gitignored data/.

Run this yourself from a Terminal that has macOS Full Disk Access:
    python3 tools/export_local_sms_corpus.py --out data/local_sms.jsonl --limit 300

- Reads chat.db strictly read-only (`mode=ro`).
- Exports ONLY incoming non-iMessage SMS (`service = 'SMS'`, `is_from_me = 0`).
- Optionally masks phone digits (`--mask-phones`) before saving locally.
- Output under `data/` is gitignored and never committed.
"""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
import sys
from pathlib import Path

PHONE_RE = re.compile(r"\+?\d[\d\s\-()]{7,}\d")


def mask_phone(text: str) -> str:
    return PHONE_RE.sub(lambda m: f"PHONE_{len(m.group(0))}", text)


def main() -> int:
    parser = argparse.ArgumentParser(description="Export local incoming SMS for offline Messanen benchmarking.")
    parser.add_argument("--db", default=str(Path.home() / "Library/Messages/chat.db"))
    parser.add_argument("--out", default="data/local_sms.jsonl")
    parser.add_argument("--limit", type=int, default=300)
    parser.add_argument("--mask-phones", action="store_true", help="Replace raw phone numbers with placeholders")
    args = parser.parse_args()

    db_path = Path(args.db).expanduser()
    if not db_path.exists():
        print(f"ERROR: Messages DB not found at {db_path}", file=sys.stderr)
        return 2

    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    except sqlite3.OperationalError as exc:
        print(f"ERROR: Cannot open {db_path} ({exc}). Grant Full Disk Access to your terminal app.", file=sys.stderr)
        return 1

    query = """
        SELECT
            COALESCE(h.id, '') AS sender,
            COALESCE(m.text, '') AS body,
            COALESCE(m.is_spam, 0) AS is_spam
        FROM message m
        LEFT JOIN handle h ON m.handle_id = h.ROWID
        WHERE m.is_from_me = 0
          AND m.service = 'SMS'
          AND m.text IS NOT NULL
          AND length(trim(m.text)) > 0
        ORDER BY m.date DESC
        LIMIT ?
    """
    rows = []
    try:
        cur = conn.execute(query, (args.limit,))
        for sender, body, is_spam in cur.fetchall():
            if args.mask_phones:
                sender = mask_phone(sender)
                body = mask_phone(body)
            rows.append({
                "sender": sender,
                "body": body,
                "label": "junk" if is_spam else "allow",
            })
    finally:
        conn.close()

    out_path = Path(args.out)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    with out_path.open("w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, ensure_ascii=False) + "\n")

    spam_count = sum(1 for r in rows if r["label"] == "junk")
    print(f"Exported {len(rows)} incoming SMS rows ({spam_count} marked spam) -> {out_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
