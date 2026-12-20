#!/usr/bin/env bash
# Run a real Base/Open agent trial. Author replay and nop use run-task.sh instead.
set -euo pipefail

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
BASE=$REPO/local-validation/phase1-batch
SLUG=${1:?usage: run-agent.sh <slug> <base|open> <agent> <model>}
SETTING=${2:?usage: run-agent.sh <slug> <base|open> <agent> <model>}
AGENT=${3:?usage: run-agent.sh <slug> <base|open> <agent> <model>}
MODEL=${4:?usage: run-agent.sh <slug> <base|open> <agent> <model>}
[ "$SETTING" = base ] || [ "$SETTING" = open ] || {
  echo "setting must be base or open" >&2
  exit 2
}
case "$AGENT" in oracle|nop) echo "oracle/nop are not real agent trials" >&2; exit 2 ;; esac

export EDB_AGENT_NETWORK_MODE="${EDB_AGENT_NETWORK_MODE:-allowlist}"
if [ "$EDB_AGENT_NETWORK_MODE" = allowlist ] && [ -z "${EDB_ALLOWED_AGENT_HOSTS:-}" ]; then
  echo "set EDB_ALLOWED_AGENT_HOSTS to the model API hostname" >&2
  exit 2
fi

# TokenPlan uses the Codex OPENAI_API_KEY convention. An explicit
# OPENAI_API_KEY always takes precedence; the token value is never logged.
if [ "$AGENT" = codex ] && [ -n "${TOKENPLAN_API_KEY:-}" ] && [ -z "${OPENAI_API_KEY:-}" ]; then
  export OPENAI_API_KEY="$TOKENPLAN_API_KEY"
fi

TASK=$(find -L "$REPO/tasks" -mindepth 2 -maxdepth 2 -type d -name "$SLUG" -print -quit)
[ -n "$TASK" ] || { echo "no task dir for $SLUG" >&2; exit 2; }
TASK=$(readlink -f "$TASK")
WORK=${EDB_WORK_ROOT:-$BASE/work}/$SLUG
RUNTIME=$WORK/runtime-task
PY=${EDB_PYTHON:-python3}
[ -x "$PY" ] || PY=python3

bash "$BASE/run-task.sh" "$SLUG" check
EDB_SETTING=$SETTING bash "$BASE/run-task.sh" "$SLUG" build
EDB_SETTING=$SETTING EDB_RUNTIME_PROFILE=real-agent bash "$BASE/run-task.sh" "$SLUG" runtime

JOB_NAME=$SLUG-$SETTING-$AGENT-$(date +%Y%m%d-%H%M%S)
MODEL_SAFE=$(printf '%s' "$MODEL" | tr -c 'A-Za-z0-9._-' '-')
RESULT_ROOT=${EDB_RESULT_ROOT:-$BASE/results}
RESULT_PATH=$RESULT_ROOT/$SLUG-$SETTING-$AGENT-$MODEL_SAFE.json
JOBS=$WORK/jobs/real_agent/$SETTING/$AGENT
mkdir -p "$JOBS" "$RESULT_ROOT"
AGENT_ARGS=()
if [ -n "${EDB_AGENT_CONFIG:-}" ]; then
  AGENT_ARGS+=(--ak "config=$EDB_AGENT_CONFIG")
fi
if [ -n "${EDB_AGENT_VERSION:-}" ]; then
  AGENT_ARGS+=(--ak "version=$EDB_AGENT_VERSION")
fi
if [ -n "${EDB_REASONING_EFFORT:-}" ]; then
  AGENT_ARGS+=(--ak "reasoning_effort=$EDB_REASONING_EFFORT")
fi
rc=0
harbor run -p "$RUNTIME" -a "$AGENT" -m "$MODEL" -e docker \
  "${AGENT_ARGS[@]}" \
  --n-concurrent 1 --job-name "$JOB_NAME" --jobs-dir "$JOBS" || rc=$?

"$PY" - "$JOBS/$JOB_NAME" "$SLUG" "$SETTING" "$AGENT" "$MODEL" "$RUNTIME" "$JOB_NAME" \
  >"$RESULT_PATH" <<'PY'
import hashlib,json,sys
from pathlib import Path
job=Path(sys.argv[1]); setting=sys.argv[3]
trial=next(p for p in job.rglob('verifier/reward.txt')).parent.parent
result=json.loads((trial/'result.json').read_text())
metrics=trial/'verifier'/'metrics.json'
payload=json.loads(metrics.read_text()) if metrics.exists() else None
ctrf_path=next(p for p in job.rglob('ctrf.json'))
ctrf=json.loads(ctrf_path.read_text())
rewards=result.get('verifier_result',{}).get('rewards',{}) or {}
print(json.dumps({
 'schema_version':'earthdatabench-local-validation.v2',
 'run_kind':'real_agent_trial','setting':setting,
 'prompt_sha256':hashlib.sha256((Path(sys.argv[6])/'instruction.md').read_bytes()).hexdigest(),
 'harbor_agent':sys.argv[4],'model':sys.argv[5],'job_name':sys.argv[7],'job_dir':str(job),
 'score':payload.get('score') if payload else None,
 'score_level':payload.get('score_level',payload.get('level')) if payload else None,
 'evaluator_status':payload.get('status') if payload else None,
 'reward':rewards.get('reward'),'harbor_rewards':rewards,
 'exception':result.get('exception_info'),
 'ctrf_summary':ctrf.get('results',{}).get('summary'),'evaluator_payload':payload,
},indent=2))
PY
exit "$rc"
