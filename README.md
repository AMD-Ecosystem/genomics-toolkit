# rocbio

A **self-contained container** for GPU-accelerated genomics on **AMD Instinct**
(ROCm) — an open alternative to NVIDIA Parabricks.

One image. Every component installed. Use a tool on its own, or run an
integrated pipeline over the same binaries:

```bash
# individual component - no Nextflow, no orchestration
docker run --rm --device=/dev/kfd --device=/dev/dri rocbio \
    minimap2 -ax map-ont --gpu-chain --gpu-align ref.fa reads.fq.gz > aln.sam

docker run --rm --device=/dev/kfd --device=/dev/dri rocbio \
    run_clair3.sh --bam_fn=in.bam --ref_fn=ref.fa --platform=ont --use_gpu --output=out

# integrated pipeline - same image, same binaries
docker run --rm --device=/dev/kfd --device=/dev/dri rocbio \
    rocbio germline-lr --input samples.csv --fasta GRCh38.fa --outdir results
```

There is exactly one artefact to pull, validate, sign and ship — and a result
reproduced one way reproduces the other, because it is the same binary either
way.

## What is inside

| Component | Source | Role |
|---|---|---|
| `minimap2` | [AMD-AIOSS/minimap2](https://github.com/AMD-AIOSS/minimap2) `amd-integration-2.31` | aligner for **both** lanes: HIP chain+align for long reads, `-x sr` for Illumina |
| `clair3` | [HKU-BAL/Clair3](https://github.com/HKU-BAL/Clair3) `main` | long-read caller (PyTorch-ROCm) |
| `deepvariant` | [AMD-AIOSS/deepvariant](https://github.com/AMD-AIOSS/deepvariant) `amd-integration` | short-read/HiFi/ONT caller (TF-ROCm) |
| `samtools` | distro package | BAM staging |
| Nextflow + pipelines | this repo | the integration layer |

`hap.py` (the accuracy gate) deliberately runs from its **own** upstream
container, not this image: concordance numbers produced on vendor-assembled
tooling are not credible.

> **Clair3 tracks upstream mainline.** The AMD/ROCm enablement was merged into
> `HKU-BAL/Clair3` main, so there is no fork — and no release tag carrying it
> yet, so do not pin to a tag.

> **miniBWA is currently excluded** (not yet stable). minimap2's `sr` preset
> covers the short-read lane in the meantime.

## Component source

Source is tracked as **git submodules** under `components/src`, so the exact
commit behind every binary is recorded in this repo's history and a build is
reproducible from one `git clone --recursive`.

```bash
git clone --recursive <this repo>
rocbio components sync            # initialise / update submodules
rocbio components sync --remote   # advance to each tracked branch tip
rocbio components list            # shows the pinned commit per component
```

AMD-AIOSS submodules use **plain `git@github.com:` SSH URLs**, matching the
deploy key CI authenticates with. If your default github.com SSH key belongs to
a different account, those repos will 404 — pick one of:

```bash
# A. explicit key, no config at all (also works for the initial clone)
make submodules SSH_KEY=~/.ssh/<your-amd-key>
export ROCBIO_SSH_KEY=~/.ssh/<your-amd-key>    # or set it once per shell

# B. local URL rewrite onto an ssh_config alias, applied to every git command
git config --global \
    url."git@amd.github.com:AMD-AIOSS/".insteadOf "git@github.com:AMD-AIOSS/"
```

For **B**, add the alias to `~/.ssh/config`:

```
Host amd.github.com
    HostName github.com
    PreferredAuthentications publickey
    IdentityFile ~/.ssh/<your-amd-key>
    IdentitiesOnly yes
```

> Git 2.36's `includeIf "hasconfig:remote.*.url:"` would select the key
> automatically, but it is unavailable on git 2.34 and does not apply to the
> initial clone, which is exactly when you need it.

Components are **not vendored**: Clair3 and DeepVariant are built from the
Dockerfiles they ship (`Dockerfile.amd`, `Dockerfile.rocm`) so each owns its own
ML runtime; minimap2 is a plain CMake project compiled in a builder stage.

```
FASTQ ──► minimap2-GPU (map-ont) ──► sort ─────────────► Clair3-ROCm      ──► VCF  (long read)
FASTQ ──► minimap2    (-x sr)    ──► sort/markdup ─────► DeepVariant-ROCm ──► VCF  (short read)
                                                   └──► hap.py vs GIAB ──► F1 gate
```

## Building the image

```bash
make image                # full: components + integration layer
make image-integration    # integration layer only; no component images needed
make image-shell          # interactive shell with GPUs passed through
```

`--target integration` exists so CI can build and test the orchestration on
every PR without access to the component images. BuildKit prunes the component
stages, so they are not even pulled.

## Developing without the image

```bash
make tools        # local JDK 17 + Nextflow, no sudo
make doctor       # what ROCm/GPU/container tooling is available here
make testdata     # synthetic 200 kb reference + reads
make stub         # run the whole DAG with stub tasks
```

Inside the image, pipelines default to `-profile native,local`: everything is
already on PATH, so there are no nested containers. Outside, they default to
`-profile docker,local` and every process runs the same rocbio image.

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

## Overrides

| Flag | Purpose |
|---|---|
| `--component_image_<name> <ref>` | run one process from a different image (dev build of a single component) |
| `--image_registry <host>` | rewrite the image host for an air-gapped mirror |

Images are published to Docker Hub under the
[AMD ROCm org](https://hub.docker.com/u/rocm):

```
rocm/rocbio:0.1.0
```

One image covers every supported GPU, built with `GFX_ARCH="gfx942;gfx950"`, so
there is no arch-specific tag to choose. The ROCm version is set by the CI
stream (`rocm-latest-version`, `rocm-previous-version`, `rocm-next-version`,
`rocm-mainline`) rather than pinned in this repo.

The components publish their own images alongside it — `rocm/minimap2`,
`rocm/clair3`, `rocm/deepvariant` — but rocbio currently builds them from the
pinned submodule source rather than consuming those artefacts.

## Key options

| Option | Default | Notes |
|---|---|---|
| `--gfx_arch` | `gfx942;gfx950` | build-time GPU targets; `;`-separated |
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
components/registry.json  what is installed, and which submodule it builds from\ncomponents/src/          component source, as git submodules
containers/Dockerfile     the self-contained image (targets: integration, full)
conf/
  base.config             resource labels
  rocm.config             GPU request / access / binding
  modules.config          per-process publishing and ext.args
  executors/              local, slurm, k8s
workflows/                germline_longread.nf, germline_shortread.nf
subworkflows/local/       input_check, prepare_reference, align_and_prep, benchmark_vcf
modules/local/            one process per component invocation
lib/                      Groovy helpers (Components, Rocm, Rocbio, Samplesheet)
bin/                      rocm-exec, rocm-preflight  (bash only, zero deps)
tests/                    synthetic data generator + aligner shim
rocbio                    the toolkit CLI
```

> Boolean flags are coerced via `Rocbio.flag()`: `--markdup false` arrives from
> the CLI as the *string* `"false"`, which is truthy in Groovy. Never read a
> boolean param directly.

## Docs

- [docs/architecture.md](docs/architecture.md) — design decisions, Parabricks gap analysis, what to build next
- [docs/gpu-scheduling.md](docs/gpu-scheduling.md) — why `accelerator` is not enough, and how `rocm-exec` works
