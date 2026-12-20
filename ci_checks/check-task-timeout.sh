#!/bin/bash

# Fails if task.toml sets [agent] timeout_sec or [verifier] timeout_sec above
# the allowed budget.
#
# EarthDataBench reduced-40 cases carry frozen per-case Agent and Verifier
# budgets in ci_checks/reduced40-timeouts.json. Other tasks keep the historical
# 5h cap (GitHub-hosted runners enforce a 6h per-job limit).

set -e

MAX_TIMEOUT_SEC=18000
PAPER_MAX_TIMEOUT_SEC=48600
REPO_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)

# Arguments: task directories (e.g., tasks/my-task) or no args to check all
if [ $# -eq 0 ]; then
    FILES_TO_CHECK=$(find tasks -type f -name "task.toml")
else
    FILES_TO_CHECK=""
    for task_dir in "$@"; do
        if [ -d "$task_dir" ] && [ -f "$task_dir/task.toml" ]; then
            FILES_TO_CHECK="$FILES_TO_CHECK $task_dir/task.toml"
        fi
    done
fi

if [ -z "$FILES_TO_CHECK" ]; then
    echo "No task.toml files to check"
    exit 0
fi

FAILED=0
for file in $FILES_TO_CHECK; do
    if [ ! -f "$file" ]; then
        echo "File $file does not exist, skipping"
        continue
    fi

    echo "Checking $file..."

    RESULT=$(python3 - "$file" "$REPO_ROOT" "$MAX_TIMEOUT_SEC" "$PAPER_MAX_TIMEOUT_SEC" <<'PYEOF'
import json
import re
import sys
from pathlib import Path

try:
    import tomllib
except ModuleNotFoundError:
    import tomli as tomllib

path = Path(sys.argv[1])
repo = Path(sys.argv[2])
default_cap = int(sys.argv[3])
paper_cap = int(sys.argv[4])

# Frozen release budgets are tracked with the public task definitions.
budget_path = repo / "ci_checks/reduced40-timeouts.json"
budgets = json.loads(budget_path.read_text()) if budget_path.is_file() else {}

data = tomllib.loads(path.read_text())
source_case = data.get("metadata", {}).get("source_case")
# run-task.sh resolves symlinked task directories, so the parent name can be
# "repacked-case"; derive the slug from source_case instead.
if path.parent.name in budgets:
    slug = path.parent.name
elif source_case and "/" in source_case:
    slug = re.sub(r"_v\d+$", "", source_case.rsplit("/", 1)[-1]).replace("_", "-")
else:
    slug = path.parent.name
violations = []

for section in ("agent", "verifier"):
    value = data.get(section, {}).get("timeout_sec")
    if value is None:
        continue
    try:
        value_num = float(value)
    except (TypeError, ValueError):
        violations.append(f"{section}.timeout_sec is not numeric: {value!r}")
        continue

    if source_case and slug in budgets:
        expected = budgets[slug][section]
        if int(value_num) != expected:
            violations.append(
                f"{section}.timeout_sec={value_num:g} does not match the frozen "
                f"reduced-40 budget of {expected}s ({expected/3600:g}h)"
            )
        if section == "agent" and value_num > paper_cap:
            violations.append(
                f"{section}.timeout_sec={value_num:g} exceeds the {paper_cap}s "
                "paper ceiling"
            )
    elif value_num > default_cap:
        violations.append(
            f"{section}.timeout_sec={value_num:g} exceeds {default_cap} (5h) cap"
        )

if violations:
    for v in violations:
        print(v)
    sys.exit(1)
PYEOF
    ) || {
        echo "$RESULT" | while IFS= read -r line; do
            [ -n "$line" ] && echo "FAIL $file: $line"
        done
        FAILED=1
        continue
    }
done

if [ $FAILED -eq 1 ]; then
    echo ""
    echo "Some task.toml timeouts are outside the allowed budget."
    echo "EarthDataBench cases must match ci_checks/reduced40-timeouts.json;"
    echo "other tasks stay under 5h so"
    echo "GitHub-hosted runners keep headroom for setup and teardown."
    exit 1
fi

echo "All task.toml timeouts match their allowed budgets"
