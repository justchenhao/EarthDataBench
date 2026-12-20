#!/usr/bin/env python3
"""Summarize one complete reduced-40 Base/Open Agent configuration."""

from __future__ import annotations

import argparse
import json
import math
from pathlib import Path
import re


REPO = Path(__file__).resolve().parents[2]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--setting", choices=("base", "open"), required=True)
    parser.add_argument("--agent", required=True)
    parser.add_argument("--model", required=True)
    parser.add_argument("--results-root", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()

    slugs = REPO.joinpath("reduced-40.txt").read_text().splitlines()
    assert len(slugs) == len(set(slugs)) == 40
    model_safe = re.sub(r"[^A-Za-z0-9._-]", "-", args.model)
    rows = []
    missing = []
    for slug in slugs:
        path = args.results_root / f"{slug}-{args.setting}-{args.agent}-{model_safe}.json"
        if not path.is_file():
            missing.append(str(path))
            continue
        result = json.loads(path.read_text())
        status = result.get("evaluator_status")
        delivered = status == "scored"
        score = result.get("score") if delivered else 0.0
        if isinstance(score, bool) or not isinstance(score, (int, float)) or not math.isfinite(score):
            raise SystemExit(f"invalid scientific score in {path}: {score!r}")
        if not 0.0 <= score <= 1.0:
            raise SystemExit(f"score outside [0, 1] in {path}: {score}")
        reward = result.get("reward")
        if delivered and (not isinstance(reward, (int, float)) or float(reward) != float(score)):
            raise SystemExit(f"score/reward mismatch in {path}")
        rows.append({
            "slug": slug,
            "delivered": delivered,
            "score": float(score),
            "evaluator_status": status,
            "result": str(path),
        })
    if missing:
        raise SystemExit("incomplete reduced-40 run; missing results:\n" + "\n".join(missing))

    total = len(rows)
    summary = {
        "schema_version": "earthdatabench-reduced40-result-summary.v1",
        "setting": args.setting,
        "agent": args.agent,
        "model": args.model,
        "cases": total,
        "score": 100.0 * sum(row["score"] for row in rows) / total,
        "delivery_percent": 100.0 * sum(row["delivered"] for row in rows) / total,
        "scientific_pass_0_4_percent": 100.0 * sum(row["score"] >= 0.4 for row in rows) / total,
        "expert_pass_0_6_percent": 100.0 * sum(row["score"] >= 0.6 for row in rows) / total,
        "tasks": rows,
    }
    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps({key: value for key, value in summary.items() if key != "tasks"}, indent=2))


if __name__ == "__main__":
    main()
