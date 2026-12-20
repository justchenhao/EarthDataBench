#!/usr/bin/env python3
"""Run the mounted reduced-40 Docker acceptance gate without paid agents."""

from __future__ import annotations

import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import subprocess


REPO = Path(__file__).resolve().parents[2]
BASE = REPO / "local-validation/phase1-batch"
ALLOWLIST = REPO / "reduced-40.txt"


def result_for(case_dir: Path, slug: str, stage: str) -> dict | None:
    suffix = "nop" if stage == "nop" else "author-replay"
    path = case_dir / "results" / stage / f"{slug}-{suffix}.json"
    if not path.is_file():
        return None
    try:
        payload = json.loads(path.read_text())
        return payload if isinstance(payload, dict) else None
    except (OSError, json.JSONDecodeError):
        return None


def metrics_info(result: dict | None) -> dict:
    if not result:
        return {"path": None, "sha256": None}
    job_dir = result.get("job_dir")
    if not isinstance(job_dir, str):
        return {"path": None, "sha256": None}
    matches = sorted(Path(job_dir).rglob("verifier/metrics.json"))
    if len(matches) != 1:
        return {"path": None, "sha256": None}
    path = matches[0]
    return {
        "path": str(path.relative_to(REPO)) if path.is_relative_to(REPO) else str(path),
        "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
    }


def check_contract(slug: str, stages: dict, results: dict) -> list[str]:
    failures = []
    for name, stage in stages.items():
        if stage["returncode"] != 0:
            failures.append(f"{name}:rc={stage['returncode']}")
    t1, t4, nop = (results.get(name) for name in ("t1", "t4", "nop"))
    if not t1 or t1.get("score") != 0.6 or t1.get("reward") != 0.6:
        failures.append("t1:expected_score_and_reward_0.6")
    if not t4 or t4.get("score") != 0.6 or t4.get("reward") != 0.6:
        failures.append("t4:expected_score_and_reward_0.6")
    if not nop or nop.get("score") != 0.0 or nop.get("reward") != 0.0:
        failures.append("nop:expected_score_and_reward_0")
    hashes = [metrics_info(results.get(name))["sha256"] for name in ("t1", "t4")]
    if not all(hashes) or hashes[0] != hashes[1]:
        failures.append("author_metrics:not_byte_stable")
    for name in ("t1", "t4", "nop"):
        result = results.get(name)
        if not result:
            continue
        manifest_path = Path(result.get("runtime_task", "")) / "mount-manifest.json"
        if not manifest_path.is_file():
            failures.append(f"{name}:missing_mount_manifest")
            continue
        manifest = json.loads(manifest_path.read_text())
        agent = manifest.get("agent_mounts", [])
        verifier = manifest.get("verifier_mounts", [])
        if len(agent) != 1 or agent[0].get("target") != "/root/data" or not agent[0].get("read_only"):
            failures.append(f"{name}:invalid_agent_mount")
        if manifest.get("private_payload_in_agent_mounts"):
            failures.append(f"{name}:private_payload_in_agent_mounts")
        healthcheck = manifest.get("agent_healthcheck") or {}
        if not healthcheck.get("command"):
            failures.append(f"{name}:missing_agent_healthcheck")
        if name == "t1" and not healthcheck.get("verifies_mounted_sha256"):
            failures.append("t1:mounted_public_hashes_not_verified")
        targets = {item.get("target") for item in verifier if item.get("read_only")}
        if "/tests/reference" not in targets:
            failures.append(f"{name}:missing_read_only_verifier_reference")
        if name == "t1" and not manifest.get("public_hashes_verified"):
            failures.append("t1:public_hashes_not_verified")
    return failures


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--cases", help="comma-separated slugs; defaults to reduced-40")
    parser.add_argument("--setting", choices=("base", "open"), default="base")
    args = parser.parse_args()

    allowed = ALLOWLIST.read_text().splitlines()
    selected = args.cases.split(",") if args.cases else allowed
    unknown = sorted(set(selected) - set(allowed))
    if unknown:
        raise SystemExit(f"cases outside reduced-40: {unknown}")
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=True)
    summary_path = out / "summary.json"

    def write_summary(cases: dict) -> None:
        passed = sum(case["state"] == "pass" for case in cases.values())
        summary = {
            "schema_version": "earthdatabench-mounted-reduced40-validation.v1",
            "updated_at": datetime.now(timezone.utc).isoformat(),
            "git_commit": subprocess.check_output(["git", "-C", str(REPO), "rev-parse", "HEAD"], text=True).strip(),
            "payload_mode": "mount",
            "setting": args.setting,
            "real_agent_run": False,
            "expected_cases": len(selected),
            "recorded_cases": len(cases),
            "passed": passed,
            "failed": len(cases) - passed,
            "cases": cases,
        }
        temporary = summary_path.with_suffix(".tmp")
        temporary.write_text(json.dumps(summary, indent=2, ensure_ascii=False) + "\n")
        temporary.replace(summary_path)

    cases = {}
    for slug in selected:
        print(f"VALIDATE {slug}", flush=True)
        case_dir = out / "cases" / slug
        case_dir.mkdir(parents=True, exist_ok=True)
        stages = {}
        commands = {
            "check": "check",
            "t1": "author-replay",
            "t4": "author-replay",
            "nop": "nop",
        }
        for name, kind in commands.items():
            environment = os.environ.copy()
            environment.update({
                "EDB_PAYLOAD_MODE": "mount",
                "EDB_SETTING": args.setting,
                "EDB_AGENT_NETWORK_MODE": "no-network",
                "LITELLM_LOCAL_MODEL_COST_MAP": "true",
                "EDB_RUN_ID": f"mounted-{name}",
                "EDB_WORK_ROOT": str(out / "work"),
                "EDB_RESULT_ROOT": str(case_dir / "results" / name),
                "EDB_VERIFY_PUBLIC_HASHES": "1" if name == "t1" else "0",
            })
            log_path = case_dir / f"{name}.log"
            with log_path.open("w") as log:
                process = subprocess.run(
                    ["bash", str(BASE / "run-task.sh"), slug, kind],
                    cwd=REPO,
                    env=environment,
                    stdout=log,
                    stderr=subprocess.STDOUT,
                    check=False,
                )
            stages[name] = {"returncode": process.returncode, "log": str(log_path.relative_to(out))}
            print(f"  {name}: rc={process.returncode}", flush=True)
        results = {name: result_for(case_dir, slug, name) for name in ("t1", "t4", "nop")}
        failures = check_contract(slug, stages, results)
        cases[slug] = {
            "state": "pass" if not failures else "fail",
            "failures": failures,
            "stages": stages,
            "score": {"t1": (results.get("t1") or {}).get("score"),
                      "t4": (results.get("t4") or {}).get("score"),
                      "nop": (results.get("nop") or {}).get("score")},
            "metrics": {name: metrics_info(results.get(name)) for name in ("t1", "t4", "nop")},
        }
        write_summary(cases)
        print(f"  state={cases[slug]['state']} failures={failures}", flush=True)

    summary = json.loads(summary_path.read_text())
    print(f"SUMMARY pass={summary['passed']} fail={summary['failed']} path={summary_path}")
    raise SystemExit(0 if summary["failed"] == 0 else 1)


if __name__ == "__main__":
    main()
