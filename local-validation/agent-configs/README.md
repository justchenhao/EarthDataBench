# Agent and provider configurations

These examples use official provider endpoints or explicitly identified
third-party providers. Credentials stay in shell environment variables and are
never stored in a config file, image, or job.

## Codex + OpenAI Responses API

```bash
export OPENAI_API_KEY='<your OpenAI API key>'

EDB_AGENT_CONFIG="$EDB_ROOT/local-validation/agent-configs/codex-openai.toml" \
EDB_ALLOWED_AGENT_HOSTS=api.openai.com \
EDB_AGENT_VERSION=0.167.0 \
EDB_REASONING_EFFORT=medium \
  bash local-validation/phase1-batch/run-agent.sh \
  "$SLUG" base codex gpt-6-astra
```

## Intern InkStone / TokenPlan provider

Use TokenPlan when your account is provisioned on the Intern InkStone discovery
platform. `run-agent.sh` maps `TOKENPLAN_API_KEY` to Codex's
`OPENAI_API_KEY` convention without logging the secret; an explicit
`OPENAI_API_KEY` takes precedence.

```bash
export TOKENPLAN_API_KEY='<your TokenPlan API key>'

EDB_AGENT_CONFIG="$EDB_ROOT/local-validation/agent-configs/codex-tokenplan.toml" \
EDB_ALLOWED_AGENT_HOSTS=discovery-api.intern-ai.org.cn \
EDB_AGENT_VERSION=0.167.0 \
EDB_REASONING_EFFORT=medium \
  bash local-validation/phase1-batch/run-agent.sh \
  "$SLUG" base codex gpt-6-astra
```

Provider documentation:
[Intern InkStone / TokenPlan](https://discovery.intern-ai.org.cn/token-plan/home?tabIndex=3&dockey=02-codex.md).

## Evaluated Agent / Harness / Model matrix

[`evaluated-agents.yaml`](evaluated-agents.yaml) lists all **17 configurations**
from the paper: Codex, Claude Code, Open-Science, and EvoScientist across 11
models. Each entry records the harness, display model, model ID, reasoning
effort, result-set count, provider config when available, and provider notes.

The manifest distinguishes ready-to-edit Harbor configs from providers that you
must supply yourself. Open-Science and EvoScientist are external harnesses, not
Harbor built-in agents. Do not substitute an unevaluated model just because an
official provider has a similarly named offering.

`EDB_ALLOWED_AGENT_HOSTS` is required by the local allowlist sidecar. Use a
comma-separated list only when a run legitimately requires additional hosts.
