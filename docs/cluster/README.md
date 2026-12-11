# Cluster support: what it changes

Work done on two DGX Spark class machines (GB10, 128 GB unified memory each) joined by one 200 Gb/s ConnectX-7 cable,
starting from STBLarge commit `6608257` (2026-12-08). One document per fix or feature:

| # | Document | Kind | State |
|---|---|---|---|
| 2 | [Expert worker: a second machine computes part of each layer's routed experts](02-expert-worker.md) | Feature | Done, measured |
| 3 | [Filling a worker's expert cache over RDMA](03-network-expert-load.md) | Feature | Done, measured |
| 4 | [Usage recording and a usage-based split](04-usage-split.md) | Feature | Done, measured |
| 5 | [Launcher, benchmark switches and helper tools](05-tools.md) | Tooling | Done |
| 6 | [Fast dense prefill (`STBL_PF_FAST`)](06-fast-dense-prefill.md) | Feature | Done, measured; no quality evaluation yet |
| 7 | [Prefill split between the head and the worker](07-split-prefill.md) | Feature | Done, measured; bitwise equal to one machine in both modes |
| 9 | [What limits prefill speed on two machines](09-prefill-limits.md) | Measurements | 13 samples in four configurations, the I/O and GPU-work limits, what was tried |

Every figure in these documents was measured on 2026-12-09 and 2026-12-10 on the setup described in each, with
DeepSeek-V4.1-Flash-1017 at the pinned revision `1bae0e1`. Nothing here was tested on Hy4-flash, GLM-5.3-Flash or
Qwen3.8-Flash-Next; where the code is written for DeepSeek's expert layout only, the document says so.

## Test setup

- **Head:** NVIDIA DGX Spark, 4 TB Samsung MZALC4T0HBL1 (PCIe 5.0 x4), holds the full checkpoint.
- **Worker:** ASUS Ascent GX10 (same GB10 system), 1 TB PCIe 4.0 drive.
- **Both:** Ubuntu 24.04.5, DGX OS 7.6.0, kernel `7.0.0-1027-nvidia-64k` (64 KiB pages), GPU driver 580.196.07,
  CUDA toolkit 13.0 (on the worker only; the head has the driver's `libcuda` and no toolkit).
- **Link:** one 200G DAC cable, two functions a port. Raw RDMA write latency 2.9 us at 4 KiB, 8.7 us at 64 KiB, 26 us at
  256 KiB, 82 us at 1 MiB (`ib_write_lat`); 109 Gb/s on one function, 196 Gb/s with both (`ib_write_bw`).

## Headline result

Thirteen samples of `scripts/bench_suite.py`, context 262,144, `STBL_CACHE_RESERVE_GIB=8`, cold start a sample, draft
head and every prefetching mechanism on. Generation speed in tokens/s:

| | One machine | Two, split by id | Two, split by usage | Two, usage split, head cache warmed |
|---|---|---|---|---|
| Mean of 13 | 19.65 | 26.45 | 27.63 | 28.04 |

The generated tokens are identical in all four columns on all 13 samples (20,496 tokens in all).

Prefill of a 15,834-token prompt (lbv2-66f39aa7), same settings:

| | One machine, exact | One machine, fast | Two machines, exact | Two machines, fast |
|---|---|---|---|---|
| Seconds (tokens/s) | 62.8 (252) | 43.1 (368) | 42.4 (374) | 30.4 to 30.9 (512 to 521) |

Two machines in exact mode give logits bitwise equal to one machine in exact mode, and the same generated tokens on all
13 samples; two machines in fast mode give logits bitwise equal to one machine in fast mode (documents 6 and 7). What
limits the figure, for short prompts the drive and for long ones the total GPU work, is in document 9.
