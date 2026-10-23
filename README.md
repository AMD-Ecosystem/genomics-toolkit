# rocbio

A **toolkit** for GPU-accelerated genomics on **AMD Instinct** (ROCm) — an open,
composable alternative to NVIDIA Parabricks.

Parabricks is a closed monolith: one binary, one CLI, one vendor. rocbio is the
opposite. Every accelerated component lives in **its own repo with its own
container release**, and stays independently usable:

| Component | Repo | Role |
|---|---|---|
| `minimap2` | [AMD-AIOSS/minimap2](https://github.com/AMD-AIOSS/minimap2) | long-read aligner, HIP chain + align |
| `minibwa` | [AMD-AIOSS/miniBWA](https://github.com/AMD-AIOSS/miniBWA) | short-read aligner |
| `clair3` | [AMD-AIOSS/Clair3](https://github.com/AMD-AIOSS/Clair3) | long-read caller (PyTorch-ROCm) |
| `deepvariant` | [AMD-AIOSS/deepvariant](https://github.com/AMD-AIOSS/deepvariant) | short-read/HiFi/ONT caller (TF-ROCm) |
| `samtools` | upstream biocontainer | BAM staging |
| `happy` | upstream Illumina | accuracy gate |

This repo is the **integration layer**: it pins which component releases to use,
wires them into pipelines, and adds GPU device binding and a preflight check.
It does **not** rebuild component images.

```
                 use a component directly              use the integration layer
                 ─────────────────────────              ─────────────────────────
  rocbio components run minimap2 -- ...        rocbio germline-lr --input s.csv
                      │                                       │
                      └──────────► SAME IMAGE ◄───────────────┘
```

Because both paths run the identical artefact, a result reproduced one way
reproduces the other.

```
FASTQ ──► minimap2-GPU ──► sort ────────────► Clair3-ROCm      ──► VCF  (long read)
FASTQ ──► minibwa      ──► sort/markdup ────► DeepVariant-ROCm ──► VCF  (short read)
                                                   └──► hap.py vs GIAB ──► F1 gate
```

## Quick start

```bash
make tools        # local JDK 17 + Nextflow, no sudo
make doctor       # what ROCm/GPU/container tooling is available here
make testdata     # synthetic 200 kb reference + reads
make stub         # run the whole DAG with stub tasks (no GPU, no containers)
```

Real run:

```bash
./rocbio germline-lr \
    --input  samples.csv \
    --fasta  GRCh38.fa \
    --outdir results
```

`rocbio` detects the GPU count and `gfx` arch, resolves the matching component
images, and hands off to Nextflow. Everything it does is printed as a plain
`nextflow run ...` command line, so you can drop the wrapper at any time.

## Samplesheet

```csv
sample,platform,fastq_1,fastq_2,bed
HG002,ont,/data/HG002.fastq.gz,,
HG003,ilmn,/data/HG003_R1.fq.gz,/data/HG003_R2.fq.gz,/data/exome.bed
```

`platform` is one of `ont`, `hifi`, `ilmn`; it selects the minimap2 preset, the
Clair3 model and the DeepVariant `--model_type` automatically.

## Profiles

| Kind | Values |
|---|---|
| container engine | `docker` `podman` `singularity` `apptainer` `native` |
| executor | `local` `slurm` `k8s` |
| extras | `test` `gpu_ci` `debug` |

```bash
nextflow run . -profile singularity,slurm --pipeline germline_lr \
    --input samples.csv --fasta GRCh38.fa \
    --slurm_gpu_partition mi300 --gpus_per_task 1
```

## Components

[`components/registry.json`](components/registry.json) is the single source of
truth for which component release the integration layer uses, shared by Nextflow
(`lib/Components.groovy`) and the CLI. GPU images are arch-tagged because ROCm
code objects are not portable across `gfx` targets:

```
ghcr.io/amd-aioss/clair3:2.0.3-rocm7.2.3-gfx950
```

```bash
./rocbio components list                 # what will be used, for this arch
./rocbio components info clair3          # repo, image, docs, standalone command
./rocbio components pull --arch gfx942   # prefetch
./rocbio components run minimap2 -- -ax map-ont ref.fa reads.fq.gz > aln.sam
```

Upgrading a component is a one-line change to `tag` (or `digest`) in the
registry. Set `digest` for regulated or reproducible runs; `tag` is the
convenience path.

**Component images need no rocbio-specific layer.** The task helpers
(`rocm-exec`, `rocm-preflight`) are bash-only and mounted in at runtime — by
Nextflow for pipeline tasks, by `-v` for `components run`. Verified working
inside a stock biocontainer with no python and no ROCm userspace.

### Overrides

| Flag | Purpose |
|---|---|
| `--component_image_<name> <ref>` | pin one component to an arbitrary image (dev build, local tag) |
| `--image_registry <host>` | rewrite the registry host for an air-gapped mirror |
| `--gfx_arch <arch>` | select the arch-tagged variant |

## Key options

| Option | Default | Notes |
|---|---|---|
| `--gfx_arch` | manifest default | selects the container tag; must match the host |
| `--gpus_per_task` | `1` | GPUs a single GPU task requests |
| `--gpu_maxforks` | `1` | concurrent GPU tasks (the CLI sets this to the GPU count) |
| `--gpu_binding` | `true` | bind each task to distinct devices via `rocm-exec` |
| `--gpu_lock_dir` | `/tmp/rocbio-gpu-locks` | node-local; override per user on shared nodes |
| `--gpu_align` / `--gpu_call` | `true` | turn off to get a CPU baseline for A/B timing |
| `--markdup` | `true` | duplicate marking; automatically skipped for long-read lanes |
| `--truth_vcf` / `--truth_bed` | — | enables the hap.py accuracy gate |

> Profiles that override `--outdir` should also set `--tracedir`: the timeline/
> report file paths in `nextflow.config` are resolved before profiles apply.
> Passing `--outdir` on the command line (or using `./rocbio`) handles both.

## Layout

```
main.nf                   entry point, pipeline selection
nextflow.config           params, profiles, tracing
components/registry.json  which component release each tool uses  <-- the pin
conf/
  base.config             resource labels
  rocm.config             GPU request / access / binding
  modules.config          per-process publishing and ext.args
  executors/              local, slurm, k8s
workflows/                germline_longread.nf, germline_shortread.nf
subworkflows/local/       input_check, prepare_reference, align_and_prep, benchmark_vcf
modules/local/            one process per component invocation
lib/                      Groovy helpers (Components, Rocm, Rocbio, Samplesheet)
bin/                      rocm-exec, rocm-preflight  (bash only, mounted into any image)
tests/                    synthetic data generator + aligner shim
rocbio                    the toolkit CLI
```

> Boolean flags are coerced via `Rocbio.flag()`: `--markdup false` arrives from
> the CLI as the *string* `"false"`, which is truthy in Groovy. Never read a
> boolean param directly.

## Docs

- [docs/architecture.md](docs/architecture.md) — design decisions, Parabricks gap analysis, what to build next
- [docs/gpu-scheduling.md](docs/gpu-scheduling.md) — why `accelerator` is not enough, and how `rocm-exec` works
