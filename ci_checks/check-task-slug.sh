#!/bin/bash

# Enforce a maximum number of hyphen-separated tokens in the task folder name.
# Long slugs become unwieldy in CLI output, CI logs, and artifact paths.
#
# EarthDataBench divergence: slugs are the case registry's ids verbatim
# (_ -> -, trailing _vNN stripped, docs/DECISIONS.md D2), and those run up to
# 7 tokens (id72-two-us-region-forest-stand-height). Keeping registry names
# verbatim beats the template's 3-token brevity bound.

MAX_TOKENS=7

if [ $# -lt 1 ]; then
    echo "Usage: $0 <task-dir> [task-dir ...]" >&2
    exit 2
fi

failed=0
for task_dir in "$@"; do
    slug=$(basename "$task_dir")
    n=$(awk -F- '{print NF}' <<<"$slug")
    if [ "$n" -gt "$MAX_TOKENS" ]; then
        echo "FAIL $task_dir: slug has $n hyphen-separated tokens (max $MAX_TOKENS)"
        failed=1
    else
        echo "PASS $task_dir ($n tokens)"
    fi
done

exit $failed
