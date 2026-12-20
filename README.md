<div align="center">

<h1>
  <img src="assets/logo.svg" alt="" width="42" valign="middle" />
  &nbsp;&nbsp;EarthDataBench
</h1>

*Benchmarking LLM Agents for Long-Horizon Scientific Data Production*

[![Website](https://img.shields.io/badge/website-EarthDataBench-111111?style=for-the-badge&logo=googlechrome&logoColor=white)](https://justchenhao.github.io/EarthDataBench-website/)
[![arXiv](https://img.shields.io/badge/arXiv-2612.29183-B31B1B?style=for-the-badge&logo=arxiv&logoColor=white)](https://arxiv.org/abs/2612.29183)
[![ICLR 2027](https://img.shields.io/badge/ICLR-2027%20%2F%20OpenReview-4D5691?style=for-the-badge)](https://openreview.net/forum?id=9phg9cFsPx)
[![Hugging Face](https://img.shields.io/badge/Hugging%20Face-Public%20A-FF9D00?style=for-the-badge&logo=huggingface&logoColor=white)](https://huggingface.co/datasets/justchenhao/EarthDataBench_pub)
[![License](https://img.shields.io/badge/software-Apache--2.0-D22128?style=for-the-badge&logo=apache&logoColor=white)](LICENSE)

<br/>

<a href="assets/overview.png"><img src="assets/overview.png" alt="EarthDataBench seven scientific domains and the workflow from raw data to independent validation" width="100%" /></a>

</div>

---

EarthDataBench evaluates whether LLM agents can transform heterogeneous Earth
data into **research-quality scientific products**. It contains **40 executable,
paper-derived tasks** spanning seven Earth-science domains. Agents must complete
long-horizon data-processing workflows, deliver reproducible artifacts, and pass
task-specific scientific evaluation—not merely answer questions.

<table align="center">
  <tr>
    <td align="center" width="25%"><b>40 Tasks</b><br/><sub>Executable workflows<br/>derived from publications</sub></td>
    <td align="center" width="25%"><b>7 Domains</b><br/><sub>From atmosphere<br/>to solid Earth</sub></td>
    <td align="center" width="25%"><b>Base + Open</b><br/><sub>Method-guided and<br/>method-neutral settings</sub></td>
    <td align="center" width="25%"><b>Scientific Quality</b><br/><sub>Expert references<br/>+ independent observations</sub></td>
  </tr>
</table>

This repository is the **clean, user-facing Harbor snapshot**: task instructions,
Docker-based agent and verifier environments, frozen evaluators, and calibration
fixtures. Scientific payloads are distributed separately through Hugging Face.

**Resources:** [Website](https://justchenhao.github.io/EarthDataBench-website/) ·
[Leaderboard](https://justchenhao.github.io/EarthDataBench-website/#/leaderboard) ·
[Documentation](https://justchenhao.github.io/EarthDataBench-website/#/docs/getting-started) ·
[Paper](https://arxiv.org/abs/2612.29183)

## Task settings and scoring

- **Base** provides the production-method description from the research workflow.
- **Open** is method-neutral: it specifies the scientific inputs, output contract, and
  quality requirements without prescribing a model family or implementation route.
- Both settings use the same Public A input and frozen verifier.
- **`reward = score`**, preserving the task's `0.0–1.0` scientific staircase.
- The normalized author product calibrates at **0.6**; an empty submission scores **0**.
  Scores of 0.8/1.0 require exceeding the author on private generalization evidence.

Author calibration is not an independent scientific oracle, and a small set of smoke trials
is not a full leaderboard. See [RESULTS.md](RESULTS.md) for the paper results and their
relationship to this Harbor release.

## Benchmark leaderboard

The selected Base leaderboard below follows the paper's main table and covers four leading
models across their available Codex, Claude Code, Open-Science, and EvoScientist
configurations.

| Harness | Model | Score (0–100) | Delivery (%) | Sci. cons. ≥0.4 (%) | Expert ≥0.6 (%) | Beyond >0.6 (%) |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| Codex | GPT-6-Astra | 35.5 | 94.2 | 69.2 | 15.8 | 0.8 |
| Codex | Kimi K3.1 Pro | 35.5 | 95.0 | 70.0 | 15.8 | 0.8 |
| Codex | DeepSeek-V4.1-Flash | 35.5 | 90.0 | 65.0 | 25.0 | 0.0 |
| Codex | GLM-5.3 | 34.2 | 91.7 | 61.7 | 19.2 | 0.0 |
| Claude Code | Kimi K3.1 Pro | 33.5 | 95.0 | 65.0 | 12.5 | 0.0 |
| Claude Code | DeepSeek-V4.1-Flash | 33.0 | 82.5 | 67.5 | 17.5 | 0.0 |
| Claude Code | GLM-5.3 | 32.8 | 85.0 | 65.0 | 15.8 | 2.5 |
| EvoScientist | GLM-5.3 | 29.5 | 80.0 | 55.0 | 15.0 | 2.5 |
| Open-Science | GLM-5.3 | 15.0 | 62.5 | 32.5 | 2.5 | 0.0 |

These are the paper's historical results on the original task versions and evaluators, not
scores from a new reduced-40 Harbor leaderboard. See [RESULTS.md](RESULTS.md) for all 17
configurations, metric definitions, and per-task aggregates.

## Repository layout

```text
tasks/<domain>/<case>/
├── instruction.md              # Base prompt
├── variants/                   # Method-neutral Open instruction
├── task.toml                   # Harbor resources, timeouts, and metadata
├── environment/
│   ├── Dockerfile
│   └── data.sha256             # Public A file-level hashes
├── tests/                      # Verifier entrypoints and adapters
└── solution/
    ├── solve.sh                # Author-calibration entrypoint
    └── replay.json             # Replay archive manifest

reduced-40.txt                  # The 40 task slugs in this release
docs/REDUCED40_GUIDE.md         # Complete fresh-clone and 40-case workflow
ci_checks/                      # Self-contained task and verifier checks
local-validation/
├── phase1-batch/               # Mount, acceptance, Agent, and summary tools
└── agent-configs/              # Evaluated providers; no stored credentials
```

The snapshot contains no generated scientific datasets, private reference products, or
case-conversion machinery.

## Data and access

| Hugging Face dataset | Purpose | Access |
|---|---|---|
| [`justchenhao/EarthDataBench_pub`](https://huggingface.co/datasets/justchenhao/EarthDataBench_pub) | Public A production inputs and SHA-256 manifests | Public |
| [`justchenhao/EarthDataBench`](https://huggingface.co/datasets/justchenhao/EarthDataBench) | Private B/C, verifier reference/support, expert products, and author replay | Access-controlled |

A Public-A-only run can execute the agent and produce a submission with verification
disabled. A scored run requires authorized access to the private verifier payload. HF
credentials must remain on the host and must never be placed in agent images, task TOML,
Dockerfiles, or agent job configuration.

## Quick Start

The complete [reduced-40 guide](docs/REDUCED40_GUIDE.md) covers batch download,
all-task acceptance, Base/Open evaluation, and troubleshooting. The Quickstart
below validates one portable case before you spend model API credits.

### 1. Install and clone

You need Git, Python 3.12, Docker, and [uv](https://docs.astral.sh/uv/). Access
to the private B/C dataset is required while it remains restricted.

```bash
git clone https://github.com/justchenhao/EarthDataBench.git
cd EarthDataBench

uv tool install 'harbor==0.24.0'
uv tool install 'huggingface_hub==2.4.0'
docker pull python:3.12-slim-bookworm
docker info >/dev/null
hf auth login
```

Keep credentials on the host. Never place them in task TOML, Dockerfiles, agent
images, or agent job configuration.

### 2. Download one pinned case

Run from the repository root. Keep data and generated jobs outside the Git tree.

```bash
export EDB_ROOT="$PWD"
export EDB_HF_ROOT="${EDB_HF_ROOT:-$HOME/.cache/earthdatabench}"
export EDB_PUBLIC_ROOT="$EDB_HF_ROOT/public"
export EDB_PRIVATE_ROOT="$EDB_HF_ROOT/private"
export EDB_WORK_ROOT="$EDB_HF_ROOT/work"
export EDB_RESULT_ROOT="$EDB_HF_ROOT/results"
export EDB_PUBLIC_REV=fe2d94ec10e920210672e7a8f1986a54c64e27b0
export EDB_PRIVATE_REV=c1e299d4fe1239e5824d51c91ace5a6868fc0f61

DOMAIN=hydrology
SLUG=camele-ivd-et

hf download justchenhao/EarthDataBench_pub \
  --repo-type dataset --revision "$EDB_PUBLIC_REV" \
  --include "pub/$DOMAIN/$SLUG/*" --local-dir "$EDB_PUBLIC_ROOT"

hf download justchenhao/EarthDataBench \
  --repo-type dataset --revision "$EDB_PRIVATE_REV" \
  --include "priv/$DOMAIN/$SLUG/*" --local-dir "$EDB_PRIVATE_ROOT"
```

The public revision supports anonymous download. The private revision requires
an account with access to `justchenhao/EarthDataBench`.

### 3. Validate the installation before using an agent

```bash
python3 local-validation/phase1-batch/validate-reduced40.py \
  --setting base --cases "$SLUG" --out "$EDB_HF_ROOT/acceptance/$SLUG-base"
```

This runs 22 static checks, two independent author-replay evaluations, and a
nop evaluation in separate Agent/Verifier environments. It verifies Public A
hashes, expects author scores of `0.6` with byte-identical metrics, and expects
nop to score `0`. It does not call a paid model or produce a leaderboard result.

### 4. Run your first Base and Open agent trials

The example uses Codex with the official OpenAI Responses API. Use your own
credential; providers may charge for these runs.

```bash
export OPENAI_API_KEY='<your OpenAI API key>'
export EDB_AGENT_CONFIG="$EDB_ROOT/local-validation/agent-configs/codex-openai.toml"
export EDB_ALLOWED_AGENT_HOSTS=api.openai.com
export EDB_AGENT_VERSION=0.167.0
export EDB_REASONING_EFFORT=medium

bash local-validation/phase1-batch/run-agent.sh \
  "$SLUG" base codex gpt-6-astra

# Method-neutral prompt; the input and verifier remain unchanged.
bash local-validation/phase1-batch/run-agent.sh \
  "$SLUG" open codex gpt-6-astra
```

Results are written under `$EDB_RESULT_ROOT`; Harbor logs and verifier artifacts
are under `$EDB_WORK_ROOT/$SLUG/jobs/`. For all 40 tasks, other evaluated
providers, and the complete acceptance workflow, continue to the
[reduced-40 guide](docs/REDUCED40_GUIDE.md).

## Results and citation

See [RESULTS.md](RESULTS.md) for the paper's benchmark results, evaluation scope,
and the separate Harbor calibration evidence. If you use EarthDataBench in
published work, please cite the ICLR 2027 paper
([OpenReview](https://openreview.net/forum?id=9phg9cFsPx),
[arXiv](https://arxiv.org/abs/2612.29183)):

```bibtex
@inproceedings{chen2027earthdatabench,
  title     = {{EarthDataBench}: Benchmarking {LLM} Agents for Long-Horizon Scientific Data Production},
  author    = {Chen, Hao and Jiang, Zhe and Zhu, Jun and Liu, Feng and Ling, Fenghua and Zhuang, Peiqin and Li, Haobo and Gu, Xinyu and Bai, Lei},
  booktitle = {International Conference on Learning Representations},
  year      = {2027},
  url       = {https://openreview.net/forum?id=9phg9cFsPx}
}
```

## License

Repository code is Apache-2.0 licensed. Scientific datasets retain their original licenses;
see [THIRD_PARTY_LICENSES.md](THIRD_PARTY_LICENSES.md) and each dataset's provenance.
