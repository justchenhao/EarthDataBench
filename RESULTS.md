# EarthDataBench evaluation results

## Paper Base results

The paper reports **40 Base tasks, 11 models, 17 model–harness configurations, 25 result
sets, and 1,000 task outcomes**. Four configurations were evaluated three times; the other
configurations were evaluated once.

These are the paper's results on the **original task versions with the original paper
evaluators**. They provide the benchmark's scientific reference point, but they are not a
new leaderboard produced by the current reduced-40 Harbor verifier. In particular, the
reduced Cloud, AOD, and LST tasks have deliberately different task identities.

### Overall performance

| Harness | Model | Runs | Score (0–100) | Delivery (%) | Sci. cons. ≥0.4 (%) | Expert ≥0.6 (%) | Beyond >0.6 (%) |
|---|---|---:|---:|---:|---:|---:|---:|
| Codex | GPT-6-Astra | 3 | 35.5 | 94.2 | 69.2 | 15.8 | 0.8 |
| Codex | GPT-6-Luna | 1 | 27.0 | 80.0 | 47.5 | 10.0 | 0.0 |
| Codex | GPT-5.6-Sol | 1 | 28.5 | 85.0 | 45.0 | 12.5 | 0.0 |
| Codex | GLM-5.3 | 3 | 34.2 | 91.7 | 61.7 | 19.2 | 0.0 |
| Codex | GLM-5.3-Flash | 1 | 29.0 | 85.0 | 52.5 | 12.5 | 0.0 |
| Codex | GLM-5-Turbo | 1 | 28.0 | 82.5 | 50.0 | 15.0 | 0.0 |
| Codex | DeepSeek-V4.1-Flash | 1 | 35.5 | 90.0 | 65.0 | 25.0 | 0.0 |
| Codex | DeepSeek-V4-Flash | 1 | 31.5 | 85.0 | 57.5 | 15.0 | 0.0 |
| Codex | Qwen3.8-27B | 1 | 24.5 | 72.5 | 45.0 | 10.0 | 0.0 |
| Codex | Kimi K3.1 Pro | 3 | 35.5 | 95.0 | 70.0 | 15.8 | 0.8 |
| Codex | Kimi K2.6 | 1 | 24.5 | 72.5 | 45.0 | 10.0 | 0.0 |
| Claude Code | GLM-5.3 | 3 | 32.8 | 85.0 | 65.0 | 15.8 | 2.5 |
| Claude Code | GLM-5.3-Flash | 1 | 30.5 | 80.0 | 55.0 | 17.5 | 2.5 |
| Claude Code | DeepSeek-V4.1-Flash | 1 | 33.0 | 82.5 | 67.5 | 17.5 | 0.0 |
| Claude Code | Kimi K3.1 Pro | 1 | 33.5 | 95.0 | 65.0 | 12.5 | 0.0 |
| Open-Science | GLM-5.3 | 1 | 15.0 | 62.5 | 32.5 | 2.5 | 0.0 |
| EvoScientist | GLM-5.3 | 1 | 29.5 | 80.0 | 55.0 | 15.0 | 2.5 |
| **Pooled: 17 configurations, 25 result sets** | | **25** | **31.4** | **86.0** | **59.2** | **15.0** | **0.7** |

### Metric definitions

- **Score** is the mean of per-task scores over all 40 tasks, multiplied by 100.
- Delivery failures remain zero in Score; a scientifically evaluated zero still counts as
  delivered.
- **Delivery**, scientific-consistency, expert, and beyond-expert rates all use the full
  40-task denominator.
- The pooled row weights all 25 result sets equally. It is not an unweighted mean of the 17
  configuration means.

For the four configurations with three runs, the Score standard deviations range from
**0.29 to 1.15 points**. These repeated runs describe observed variability, not a fully
independent uncertainty estimate.

### Per-task aggregates

[`results/paper_base_per_task.csv`](results/paper_base_per_task.csv) contains all 40 original
paper cases, aggregated over their 25 outcomes. It includes Score, Delivery, the three
threshold rates, the corresponding Harbor task, and a task-identity flag.

The following rows are explicitly marked because their reduced Harbor tasks are not the
original full task contracts:

| Original paper case | Reduced Harbor task | Change |
|---|---|---|
| `atmosphere/global_monthly_cloud_fraction` | `atmosphere/global-monthly-cloud-fraction` | Global product → fixed regional product |
| `atmosphere/global_station_daily_vis_aod` | `atmosphere/global-station-daily-vis-aod` | 399 stations → 32 stations with a complete daily axis |
| `land/id68_all_weather_lst_multisite_v03` | `land/id68-all-weather-lst-multisite-cal8` | Full LST contract → eight-product cal8 contract |

The CSV's pooled values were recomputed from the 1,000-row paper evidence table and match
the pooled paper row above.

## Harbor release validation

Separate from the paper's historical results, the reduced-40 Harbor snapshot passed:

- **40/40** deterministic author-product normalization and replay at `score = reward = 0.6`;
- byte-identical raw metrics on repeated T1/T4 evaluation;
- **40/40** nop evaluation at `score = reward = 0`.

These are calibration and negative-control checks, not model performance results.

Limited real-agent Harbor smoke trials also exist for CAMELE, REA, Europe Fuel, and Sea-ice
Age. They are intentionally not merged into the paper table above because their verifier,
task revisions, and run counts differ. A future Harbor leaderboard should identify the Git
revision, both HF dataset revisions, model, harness, prompt setting, and number of runs for
every reported result.
