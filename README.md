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

## One sample, familiar flags

For the common single-sample case there is a front door using the flag
vocabulary you already know:

```bash
rocbio germline --ref GRCh38.fa \
    --in-fq HG003_R1.fq.gz HG003_R2.fq.gz \
    --out-bam HG003.bam --out-variants HG003.vcf.gz

rocbio germline --ref GRCh38.fa --platform ont \
    --in-bam HG003.bam --out-variants HG003.vcf.gz
```

`--platform` picks the lane (`ont`/`hifi` → Clair3, `ilmn` → DeepVariant). It
writes a samplesheet and runs the same pipeline, so this is a convenience, not a
gatekeeper — every component stays directly invokable, and more than one sample
still goes through `germline-lr` / `germline-sr`.

## What is inside

| Component | Source | Role |
|---|---|---|
| `minimap2` | [AMD-Ecosystem/minimap2](https://github.com/AMD-Ecosystem/minimap2) | aligner for **both** lanes: HIP chain+align for long reads, `-x sr` for Illumina |
| `clair3` | [HKU-BAL/Clair3](https://github.com/HKU-BAL/Clair3) `main` | long-read caller (PyTorch-ROCm) |
| `deepvariant` | [AMD-Ecosystem/deepvariant](https://github.com/AMD-Ecosystem/deepvariant) | short-read/HiFi/ONT caller (TF-ROCm) |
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

Each component builds from a **plain directory** under `components/src`. If the
directory exists it is used as-is; otherwise it is cloned. Nothing is a
submodule, so you can point the build at a local checkout — including one with
uncommitted changes — without touching repo metadata.

```bash
rocbio components sync                      # fetch anything missing
rocbio components sync --src ~/work/src     # use a different source root
rocbio components list                      # path + commit per component
```

Sources are cloned from the public org by default. Override it to build from
development repositories:

```bash
rocbio components sync --git-base https://github.com/<org>
export ROCBIO_GIT_BASE=https://github.com/<org>     # or set it per shell
```

Branch names differ between orgs, so the ref is resolved per-org from
`components/registry.json` — you do not have to pass it. Components that live
upstream, outside either org, pin an absolute URL instead.

If a source is access-restricted and your default `github.com` SSH key belongs
to an account without access, point the clone at the right key:

```bash
make sources SSH_KEY=~/.ssh/<your-key>
export ROCBIO_SSH_KEY=~/.ssh/<your-key>
```

That works for the initial clone, which is the case that matters. If you prefer
a persistent setup, map the host onto an `ssh_config` alias carrying the right
identity and rewrite the URL for every git command:

```bash
git config --global \
    url."git@<your-alias>:ORG/".insteadOf "git@github.com:ORG/"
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
sample,platform,fastq_1,fastq_2,bam,bed
HG002,ont,/data/HG002.fastq.gz,,,
HG003,ilmn,/data/HG003_R1.fq.gz,/data/HG003_R2.fq.gz,,/data/exome.bed
HG004,ilmn,,,/data/HG004.bam,
```

`platform` is one of `ont`, `hifi`, `ilmn`; it selects the minimap2 preset, the
Clair3 model and the DeepVariant `--model_type` automatically.

Give a row either `fastq_1` or `bam`, never both. A `bam` row is taken as
analysis-ready — it skips alignment and duplicate marking, the way `--in-bam`
does for the incumbent — but is still sorted and indexed, because nothing
guarantees an arbitrary input BAM is in coordinate order. Both kinds of row can
appear in the same samplesheet.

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

The image is **not published yet**. `rocm/` is AMD's curated Docker Hub org and
pushing there needs ROCm release sign-off, which this repo has not obtained, so
treat the name below as the intended release target rather than something you
can pull today — you build it yourself:

```
rocm/rocbio:0.1.0        # make image
```

One image covers every supported GPU, built with `GFX_ARCH="gfx942;gfx950"`, so
there is no arch-specific tag to choose. The ROCm version is selected by the
build pipeline rather than pinned in this repo, so the same source builds
against several ROCm releases.

rocbio builds every component from source rather than consuming any prebuilt
component image, because no contract exists yet for how a downstream image
should consume them. The `CLAIR3_IMAGE` / `DEEPVARIANT_IMAGE` build args are the
seam if that changes.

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
components/registry.json  what is installed, and which source it builds from
components/src/           component source, plain directories (gitignored)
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
- [docs/requirements-status-plan.md](docs/requirements-status-plan.md) — requirements, verified status, and the roadmap
