# 1. Model load hangs in `cudaMemcpy` from a file mapping

## Symptom

`stbl_open` sometimes never returns. One thread spins at 100% CPU, the process reads nothing more from the drive, and its
memory stays where it was (about 1.9 GB resident, 1.6 GB on the GPU). The log stops after the recipe's default-switch lines,
before `expert cache N slots`. It is not a slow load: one instance was left for 15 minutes without progress.

It is intermittent. Over the day, on the head machine:

| Build | Loads tried | Hung |
|---|---|---|
| Upstream `6608257` | 6 (a loop of load-only runs) | 5 |
| Upstream, during benchmark runs | about 20 | about half; the usual pattern was two hangs, then a load that worked |
| With the bounce | 4 in the same loop, then about 80 benchmark and server loads over the next 7 hours | 0 |

A killed and restarted load can hang again; nothing about the files was wrong (all 48 shards present, sizes as the Hub
lists them, and a load that works gives the anchored output).

## Where it hangs

A debugger attached as the parent (`gdb -batch -ex run`, then `SIGUSR1` to the process) gave this stack for the spinning
thread, the same in every hang examined:

```
#0-#11  ?? ()  libcuda.so.1
#12     cuMemcpyHtoD_v2 ()            libcuda.so.1
#15     cudaMemcpy ()
#16     upload(StDir const&, StTensor const&)      core/engine_upload.cu
#17     load_linear(StDir const&, std::string const&)
#18     ds_weights(stbl_model*, CkptMeta const&)
#19     load(stbl_model*, char const*, int, int)
#20     stbl_open ()
```

So the driver's host-to-device copy does not return when its source is the checkpoint's `mmap`ed shard (`f.data(t)`).

## Cause

Not established. What is known:

- The source of the copy is a read-only file mapping; the destination is a fresh `cudaMalloc`.
- The machine runs the 64 KiB page kernel (`7.0.0-1027-nvidia-64k`). Issue #1 reports the same stack on another DGX Spark
  with a 64 KiB page kernel, and the maintainer's machine, on a 4 KiB page kernel with the same driver family, does not
  hang; the issue also links a note that CUDA hangs when copying from a file-backed mapping to the GPU on that kernel.
  This work did not test another page size, so the page size is the likely cause, not one established here.
- The first two hangs came right after 200 GB had been written to the same file system, which suggested page-cache
  writeback; later hangs came with no writes at all, so that is not it.
- Driver 580.196.07 here.

## Fix

`upload()` copies the tensor through an ordinary heap buffer in 64 MiB pieces and gives `cudaMemcpy` that buffer, never
the mapping:

```cpp
static const bool bounce = [] { const char *e = getenv("STBL_UPLOAD_BOUNCE"); return !e || !e[0] || atoi(e); }();
if (bounce) {
    const size_t step = 64u << 20;
    std::vector<uint8_t> buf(std::min<size_t>(step, t.nbytes));
    const uint8_t *src = f.data(t);
    for (size_t at = 0; at < t.nbytes; at += step) {
        const size_t nb = std::min(step, (size_t)t.nbytes - at);
        memcpy(buf.data(), src + at, nb);
        CK(cudaMemcpy((uint8_t *)d + at, buf.data(), nb, cudaMemcpyHostToDevice));
    }
    return d;
}
```

- **Switch:** `STBL_UPLOAD_BOUNCE` (default 1; `0` restores the direct copy).
- **File:** `stbl/core/engine_upload.cu`, function `upload`.
- **Cost:** none measured. Loads took 2.4 to 2.5 s with the bounce in the load-only loop, against 3.8 s for the one
  direct-copy load that worked in the same loop.
- **Output:** unchanged (the same bytes reach the device).

## What it does not cover

`upload()` is the only call changed. The engine has 16 other `cudaMemcpy(..., cudaMemcpyHostToDevice)` call sites in
`core/` and the DeepSeek recipe. None of them hung in these runs, and most copy from heap or pinned buffers, but they were
not audited one by one. The other models' load paths were not run.

## How to reproduce

`scripts/cluster/loadloop.sh LIB MODEL_DIR N` opens the model N times with a small expert cache and
reports each load's time, or `STUCK` after 60 s:

```
STBL_UPLOAD_BOUNCE=0 scripts/cluster/loadloop.sh stbl/libstbl.so MODEL_DIR 6     # 5 of 6 stuck on the test machine
STBL_UPLOAD_BOUNCE=1 scripts/cluster/loadloop.sh stbl/libstbl.so MODEL_DIR 6     # 0 stuck
```
