#!/bin/bash
# EarthDataBench-specific Base/Open contract. Other template tasks are skipped.
set -u
TASK_DIR=$1
REPO_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
[ -f "$TASK_DIR/task.toml" ] || { echo "missing task.toml"; exit 1; }
if ! grep -q '^source_case = ' "$TASK_DIR/task.toml"; then
  exit 0
fi
failed=0
if ! grep -qE '^##[[:space:]]+Product construction\b' "$TASK_DIR/instruction.md"; then
  echo "FAIL $TASK_DIR/instruction.md: root prompt is not the Base variant"
  failed=1
fi
if [ -d "$TASK_DIR/authoring" ]; then
  echo "FAIL $TASK_DIR/authoring: hints must not ship in the Base/Open task"
  failed=1
fi
open="$TASK_DIR/variants/open/instruction.md"
if [ ! -f "$open" ]; then
  echo "FAIL $open: reviewed Open prompt is missing"
  failed=1
else
  if grep -qE '^##[[:space:]]+Product construction\b' "$open"; then
    echo "FAIL $open: Open contains Product construction"
    failed=1
  fi
  if ! grep -qF 'Method choices are not prescribed' "$open"; then
    echo "FAIL $open: missing method-neutral declaration"
    failed=1
  fi
fi
exit "$failed"
