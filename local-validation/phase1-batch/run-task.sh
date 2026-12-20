#!/usr/bin/env bash
# Batch local validation driver for converted EarthDataBench tasks.
#
# Builds use canonical task directories directly; runtime contains only small
# config/code files. Prebuilt images own data/reference/input payloads, so no
# build-context or runtime duplicate is created. task.toml and instruction.md
# are independent copies to keep runtime edits out of canonical sources.
#
# Per-task work dirs
# and images keep tasks independent; identical FROM + pip layers across tasks
# mean Docker caches the shared dependency layer once for all of them.
#
# Usage: run-task.sh <slug> check|build|runtime|author-replay|nop
#   check   - run the repository static checks against the task
#   build   - build agent + verifier images (validation-only copies)
#   runtime - assemble runtime-task/ (docker_image injection) and smoke-test
#   author-replay - normalized author product, expects score=reward 0.6
#   nop     - empty output, expects score=reward 0
#
# The default mount mode builds payload-free images and generates read-only
# Public A agent mounts plus isolated private verifier mounts. EDB_RESULT_ROOT
# can redirect validation JSON without overwriting historical results.
#
set -euo pipefail

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
BASE=$REPO/local-validation/phase1-batch
SLUG=${1:?usage: run-task.sh <slug> check|build|runtime|author-replay|nop}
STAGE=${2:-}
SETTING=${EDB_SETTING:-base}
PAYLOAD_MODE=${EDB_PAYLOAD_MODE:-mount}
[ "$PAYLOAD_MODE" = image ] || [ "$PAYLOAD_MODE" = mount ] || {
  echo "EDB_PAYLOAD_MODE must be image or mount" >&2
  exit 2
}

TASK=$(find -L "$REPO/tasks" -mindepth 2 -maxdepth 2 -type d -name "$SLUG" -print -quit)
[ -n "$TASK" ] || { echo "no task dir for slug $SLUG" >&2; exit 2; }
TASK=$(readlink -f "$TASK")
DOMAIN=$(basename "$(dirname "$TASK")")
WORK=${EDB_WORK_ROOT:-$BASE/work}/$SLUG
BUILD=$WORK/build
RUN_ID=${EDB_RUN_ID:-$STAGE-$(date +%Y%m%d-%H%M%S)}
RUNTIME=$WORK/runtime-task
RESULT_ROOT=${EDB_RESULT_ROOT:-$BASE/results}
if [ "$STAGE" != runtime ]; then
  RUNTIME=$WORK/runtime-task-$RUN_ID
fi
PY=${EDB_PYTHON:-python3}
[ -x "$PY" ] || PY=python3

PIP_INDEX=${EDB_PIP_INDEX:-https://pypi.org/simple}
AGENT_IMAGE=edb-$SLUG-agent:$PAYLOAD_MODE
VERIFIER_IMAGE=edb-$SLUG-verifier:$PAYLOAD_MODE
RUNTIME_AGENT_IMAGE=${EDB_RUNTIME_AGENT_IMAGE:-$AGENT_IMAGE}

case "$STAGE" in
  check|build|runtime) ;;
  author-replay)
    AGENT=oracle
    RUN_KIND=author_replay
    RESULT_SUFFIX=author-replay
    EXPECTED_REWARD=0.6
    ;;
  nop)
    AGENT=nop
    RUN_KIND=nop
    RESULT_SUFFIX=nop
    EXPECTED_REWARD=0
    ;;
  *) echo "Usage: $0 <slug> check|build|runtime|author-replay|nop" >&2; exit 2 ;;
esac

if [ "$STAGE" != check ] && ! docker info >/dev/null 2>&1; then
  echo "Docker is unavailable; start Docker and ensure the current user can access it" >&2
  exit 1
fi

do_checks() {
  local pass=0 fail=0 c out rc
  for c in "$REPO"/ci_checks/check-*.sh; do
    # `|| rc=$?` keeps a failing check from killing the loop under set -e
    rc=0
    out=$(bash "$c" "$TASK" 2>&1) || rc=$?
    if [ $rc -ne 0 ]; then
      fail=$((fail+1)); echo "== FAIL $c (rc=$rc)"; echo "$out" | tail -5
    else
      pass=$((pass+1))
    fi
  done
  echo "static checks: pass=$pass fail=$fail"
  [ "$fail" -eq 0 ]
}

refresh_build_copies() {
  docker image inspect python:3.12-slim-bookworm >/dev/null 2>&1 || {
    echo "missing base image python:3.12-slim-bookworm -- run: docker pull python:3.12-slim-bookworm" >&2
    exit 1
  }

  # Avoid deleting and recopying hundreds of thousands of small files on every
  # stage. Frozen payloads are covered by data.sha256; verifier code and both
  # Dockerfiles cover every generated file that can affect an image build.
  local stamp
  stamp=$(sha256sum "$TASK/environment/Dockerfile" "$TASK/environment/data.sha256" \
    "$TASK/tests/Dockerfile" "$TASK/tests/test.sh" "$TASK/tests/test_score.py" | sha256sum)
  if [ -d "$TASK/tests/reference/evaluator/native_task" ]; then
    stamp="$stamp$(find "$TASK/tests/reference/evaluator/native_task" -type f -print0 | sort -z | xargs -0 sha256sum)"
  fi
  if [ -f "$BUILD/.source-stamp" ] && [ "$(cat "$BUILD/.source-stamp")" = "$stamp" ]; then
    return
  fi

  mkdir -p "$BUILD"
  printf '%s\n' "$stamp" > "$BUILD/.source-stamp"
  # Build directly from the canonical task directory; do not create a second
  # build-context copy. Frozen payload changes are covered by the stamp above.
}

do_build() {
  local agent_dockerfile=$TASK/environment/Dockerfile
  local verifier_dockerfile=$TASK/tests/Dockerfile
  local agent_context=$TASK/environment
  local verifier_context=$TASK/tests
  if [ "$PAYLOAD_MODE" = mount ]; then
    agent_dockerfile=$RUNTIME/environment/Dockerfile
    verifier_dockerfile=$RUNTIME/tests/Dockerfile
    agent_context=$RUNTIME/environment
    verifier_context=$RUNTIME/tests
  fi
  local apt_mirror=${EDB_APT_MIRROR:-}
  # Render temporary Dockerfiles outside canonical tasks; payload contexts stay
  # in place and other model batches continue using their original definitions.
  if [ -n "$apt_mirror" ]; then
    mkdir -p "$WORK"
    sed "s|https://mirrors.aliyun.com|$apt_mirror|g" "$agent_dockerfile" >"$WORK/Dockerfile.agent"
    sed "s|https://mirrors.aliyun.com|$apt_mirror|g" "$verifier_dockerfile" >"$WORK/Dockerfile.verifier"
    agent_dockerfile=$WORK/Dockerfile.agent
    verifier_dockerfile=$WORK/Dockerfile.verifier
  fi
  docker build --network=host --build-arg "PIP_INDEX_URL=$PIP_INDEX" -f "$agent_dockerfile" \
    -t "$AGENT_IMAGE" "$agent_context" >"$WORK/build-agent.log" 2>&1 \
    || { tail -30 "$WORK/build-agent.log"; exit 1; }
  docker build --network=host --build-arg "PIP_INDEX_URL=$PIP_INDEX" -f "$verifier_dockerfile" \
    -t "$VERIFIER_IMAGE" "$verifier_context" >"$WORK/build-verifier.log" 2>&1 \
    || { tail -30 "$WORK/build-verifier.log"; exit 1; }
  if [ "$PAYLOAD_MODE" = mount ]; then
    docker run --rm --entrypoint sh "$AGENT_IMAGE" -c \
      'test -d /root/data && test -z "$(ls -A /root/data)"'
    docker run --rm --entrypoint sh "$VERIFIER_IMAGE" -c \
      'test ! -e /tests/reference && test ! -e /tests/input && test ! -e /tests/expert_product'
  fi
}

make_runtime_task() {
  rm -rf "$RUNTIME"
  mkdir -p "$RUNTIME"
  # Runtime uses prebuilt images, so payloads already exist inside the images.
  # Stream only the small configuration/code tree. Public and verifier payloads
  # are baked into their separate Docker images, so linking or copying them here
  # is wasted work. This also avoids pathological DTFS linkat behavior when a
  # Some release tasks may be materialized from a separate local worktree.
  runtime_excludes=(
    ./environment/data
    ./tests/reference
    ./tests/input
    ./tests/expert_product
  )
  # Real agents never use the normalized author replay. Excluding it avoids
  # copying author products (up to several hundred MiB per case) into a trial
  # runtime that only needs the instruction and evaluator contract.
  if [ "${EDB_RUNTIME_PROFILE:-}" = real-agent ]; then
    runtime_excludes+=(./solution)
  fi
  tar -C "$TASK" "${runtime_excludes[@]/#/--exclude=}" \
    -cf - . | tar -C "$RUNTIME" -xf -
  rm -rf "$RUNTIME/environment/data" "$RUNTIME/tests/reference" \
    "$RUNTIME/tests/input" "$RUNTIME/tests/expert_product"
  # Runtime-only edits must never write through hard links into canonical files.
  rm -f "$RUNTIME/task.toml" "$RUNTIME/instruction.md"
  cp -a "$TASK/task.toml" "$RUNTIME/task.toml"
  cp -a "$TASK/instruction.md" "$RUNTIME/instruction.md"

  if [ "$STAGE" = author-replay ]; then
    [ -f "$RUNTIME/solution/solve.sh" ] || {
      echo "missing normalized author replay for $SLUG" >&2
      exit 1
    }
  fi

  case "$SETTING" in
    base) ;;
    hard)
      [ -f "$RUNTIME/variants/open/instruction.md" ] || {
        echo "missing reviewed Open prompt for $SLUG" >&2
        exit 1
      }
      cp "$RUNTIME/variants/open/instruction.md" "$RUNTIME/instruction.md"
      ;;
    *) echo "EDB_SETTING must be base or open, got $SETTING" >&2; exit 2 ;;
  esac

  # Inject the locally built image tags; the task has no [verifier.environment]
  # table, so one is appended (valid TOML: sub-table may follow the parent).
  AGENT_IMAGE="$RUNTIME_AGENT_IMAGE" VERIFIER_IMAGE="$VERIFIER_IMAGE" \
  TASK_FILE="$RUNTIME/task.toml" "$PY" - <<'PY'
import json, os, re
from pathlib import Path

p = Path(os.environ["TASK_FILE"])
text = p.read_text()
text, n = re.subn(
    r'(?m)^\[environment\]\n',
    '[environment]\ndocker_image = "%s"\n' % os.environ["AGENT_IMAGE"],
    text, count=1,
)
assert n == 1, "environment docker_image injection failed"
text += '\n[verifier.environment]\ndocker_image = "%s"\n' % os.environ["VERIFIER_IMAGE"]

# Agent egress: the trial may only reach the model gateway. Harbor enforces
# this with its nftables/gost sidecar, so pip, apt and arbitrary HTTPS are
# blocked while DNS and the gateway stay reachable. Set EDB_AGENT_NETWORK_MODE
# = public to opt out.
mode = os.environ.get("EDB_AGENT_NETWORK_MODE", "no-network").strip().lower()
if mode and mode != "public":
    hosts = [h.strip() for h in os.environ.get(
        "EDB_ALLOWED_AGENT_HOSTS", "").split(",") if h.strip()]
    if mode == "allowlist":
        assert hosts, "EDB_ALLOWED_AGENT_HOSTS is required in allowlist mode"
    agent_table = re.search(r'(?ms)^\[agent\][^\n]*\n(.*?)(?=^\[|\Z)', text)
    assert agent_table is not None, "missing [agent] table for egress policy"
    if "network_mode" not in agent_table.group(1):
        allowed = "allowed_hosts = %s\n" % json.dumps(hosts) if mode == "allowlist" else ""
        text, k = re.subn(
            r'(?m)^\[agent\][^\n]*\n',
            lambda m: m.group(0)
            + 'network_mode = "%s"\n' % mode
            + allowed,
            text, count=1,
        )
        assert k == 1, "agent egress policy injection failed"
p.write_text(text)
PY

  if [ "$PAYLOAD_MODE" = mount ]; then
    MOUNT_RUNTIME_ARGS=()
    if [ "${EDB_VERIFY_PUBLIC_HASHES:-0}" = 1 ]; then
      MOUNT_RUNTIME_ARGS+=(--verify-public-hashes)
    fi
    EDB_SLUG="$SLUG" EDB_DOMAIN="$DOMAIN" \
      "$PY" "$BASE/prepare-mounted-runtime.py" "$TASK" "$RUNTIME" \
      "${MOUNT_RUNTIME_ARGS[@]}"
  fi

  harbor run -p "$RUNTIME" -a oracle -e docker --print-config >/dev/null
}

do_run() {
  local jobs=$WORK/jobs/$RUN_KIND
  local verify_rc=0
  mkdir -p "$jobs" "$RESULT_ROOT"
  local job_name=$SLUG-$RUN_ID
  harbor run \
    -p "$RUNTIME" \
    -a "$AGENT" \
    -e docker \
    --n-concurrent 1 \
    --job-name "$job_name" \
    --jobs-dir "$jobs"

  local job_dir=$jobs/$job_name
  local check_args=("$job_dir" --require-ctrf)
  if [ -n "$EXPECTED_REWARD" ]; then
    check_args+=(--expect-reward "$EXPECTED_REWARD")
  fi
  "$PY" "$REPO/ci_checks/check-verifier-output.py" \
    "${check_args[@]}" || verify_rc=$?

  "$PY" - "$job_dir" "$AGENT" "$RUN_KIND" "$EXPECTED_REWARD" "$job_name" "$RUNTIME" "$SETTING" \
    >"$RESULT_ROOT/$SLUG-$RESULT_SUFFIX.json" <<'PY'
import hashlib, json, os, sys
from pathlib import Path

job = Path(sys.argv[1])
trial = next(p for p in job.rglob("verifier/reward.txt")).parent.parent
result = json.loads((trial / "result.json").read_text())
ctrf = json.loads(next(p for p in job.rglob("ctrf.json")).read_text())
metrics = trial / "verifier" / "metrics.json"
payload = json.loads(metrics.read_text()) if metrics.exists() else None
rewards = result.get("verifier_result", {}).get("rewards", {}) or {}
run_kind = sys.argv[3]
summary = {
    "schema_version": "earthdatabench-local-validation.v2",
    "run_kind": run_kind,
    "payload_mode": os.environ.get("EDB_PAYLOAD_MODE", "image"),
    "runtime_task": sys.argv[6],
    "harbor_agent": sys.argv[2],
    "setting": sys.argv[7],
    "prompt_sha256": hashlib.sha256((Path(sys.argv[6]) / "instruction.md").read_bytes()).hexdigest(),
    "expected_score": float(sys.argv[4]) if sys.argv[4] else None,
    "job_name": sys.argv[5],
    "job_dir": str(job),
    "solution_provenance": "normalized_author_product" if run_kind == "author_replay" else run_kind,
    "score": payload.get("score") if payload else None,
    "score_level": payload.get("score_level", payload.get("level")) if payload else None,
    "evaluator_status": payload.get("status") if payload else None,
    "reason_code": payload.get("reason_codes", payload.get("reason")) if payload else None,
    "reward": rewards.get("reward"),
    "harbor_rewards": rewards,
    "exception": result.get("exception_info"),
    "ctrf_summary": ctrf.get("results", {}).get("summary"),
    "evaluator_payload": payload,
}
print(json.dumps(summary, indent=2))
PY

  "$PY" -c "import json;d=json.load(open('$RESULT_ROOT/$SLUG-$RESULT_SUFFIX.json'));print('$SLUG $RUN_KIND: reward', d['reward'], 'score', d['score'])"
  return "$verify_rc"
}

case "$STAGE" in
  check) do_checks ;;
  build)
    mkdir -p "$WORK"; refresh_build_copies
    if [ "$PAYLOAD_MODE" = mount ]; then make_runtime_task; fi
    do_build
    ;;
  runtime)
    mkdir -p "$WORK"; refresh_build_copies; make_runtime_task
    ;;
  author-replay|nop)
    mkdir -p "$WORK"
    do_checks
    refresh_build_copies
    make_runtime_task
    do_build
    do_run
    ;;
esac
