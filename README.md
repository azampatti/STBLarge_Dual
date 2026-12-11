# Benchmark results: DeepSeek-V4.1-Flash-1017 on one and two GB10 machines

Per-sample output of `scripts/bench_suite.py` (`NAME.json`, `NAME.ids.json`) for the figures quoted in the pull requests
[#3 to #9](https://github.com/joyzhang14-14/STBLarge/pulls) of joyzhang14-14/STBLarge. Measured on 2026-12-09 and 2026-12-10.

**The runs for the README (one machine on `main`, two machines on the rebased series, with exact commits and commands) are in [`readme-2026-12-11/`](readme-2026-12-11/).** Everything below is the earlier set.

**What these runs are not:** they were not made at a published commit. All of them ran on a working tree based on upstream
`6608257`, at the stage the work had reached that day (see the table). They are here so the numbers in the PRs can be
checked. A clean run of all 13 samples at the exact commits of the rebased series will replace them.

The only edit to the files: the `lib` field held an absolute path on my machine and now reads `stbl/libstbl.so`.

## Setup

- Head: NVIDIA DGX Spark (GB10, 128 GB), 4 TB Samsung MZALC4T0HBL1 (PCIe 5.0 x4), holds the checkpoint.
- Worker: ASUS Ascent GX10 (GB10, 128 GB), 1 TB PCIe 4.0 drive; from the usage-split runs on it holds only a skeleton of
  the checkpoint and loads its experts from the head over the link.
- Both: Ubuntu 24.04, kernel `7.0.0-1027-nvidia-64k`, driver 580.196.07, CUDA 13.0.
- Link: one 200G DAC cable (ConnectX-7), two functions a port.
- Model: `deepseek-ai/DeepSeek-V4.1-Flash-1017`, revision `1bae0e1088993b9b82de08f59de5be5a34e42170`.

## Runs

| Directory | Code state (working tree on `6608257`) | Worker | Mean decode, 13 samples |
|---|---|---|---|
| `one-machine/` | load-hang fix only in effect (no worker) | none | 19.65 tok/s |
| `two-machines_split-by-id/` | expert worker | 131 of 384 experts of each layer, chosen by id, from its own drive | 26.45 |
| `two-machines_split-by-usage/` | + network load, usage split | 5,286 experts from the usage list, over the link | 27.63 |
| `two-machines_split-by-usage_head-cache-warmed/` | same, `SUITE_WARM` | same | 28.04 |
| `two-machines_split-prefill_exact/` | the series as submitted (before the rebase onto `fb55efb`), `STBL_PF_FAST=0` | 4,689 experts from the usage list, over the link | 27.66 |
| `two-machines_split-prefill_fast/` | same, `STBL_PF_FAST=2` | same | 28.00 |

The generated tokens (`gen_ids` in `NAME.ids.json`) are identical to `one-machine/` in every two-machine directory except
`two-machines_split-prefill_fast/`, where the fast prefill is not bit-exact by design.

## Commands

`MODEL` is the checkpoint's snapshot directory; `WORKER` the worker's address on the link, `HEAD1` / `HEAD2` the head's
two addresses on it. Every sample is a new process (cold start).

One machine, for each sample `NAME`:

```bash
SUITE_CTX=262144 STBL_CACHE_RESERVE_GIB=8 \
  .venv/bin/python scripts/bench_suite.py run OUT/one-machine NAME --model MODEL --lib $PWD/stbl/libstbl.so
```

Worker (on the worker machine), split by id from its own drive:

```bash
.venv/bin/python scripts/cluster/worker.py MODEL stbl/libstbl.so WORKER 18700
```

Worker, experts over the link from a usage list (the head runs `expertd MODEL HEAD1:18800 HEAD2:18800`):

```bash
WORKER_NET=HEAD1:18800,HEAD2:18800 WORKER_KEYS=worker_keys.json STBL_CACHE_HEADROOM_GIB=20 \
  .venv/bin/python scripts/cluster/worker.py WORKER_MODEL_DIR stbl/libstbl.so WORKER 18700
```

Two machines (on the head), for each sample; add `SUITE_WARM=head_warm.json` for the warmed column, and
`STBL_PF_FAST=0` or `STBL_PF_FAST=2` for the split-prefill directories:

```bash
SUITE_CTX=262144 STBL_CACHE_RESERVE_GIB=8 STBL_CLUSTER_WORKER=WORKER:18700 \
  .venv/bin/python scripts/bench_suite.py run OUT/DIR NAME --model MODEL --lib $PWD/stbl/libstbl.so
```

Samples: `c-hashtable py-lru bfcl-simple_python_0 bfcl-parallel_0 bfcl-multiple_0 tau-airline-113 chat lbv2-66fcf2f2
lbv2-66f39aa7 lbw-en-98 lbw-zh-95 zh-essay en-story`.

`worker_keys.json` and `head_warm.json` came from `scripts/cluster/split.py` on the usage of 7 of the samples
(c-hashtable, bfcl-simple_python_0, bfcl-multiple_0, chat, lbv2-66f39aa7, lbw-zh-95, en-story), recorded with
`STBL_USAGE_FILE`.
