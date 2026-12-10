# STBLarge_Dual

This is the dual-DGX-Spark implementation of **[STBLarge](https://github.com/joyzhang14-14/STBLarge)**, the SSD-streaming inference engine by [joyzhang14-14](https://github.com/joyzhang14-14). It is a fork: the engine, its design and its documentation are the original author's. For what STBLarge is, how to install it and how to run it on one machine, read the [original repository](https://github.com/joyzhang14-14/STBLarge).

What this fork adds is running one model across **two machines joined by a 200 Gb/s link**: a head that holds the checkpoint and runs the model, and a worker that computes part of each layer's routed experts and part of the prefill.

## Where the code is

The `main` branch here follows upstream. The dual-machine work is on the branch [`pr/07-split-prefill`](https://github.com/azampatti/STBLarge_Dual/tree/pr/07-split-prefill), and is being proposed upstream as these pull requests:

| PR | Change |
|---|---|
| [#3](https://github.com/joyzhang14-14/STBLarge/pull/3) | Fix: model load hangs on the 64 KiB page kernel |
| [#4](https://github.com/joyzhang14-14/STBLarge/pull/4) | Optional fast dense prefill (`STBL_PF_FAST`) |
| [#5](https://github.com/joyzhang14-14/STBLarge/pull/5) | Expert worker: a second machine computes part of each layer's routed experts |
| [#6](https://github.com/joyzhang14-14/STBLarge/pull/6) | The worker's experts loaded from the head's drive over RDMA |
| [#7](https://github.com/joyzhang14-14/STBLarge/pull/7) | Usage recording and a usage-based split of the experts |
| [#8](https://github.com/joyzhang14-14/STBLarge/pull/8) | Launcher for a two-machine setup |
| [#9](https://github.com/joyzhang14-14/STBLarge/pull/9) | Prefill split between the two machines |

The write-up of each change, with measurements and limits, is in [`docs/cluster/`](https://github.com/azampatti/STBLarge_Dual/tree/pr/07-split-prefill/docs/cluster) on that branch.

## Results so far

DeepSeek-V4.1-Flash-1017 (510 GB checkpoint), context 262,144, a DGX Spark as head and an ASUS Ascent GX10 as worker:

| | One machine | Two machines |
|---|---|---|
| Decode, mean of 13 benchmark samples | 19.65 tok/s | 27.66 tok/s, generated tokens identical |
| Prefill of a 15,834-token prompt, exact mode | 62.8 s (252 tok/s) | 42.4 s (374 tok/s), logits bitwise equal |
| Prefill of the same prompt, fast mode (not bit-exact) | 43.1 s (368 tok/s) | about 30.5 s (about 520 tok/s) |

Only this model on this pair of machines has been tested.

## License

[GNU Affero General Public License v3.0](LICENSE), as the original.
