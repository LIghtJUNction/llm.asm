<div align="center">

# llm.asm

**Assembly experiments in CPU inference, model training, and bare-metal AI.**

The core x86-64 programs use NASM and run without libc.

[Quick Start](#quick-start) · [Projects](#projects) · [Benchmarks](#benchmarks) · [Proof](#proof) · [Ecosystem](#ecosystem) · [Contributing](#contributing) · [MIT License](LICENSE)

</div>

---

## Quick Start

On Linux x86-64, install Python 3.9 or later, NASM, and GNU binutils. To run the test suite, also install NumPy and use a CPU with AVX2, FMA, and F16C.

### Get ASMR

This checkout needs an ASMR build that supports `[build] script` in the manifest. The released ASMR 0.7.2 lacks this support. Once a compatible release is available, choose any of the following methods. [ASMR installation guide](https://github.com/asmrsh/asmr#install)

| Method | Command |
|---|---|
| npm via npx | `npx --yes asmrsh --version` |
| Cargo | `cargo install asmrsh` |
| uv | `uv tool install asmrsh` |
| Arch Linux AUR | `yay -S asmr-bin` for the prebuilt package or `yay -S asmr-git` to build from source. Both also work with `paru`. |
| Online installer | `curl -fsSL https://asmrsh.github.io/asmr-index/install.sh \| sh` |

### Build and test llm.asm

```sh
git clone https://github.com/alesha-pro/llm.asm.git && cd llm.asm
```

While the build hook is pending release, bootstrap the pinned ASMR source
using Git, GNU binutils, Bash, `curl`, `tar`, and Python 3. CI uses the same
bootstrap script.

```sh
./scripts/bootstrap_asmr.sh
export PATH="$PWD/.asmr/toolchain/build:$PATH"
asmr sync
asmr build
asmr test
```

With a compatible npm release, `npx --yes asmrsh` can run the same commands.

`asmr build` builds the Linux inference engine, Qwen3 and Qwen3.5 kernels, trainer, Zero-App OS kernel, and math test. `asmr test` checks math, quantized kernels, model loading, and trainer behavior using synthetic fixtures. The suite runs without model downloads, QEMU, or KVM.

| Build command | Output |
|---|---|
| `asmr build inference` | `build/asm-llm` |
| `asmr build os` | `build/asm-llm-os.elf` |
| `asmr build os-qwen35` | `build/asm-llm-os-qwen35.elf` |
| `asmr build train` | `build/asm-gpt-train` |
| `asmr build zero-app-os` | `build/zero-app-os/zero-app-os.elf` |

### Run inference or boot the OS

With Qwen3 weights already converted to `.asmbin`, use the Linux chat CLI or start the Qwen3 kernel in QEMU with KVM. Follow the phase guides for weight conversion, BIOS/UEFI ISO creation, and Qwen3.5 weights. [Inference setup](01-qwen3-inference/README.md) · [Bare-metal setup](02-baremetal-os/README.md)

```sh
./build/asm-llm -m models/qwen3-0.6b-q8_0.asmbin --chat -t 16
asmr build os-run MODEL=models/qwen3-0.6b-q8_0.asmbin SMP=16
```

### Build options

`asmr build` executes the build script declared in [`asmr.toml`](asmr.toml). Use `asmr build --help` to list targets and options. With an older ASMR release or on macOS, invoke the same script directly with `python3 scripts/build.py` and run the test suite with `python3 scripts/build.py verify`. On macOS, put `ld.lld` and `llvm-objcopy` on your PATH.

For older x86-64 CPUs, `AVX1=1` supports the Linux inference engine and Qwen3 kernel. `SSE2=1` supports the Qwen3 kernel.

```sh
asmr build isa-check AVX1=1 BUILD=build/avx1
asmr build isa-check SSE2=1 BUILD=build/sse2
```

---

## Projects

| Phase | Target | Size | Stack | Headline Result |
|---|---|---:|---|---|
| [`00`](00-engine/) | [`00-engine/`](00-engine/) · **Zero-Linux Bare-Metal GPU Engine & UEFI OS** (`Qwen3.6-35B-A3B` / `Qwen3.5-35B-A3B`) | **528 KB** (`BOOTX64.EFI`) | Pure x86-64 NASM + SM86 SASS | `204–234 tok/s` bare-metal RTX 3090 (64K ctx), **`+44..46%` vs `llama.cpp` CUDA**, live `nvtop` HUD + Ring-0 `e1000` OpenAI API & Web Chat |
| [`01`](01-qwen3-inference/) | [`01-qwen3-inference/`](01-qwen3-inference/) · `Qwen3-0.6B` static ELF | **33.2 KB** (`33,248 B`) | Pure x86-64 NASM | `126.8 tok/s` (40T), `+18%..+36%` vs `llama.cpp` CPU, `64/64` PyTorch parity |
| [`02`](02-baremetal-os/) | [`02-baremetal-os/`](02-baremetal-os/) · Bootable Bare-Metal OS | **39.2 KB** (`39,188 B`) | Pure x86-64 NASM | `74–94 ms` boot, `134.9 tok/s` KVM (16 vCPU), Proxmox `0 GB` disk (`55.4 tok/s`) |
| [`03`](03-minigpt-train/) | [`03-minigpt-train/`](03-minigpt-train/) · Mini-GPT Trainer + TUI | **33.9 KB** (`33,872 B`) | Pure x86-64 NASM | `27,662 tok/s`, `1.0000000000` grad cosine vs PyTorch, `80x24` Braille UI |
| [`04`](04-ring1-kernel-surgeon/) | [`04-ring1-kernel-surgeon/`](04-ring1-kernel-surgeon/) · Ring `-1` SVM Hypervisor | **75.4 KB** (`75,424 B`) | NASM + zero-libc C | MiniCPM5-2B live kernel crash patcher, `97.54%` pass@1 (`119/122`), `0%` dangerous |
| [`05`](05-ebpf-jev/) | [`05-ebpf-jev/`](05-ebpf-jev/) · Linux `6.12` eBPF LSM | **21.3 KB** (`21,280 B`) | eBPF C + INT8 RNN | `5.65 µs` median hook, `0` floats, `500/500` `0-LSB` parity, atomic hot-swap |
| [`06`](06-zero-app-os/) | [`06-zero-app-os/`](06-zero-app-os/) · Zero-App Ephemeral OS | **113 KB** (`115,160 B`) | Pure x86-64 NASM | `0` apps, `0` C, `0 GB` disk, MiniCPM5-2B writes x86-64 games live + Ring-0 `#PF` PATCH in ~0.3s |

The [trainer guide](03-minigpt-train/README.md) covers dataset setup and checkpointing. The [Zero-App OS guide](06-zero-app-os/README.md) covers ISO creation and boot. Phases 4 and 5 use the toolchains described in their phase guides.

The NASM build script lives at [`scripts/build.py`](scripts/build.py) and the ASMR test entry at [`tests/run_test.sh`](tests/run_test.sh). Phases 1–3 share assembly in [`shared/`](shared/). Export and verification scripts live in [`scripts/`](scripts/).

---

## Benchmarks

**`Qwen3-0.6B Q8_0` CPU Decode** - AMD EPYC 7642 (47C online, CPU-only `-ngl 0`, `.asmbin` v2 `613.66 MiB` vs GGUF `604.15 MiB`, `pp34 / tg64`, 3-run avg):

| Threads | `llm.asm` (`FAST_Q8=0`) | `llama.cpp` (`Q8_0`) | **`llm.asm` (`FAST_Q8=1`, 21.2 KB)** | **vs `llama.cpp`** | **Bare-Metal OS KVM** |
|---:|---:|---:|---:|---:|---:|
| **1** | 7.18 tok/s | 16.63 tok/s | **20.70 tok/s** | **1.24x (+24.5%)** | **23.67 tok/s** |
| **4** | 28.12 tok/s | 51.08 tok/s | **69.24 tok/s** | **1.36x (+35.6%)** | **78.89 tok/s** |
| **8** | 53.09 tok/s | 80.79 tok/s | **103.64 tok/s** | **1.28x (+28.3%)** | **118.08 tok/s** |
| **16** | 77.50 tok/s | 103.03 tok/s | **121.86 tok/s** | **1.18x (+18.3%)** | **134.94 tok/s** |
| **24** | 91.88 tok/s | 104.11 tok/s | **123.72 tok/s** | **1.19x (+18.8%)** | **132.90 tok/s** |
| **32** | 96.63 tok/s | 103.82 tok/s | **122.51 tok/s** | **1.18x (+18.0%)** | **133.75 tok/s** |
| **40** | 98.50 tok/s | 105.08 tok/s | **125.86 tok/s** *(peak 126.81)* | **1.20x (+19.8%)** | - |

<sub>`FAST_Q8=1` uses an INT8xINT8 AVX2+F16C kernel (`vpmaddubsw`/`vpmaddwd`, `.asmbin` v2 FP16 block scales via `vcvtph2ps`), contiguous head-major KV-cache, and parallel GQA; Bare-Metal OS gains another ~10% from 2 MiB huge-page identity mapping (bit-exact across all thread counts).</sub>

<sub>Prompt prefill runs in batches of 32 tokens (each weight row streamed once per batch, logits bit-identical to token-by-token prefill): 667-token prompt on a Ryzen 9 7900, 60.8 -> 163.7 tok/s at 2 threads (2.7x) and 52.2 -> 372.0 tok/s at 8 threads (7.1x) vs `--no-batch`; decode, measured above, is unchanged.</sub>

---

## Proof

<table>
<tr>
<td align="center" width="50%">
<img src="assets/baremetal-vga.png" alt="Bare-Metal Qwen3-0.6B OS VGA Console" width="480" />
<br />
<sub><b>Phase 2:</b> QEMU KVM · AMD EPYC 7642 (16 vCPUs)</sub>
</td>
<td align="center" width="50%">
<img src="assets/proxmox-vm250-vga.png" alt="Proxmox VE VM 0 GB Disk Intel Xeon VGA Console" width="480" />
<br />
<sub><b>Phase 2:</b> Proxmox VE · Intel Xeon E5-2670 v3 (0 GB Disk)</sub>
</td>
</tr>
</table>

<details>
<summary><b>Phase 3: Live 80x24 UTF-8 Braille TUI (<code>build/asm-gpt-train</code>, pure assembly)</b></summary>

```text
╭──────────────────────────────────────────────────────────────────────────────╮
│ asm-gpt-train │ 100% Pure x86-64 Assembly (Zero libc, AVX2+FMA)              │
│ L=6 D=192 H=6 FF=512 V=65 │ params=2681664 │ B=16 T=128 │ threads=20         │
├──────────────────────────────────────────────────────────────────────────────┤
│ Loss Curve (0..400)    ⣿⣿⣿ train   ◆ val    best_val=1.8399                  │
│ 4.34 ┤◆   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·  │
│      │⡇                                                                      │
│ 3.61 ┤⢱   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·  │
│      │ ⢱                                                                     │
│ 2.87 ┤· ⠣⣀·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·  │
│      │    ⠑⠢⠤⣀◆                                                              │
│ 2.14 ┤·   ·   ·⠉⠉⠑⠒⠒⠢⠤⠤◆⠤⣀⣀⣀⡀⣀⣀◆  ·   · ◆ ·   ·   ·   ·   ·   ·   ·   ·   ·  │
│      │                      ⠈  ⠉⠉⠉⠊⠉⠊⠒⠊⠒⠊⠒⠔⠒⠢⠤⠤⠔⠢◆⠤⠤⠤⢄⣀⣀⢄◆⣀⣀⣀⣀⡀⣀⣀⢀◆⡀ ⡀⢀   ⣀◆ │
│ 1.40 ┤·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ·   ⠈  ⠁⠁⠈⠉⠈⠁⠉⠉⠉·⠈ │
│      └step 0 ───────────────────────── 200 ────────────────────────── 400    │
├──────────────────────────────────────────────────────────────────────────────┤
│ Step 400/400 [████████████████████████████] 100% │ elapsed 35.2s             │
│ loss=1.6604  val=1.8399  best=1.8399  gnorm=0.53  lr=0.000200  25470 tok/s   │
├─ Live Sample (step 400) ─────────────────────────────────────────────────────┤
│ ROMEO:                                                                       │
│ Nay, to lond, in if as my kears, some with death.                            │
│                                                                              │
│ DUKE VINCENTIO:                                                              │
╰──────────────────────────────────────────────────────────────────────────────╯
```

</details>

---

<details>
<summary><b>Verification highlights by phase</b></summary>

- **Phase 1:** `FAST_Q8=1` matches PyTorch FP32 `Qwen3-0.6B` (`cosine = 0.9996517`, `64/64` exact greedy tokens; `FAST_Q8=0` hits `1.000000000` vs Python Q8_0), deterministic across `1T..40T`.
- **Phase 2:** 100% token-exact & byte-identical to Phase 1 across `1..32` KVM vCPUs (`134.9 tok/s` at 16 vCPUs) and real Proxmox VE (`55.4 tok/s`, `0 GB` disk).
- **Phase 3:** `1.0000000000` min cosine (`3.35e-8` worst max diff) across all 21 gradient tensors vs PyTorch CPU; 10-step AdamW `max_loss_diff = 4.77e-7`; `val_loss 4.19 -> 1.51` in 4 min.
- **Phase 4:** MiniCPM5-2B GRPO achieves `97.54%` pass@1 (`119/122` unseen scenarios vs `16.39%` base, `0%` dangerous continues) and live Ring `-1` `#PF`/`#DE`/`#UD` patching over 24 LAPIC cores.
- **Phase 5:** Passed Linux `6.12.118` eBPF verifier (`74` / `5,775` / `6,035` / `21,457` insns / 1M limit, `0` floats, `0` tail calls), `500/500` `0-LSB` parity, `0` false denies / 1,000 across 3,840 unseen workflows (`75%` strict-gate recall, `0.947` evasion F1), and live atomic hot-swap.
- **Phase 6:** `115,160 B` (`113 KB`) 100% pure handwritten NASM (`19,138` lines, `0` C, `0` `gcc`), beats `GCC -O3` by `+11.6%` prefill (`277.6` vs `248.7 tok/s`) and `+9.6%` decode (`37.6` vs `34.3 tok/s`) with byte-exact parity, `142.8x` bare-metal Prefix KV-Cache (`13.3s -> 93 ms`), `90.0%` `v2.1` surgical `PATCH@1`, and live 0-shot Flappy Bird / Tetris / Arkanoid on a diskless 2014 Xeon Proxmox VM.

</details>

---

## Ecosystem

**Built on `llm.asm`:**
- [`ringzero`](https://github.com/tcsenpai/ringzero) - Rust `no_std` Limine OS running the `llm.asm` engine in ring 0.
- [`jpr5/llm.asm`](https://github.com/jpr5/llm.asm) - AArch64 Linux port of Phase 01 in pure A64 assembly (AWS Graviton, Apple silicon), byte-identical to the x86 engine in its exact mode, plus an HTTP front end and amd64/arm64 container images.
- [`sapotero/llm.asm-macos`](https://github.com/sapotero/llm.asm-macos) - native macOS (Apple silicon) port of Phase 01 in AArch64 assembly.
- [`sidx04/llm.asm` (`riscv` branch)](https://github.com/sidx04/llm.asm/tree/riscv) - RISC-V (RV64GC, LP64D) Linux port of Phase 01 in pure riscv64 assembly, built on the AArch64 port above.
- [`pochi111222/llm.asm-extended`](https://github.com/pochi111222/llm.asm-extended) - UEFI-native bare-metal OS based on `llm.asm`, with 64-bit memory management above 4 GiB and 1-4 core inference.

Building an external port, language binding, or downstream OS on `llm.asm`? Host it in your own repository and open an issue or PR with a link so we can list it here.

## Contributing

We keep `main` strictly focused on zero-bloat x86-64 assembly, bare-metal OSes, hypervisors, and in-kernel ML with hard numerical verification. Read [`CONTRIBUTING.md`](CONTRIBUTING.md) before opening a PR.

**License:** [MIT](LICENSE)
