# EarthDataBench reduced-40 guide

This guide is the complete user workflow for the 40-case public Harbor release.
It starts with a fresh clone and ends with scientific Agent results. The default
profile is exactly `reduced-40.txt`; no optional full-input task is required.

## 1. Settings, data boundaries, and scores

- **Base** provides the method description from the source research workflow.
- **Open** provides the same scientific inputs and output contract without
  prescribing the production method.
- Both settings use the same frozen task resources and scientific Verifier.
- Public A is mounted read-only at `/root/data` in the Agent container.
- Private B/C is mounted read-only only in the separate Verifier container.
- The normalized author replay must score `0.6`; an empty submission must score
  `0`. Author calibration is an infrastructure check, not an independent oracle.

The score uses the cumulative `0.0, 0.2, 0.4, 0.6, 0.8, 1.0` staircase. Common
aggregate metrics are mean Score over all 40 tasks, Delivery (entering
scientific scoring), and the percentages reaching at least `0.4` and `0.6`.

## 2. Prerequisites and installation

Use a machine with Git, Python 3.12, Docker, sufficient disk space for Docker
images and Public A, and network access to package/model providers. Install
[uv](https://docs.astral.sh/uv/), then:

```bash
git clone https://github.com/justchenhao/EarthDataBench.git
cd EarthDataBench
uv tool install 'harbor==0.24.0'
uv tool install 'huggingface_hub==2.4.0'
docker pull python:3.12-slim-bookworm
docker info >/dev/null
```

Use Python 3.12 for the host-side tools. The scientific Python environments are
built separately by each task's Dockerfiles. No local scientific environment or
external Python runtime is required for reduced-40.

Set portable paths once in each shell:

```bash
export EDB_ROOT="$PWD"
export EDB_HF_ROOT="${EDB_HF_ROOT:-$HOME/.cache/earthdatabench}"
export EDB_PUBLIC_ROOT="$EDB_HF_ROOT/public"
export EDB_PRIVATE_ROOT="$EDB_HF_ROOT/private"
export EDB_WORK_ROOT="$EDB_HF_ROOT/work"
export EDB_RESULT_ROOT="$EDB_HF_ROOT/results"
export EDB_PUBLIC_REV=fe2d94ec10e920210672e7a8f1986a54c64e27b0
export EDB_PRIVATE_REV=c1e299d4fe1239e5824d51c91ace5a6868fc0f61
```

`EDB_PUBLIC_ROOT` must contain `pub/`; `EDB_PRIVATE_ROOT` must contain `priv/`.
Work, results, and acceptance output should remain outside the Git worktree.

## 3. Download and verify the data

Public A is anonymous. Private B/C currently requires authorization:

```bash
hf auth login
```

### One-case smoke download

```bash
DOMAIN=hydrology
SLUG=camele-ivd-et
hf download justchenhao/EarthDataBench_pub \
  --repo-type dataset --revision "$EDB_PUBLIC_REV" \
  --include "pub/$DOMAIN/$SLUG/*" --local-dir "$EDB_PUBLIC_ROOT"
hf download justchenhao/EarthDataBench \
  --repo-type dataset --revision "$EDB_PRIVATE_REV" \
  --include "priv/$DOMAIN/$SLUG/*" --local-dir "$EDB_PRIVATE_ROOT"
```

### Complete reduced-40 download

Only run this when you are ready to store and validate all 40 cases. The public
scientific inputs are much larger than the Git repository.

```bash
hf download justchenhao/EarthDataBench_pub \
  --repo-type dataset --revision "$EDB_PUBLIC_REV" \
  --include "pub/*" --local-dir "$EDB_PUBLIC_ROOT"
hf download justchenhao/EarthDataBench \
  --repo-type dataset --revision "$EDB_PRIVATE_REV" \
  --include "priv/*" --local-dir "$EDB_PRIVATE_ROOT"
```

Check that every case has the expected layout and that each HF Public A manifest
is byte-identical to the task's Git-tracked manifest:

```bash
python3 - <<'PY'
from pathlib import Path
import os

repo = Path(os.environ["EDB_ROOT"])
public = Path(os.environ["EDB_PUBLIC_ROOT"])
private = Path(os.environ["EDB_PRIVATE_ROOT"])
slugs = repo.joinpath("reduced-40.txt").read_text().splitlines()
assert len(slugs) == len(set(slugs)) == 40
for slug in slugs:
    matches = list(repo.joinpath("tasks").glob(f"*/{slug}/task.toml"))
    assert len(matches) == 1, slug
    domain = matches[0].parent.parent.name
    pub = public / "pub" / domain / slug
    priv = private / "priv" / domain / slug
    assert (pub / "data").is_dir(), pub
    assert (pub / "data.sha256").read_bytes() == \
        (matches[0].parent / "environment/data.sha256").read_bytes(), slug
    assert (priv / "reference").is_dir(), priv
    assert (priv / "solution/author-replay.tar").is_file(), priv
print("PASS: reduced-40 Public A / Private B/C layout and manifests")
PY
```

The acceptance run below additionally checks every Public A file's SHA-256 and
every author replay against its Git-tracked replay manifest. Existing data can
be reused through the same directory layout; a fresh full download is not
needed when those exact pinned payloads are already present.

## 4. Validate before running a paid Agent

### Canary

```bash
python3 local-validation/phase1-batch/validate-reduced40.py \
  --setting base --cases camele-ivd-et --out "$EDB_HF_ROOT/acceptance/camele-base"
```

### All 40 cases

```bash
python3 local-validation/phase1-batch/validate-reduced40.py \
  --setting base --out "$EDB_HF_ROOT/acceptance/reduced40-base"

python3 local-validation/phase1-batch/validate-reduced40.py \
  --setting open --out "$EDB_HF_ROOT/acceptance/reduced40-open"
```

Both settings have independently passed this Docker/Harbor acceptance for all
40 cases: author T1/T4 scored `0.6` with byte-identical metrics, nop scored `0`,
and no Harbor exception occurred. These are calibration results, not real-Agent
scores. For each case and selected setting, the driver:

1. runs 22 static checks;
2. builds payload-free Agent and Verifier images from the task Dockerfiles;
3. verifies Public A and mounts it read-only only into the Agent;
4. mounts Private B/C read-only only into the separate Verifier;
5. runs author replay twice and requires score/reward `0.6` with byte-identical
   `metrics.json` payloads;
6. runs nop and requires score/reward `0`;
7. requires valid Harbor outputs and CTRF protocol reports.

No real model Agent is called. The final line must be:

```text
SUMMARY pass=40 fail=0 ...
```

The machine-readable result is `summary.json` under the selected output
directory. To retry selected cases after fixing an infrastructure problem:

```bash
python3 local-validation/phase1-batch/validate-reduced40.py \
  --setting open --cases slug-one,slug-two --out "$EDB_HF_ROOT/acceptance/retry-open"
```

Do not interpret an infrastructure failure as a scientific zero or start a paid
Agent batch before the relevant cases pass this gate.

## 5. Configure an Agent and provider

All 17 evaluated model × harness combinations are listed in
[`local-validation/agent-configs/evaluated-agents.yaml`](../local-validation/agent-configs/evaluated-agents.yaml).
The file distinguishes ready-to-edit provider configs from providers that you
must supply. Open-Science and EvoScientist are external harnesses, not Harbor
built-in agents.

### Codex with official OpenAI Responses

```bash
export OPENAI_API_KEY='<your OpenAI API key>'
export EDB_AGENT_CONFIG="$EDB_ROOT/local-validation/agent-configs/codex-openai.toml"
export EDB_ALLOWED_AGENT_HOSTS=api.openai.com
export EDB_AGENT_VERSION=0.167.0
export EDB_REASONING_EFFORT=medium
AGENT=codex
MODEL=gpt-6-astra
```

### Codex with Intern InkStone / TokenPlan

```bash
export TOKENPLAN_API_KEY='<your TokenPlan API key>'
export EDB_AGENT_CONFIG="$EDB_ROOT/local-validation/agent-configs/codex-tokenplan.toml"
export EDB_ALLOWED_AGENT_HOSTS=discovery-api.intern-ai.org.cn
export EDB_AGENT_VERSION=0.167.0
export EDB_REASONING_EFFORT=medium
AGENT=codex
MODEL=gpt-6-astra
```

The runner maps `TOKENPLAN_API_KEY` to Codex's `OPENAI_API_KEY` convention
without printing the secret. An explicit `OPENAI_API_KEY` takes precedence.
Provider documentation:
[Intern InkStone / TokenPlan](https://discovery.intern-ai.org.cn/token-plan/home?tabIndex=3&dockey=02-codex.md).

For another provider, select its config and model ID from the evaluated matrix,
export that provider's credential using its documented Harbor convention, and
set `EDB_ALLOWED_AGENT_HOSTS` to only the required API hostname. Config files
contain endpoints, never credentials.

## 6. Run one case, then all 40

### One case

```bash
SLUG=camele-ivd-et
bash local-validation/phase1-batch/run-agent.sh \
  "$SLUG" base "$AGENT" "$MODEL"
bash local-validation/phase1-batch/run-agent.sh \
  "$SLUG" open "$AGENT" "$MODEL"
```

These are real, potentially paid model calls. Base and Open have separate result
files and Harbor job directories. The Open argument selects the method-neutral
prompt while preserving the input, resources, and Verifier.

### Complete Base or Open evaluation

After the 40-case acceptance gate passes, run one setting sequentially:

```bash
SETTING=base  # Use open for the method-neutral setting.
while IFS= read -r SLUG; do
  bash local-validation/phase1-batch/run-agent.sh \
    "$SLUG" "$SETTING" "$AGENT" "$MODEL"
done < "$EDB_ROOT/reduced-40.txt"
```

This command can incur substantial API cost and run for many hours. If a case
fails, inspect its Harbor logs, fix the infrastructure or provider issue, and
rerun that case explicitly. Do not launch the other setting until you have
checked the first setting's outputs.

Summarize a complete configuration only after all 40 result files exist:

```bash
python3 local-validation/phase1-batch/summarize-results.py \
  --setting "$SETTING" --agent "$AGENT" --model "$MODEL" \
  --results-root "$EDB_RESULT_ROOT" \
  --out "$EDB_HF_ROOT/summaries/$AGENT-$MODEL-$SETTING.json"
```

The summary reports Score (0–100), Delivery, Scientific pass ≥0.4, and Expert
pass ≥0.6 over the fixed 40-task denominator. It refuses incomplete runs and
checks score/reward agreement instead of treating missing results as zeros.

## 7. Read results and diagnose failures

Per-case summaries are named:

```text
$EDB_RESULT_ROOT/<slug>-<base|open>-<agent>-<model>.json
```

Each summary records the prompt SHA-256, Agent, model, Harbor job, score,
reward, evaluator status, exception, CTRF summary, and full evaluator payload.
Raw logs, `reward.txt`, `metrics.json`, and `ctrf.json` remain under:

```text
$EDB_WORK_ROOT/<slug>/jobs/real_agent/<base|open>/<agent>/
```

- `score` and `reward` should agree for a scored submission.
- Delivery means entering scientific scoring; a scientific zero still counts as
  delivered, while an output/infrastructure failure does not.
- Use all 40 tasks as the denominator when comparing configurations.
- Missing telemetry is unavailable, not zero.
- `harbor ...` failures, Docker build failures, missing mounts, and provider
  quota errors are infrastructure issues, not model scientific scores.

For paper results rather than a new local run, see [RESULTS.md](../RESULTS.md).
The website leaderboard is a separate published results snapshot; running these
commands does not update it automatically.
