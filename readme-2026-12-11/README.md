# README runs, 2026-12-11: one machine on `main` against two machines on the rebased series

DeepSeek-V4.1-Flash-1017 (revision `1bae0e1088993b9b82de08f59de5be5a34e42170`), the 13 samples of `scripts/bench_suite.py`,
a new process for every sample (cold start), context 262,144, `STBL_CACHE_RESERVE_GIB=8`, `STBL_PF_FAST` not set (the exact
prefill) in both runs.

| | One machine | Two machines |
|---|---|---|
| Engine | upstream `main` at `4b4842fb65ae396cd027c388460a9a9066974789` | PR series at `6249825` (branch `pr/07-split-prefill` before its last commit, which only adds input checks) |
| Decode, mean of the 13 samples | **19.70 tok/s** | **27.52 tok/s** |
| Prefill, lbv2-66f39aa7 (15,834 tokens), in the suite | **62.8 s** (252 tok/s) | **42.6 s** (372 tok/s) |
| The same prefill alone (`pfgate.py`) | 62.89 s | 43.28 s; last-position logits bitwise equal to one machine's |
| Generated tokens | | identical to the one-machine run on all 13 samples (17,056 tokens) |

Per sample (decode tok/s; prefill seconds for the first turn, all turns for tau-airline-113):

| Sample | Prompt tokens | Decode: one | two | Prefill s: one | two |
|---|---|---|---|---|---|
| c-hashtable | 37 | 28.20 | 41.80 | 5.2 | 3.3 |
| py-lru | 31 | 23.99 | 36.54 | 4.6 | 3.0 |
| bfcl-simple_python_0 | 365 | 21.12 | 27.73 | 15.4 | 15.4 |
| bfcl-parallel_0 | 357 | 19.81 | 28.15 | 15.9 | 15.9 |
| bfcl-multiple_0 | 685 | 19.66 | 31.28 | 18.9 | 13.2 |
| tau-airline-113 | 5,267 | 19.46 | 28.83 | 63.3 | 47.9 |
| chat | 28 | 19.40 | 24.07 | 4.1 | 2.5 |
| lbv2-66fcf2f2 | 22,435 | 18.66 | 26.59 | 91.3 | 62.1 |
| lbv2-66f39aa7 | 15,834 | 17.73 | 25.94 | 62.8 | 42.6 |
| lbw-en-98 | 15 | 17.15 | 23.43 | 3.1 | 2.1 |
| lbw-zh-95 | 40 | 17.23 | 21.46 | 5.0 | 3.1 |
| zh-essay | 24 | 17.10 | 21.01 | 4.0 | 2.5 |
| en-story | 29 | 16.57 | 20.90 | 4.4 | 2.9 |

## Setup

- Head: NVIDIA DGX Spark (GB10, 128 GB), 4 TB Samsung MZALC4T0HBL1 (PCIe 5.0 x4), holds the checkpoint.
- Worker: ASUS Ascent GX10 (GB10, 128 GB). It holds a skeleton of the checkpoint (`scripts/cluster/make_skeleton.py`) and
  loads its experts from the head's drive over the link at start: 4,681 of the 15,360 routed experts (82.0 GiB), chosen by
  recorded usage (`worker_keys.json`, from `scripts/cluster/split.py` on the usage of 7 of the 13 samples: c-hashtable,
  bfcl-simple_python_0, bfcl-multiple_0, chat, lbv2-66f39aa7, lbw-zh-95, en-story).
- Both: Ubuntu 24.04, kernel `7.0.0-1027-nvidia-64k` (64 KiB pages), driver 580.196.07, CUDA 13.0.
- Link: one 200G DAC cable (ConnectX-7), two functions a port.
- Both libraries built with `make -C stbl` (one machine: on the head, from `main`; two machines: the series' commit, the
  same binary on both machines).

## Two things that are not plain `main`

- **The context.** `main`'s `bench_suite.py` sizes the context to each sample. Both runs here use a fixed 262,144 (what a
  served two-machine setup runs at), through the series' `SUITE_CTX` switch. So the one-machine run is `main`'s library
  driven by the series' `scripts/bench_suite.py`, which differs from `main`'s only by the `SUITE_CTX` and `SUITE_WARM`
  switches. If you would rather have the one-machine column with `main`'s own script and context, say so and I will run it.
- **The split's source.** The usage the split was built from was recorded on an earlier build (2026-12-09); the list was
  not rebuilt for this run.

## Commands

`MODEL` is the checkpoint's snapshot directory, `WORKER` the worker's address on the link, `HEAD1` / `HEAD2` the head's two
addresses on it.

One machine (in a checkout of `main`, with the series' `bench_suite.py` beside its own as `bench_suite_series.py`), for each
sample `NAME`:

```bash
SUITE_CTX=262144 STBL_CACHE_RESERVE_GIB=8 \
  python scripts/bench_suite_series.py run OUT/one-machine NAME --model MODEL --lib $PWD/stbl/libstbl.so
```

Two machines. On the head, the file server:

```bash
scripts/cluster/expertd MODEL HEAD1:18800 HEAD2:18800
```

On the worker:

```bash
WORKER_NET=HEAD1:18800,HEAD2:18800 WORKER_KEYS=worker_keys.json STBL_CACHE_HEADROOM_GIB=20 \
  python scripts/cluster/worker.py WORKER_MODEL_DIR stbl/libstbl.so WORKER 18700
```

On the head, for each sample:

```bash
SUITE_CTX=262144 STBL_CACHE_RESERVE_GIB=8 STBL_CLUSTER_WORKER=WORKER:18700 \
  python scripts/bench_suite.py run OUT/two-machines NAME --model MODEL --lib $PWD/stbl/libstbl.so
```

The prefill alone (last position's logits saved, then compared):

```bash
python scripts/cluster/pfgate.py run lbv2-66f39aa7 one.npy --lib MAIN_CHECKOUT/stbl/libstbl.so
STBL_CLUSTER_WORKER=WORKER:18700 python scripts/cluster/pfgate.py run lbv2-66f39aa7 two.npy
python scripts/cluster/pfgate.py cmp one.npy two.npy      # bitwise equal: yes
```

Samples: `c-hashtable py-lru bfcl-simple_python_0 bfcl-parallel_0 bfcl-multiple_0 tau-airline-113 chat lbv2-66fcf2f2
lbv2-66f39aa7 lbw-en-98 lbw-zh-95 zh-essay en-story`.

The only edit to the result files: the `lib` field held an absolute path on my machine and now reads `stbl/libstbl.so`.
