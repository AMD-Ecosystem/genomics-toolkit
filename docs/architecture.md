# Architecture

## Position

`genomics-toolkit` packages GPU-accelerated secondary analysis as one self-contained image
whose parts stay ordinary, inspectable tools rather than being sealed inside a
single binary:

| | genomics-toolkit |
|---|---|
| Packaging | one self-contained image |
| Tools inside it | callable directly; plain binaries on PATH |
| Component provenance | built from a pinned source checkout per component |
| Orchestration | Nextflow (resume, provenance, K8s/SLURM/cloud) |
| Extension point | add a module + 3 lines in a subworkflow |
| Accuracy claim | hap.py vs GIAB, enforced by a gate that fails the run |

One artefact to pull, without lock-in: every component is a normal binary you can
run, swap, or debug on its own.

The cost of this choice is that there is no fused alignment-to-BAM kernel, so the
short-read lane has a CPU-bound middle. That is a known, bounded gap (below), not
an accident of the design.

## Layers

```mermaid
graph TB
  subgraph L5["L5 · UX"]
    CLI["./genomics-toolkit — detects GPUs/arch, emits a nextflow run command"]
  end
  subgraph L4["L4 · Orchestration"]
    NF["main.nf · workflows/ · subworkflows/ · modules/<br/>conf/gpu.config — request / access / binding"]
  end
  subgraph L3["L3 · One self-contained image"]
    IMG["containers/Dockerfile · targets: integration | full<br/>components COPY --from their own repos' released images"]
  end
  subgraph L2["L2 · Components (own repos, own release cadence)"]
    MM2["minimap2-gpu"]; C3["Clair3 ROCm"]; DV["DeepVariant ROCm"]; ST["samtools"]
  end
  subgraph L1["L1 · Primitives"]
    HIP["HIP kernels (seed/chain/SW)"]; FW["PyTorch-ROCm · TF-ROCm · MIOpen · rocBLAS"]
  end
  subgraph L0["L0 · Platform"]
    HW["ROCm 10.0.0 · MI300X gfx942 / MI355X gfx950"]
  end
  CLI --> NF --> IMG --> L2 --> L1 --> L0
```

Each layer is replaceable without touching the ones above it. Swapping
`SAMTOOLS_MARKDUP` for a future `GPU_MARKDUP` is two include statements in
[subworkflows/local/align_and_prep.nf](../subworkflows/local/align_and_prep.nf).

## Design decisions

**1. Nextflow is the scheduler; the CLI is not.**
`./genomics-toolkit` only resolves topology and arguments, then prints and runs a plain
`nextflow run`. Resumability, retry, provenance, SLURM/K8s/cloud submission and
the execution report all come from Nextflow rather than being reimplemented.
Users keep nf-core compatibility and can bypass the wrapper entirely.

*Alternatives considered.* Snakemake: better Python ergonomics, weaker
multi-executor and container story, no `accelerator` abstraction. WDL/Cromwell:
best portability but no usable GPU resource model and painful local iteration. A
single monolithic binary: fastest to demo, impossible to maintain across five
upstream repos moving independently.

**2. GPU request, access and binding are three different problems.**
See [gpu-scheduling.md](gpu-scheduling.md). The short version: Nextflow's
`accelerator` directive is a scheduling *hint*, and on local/native/shared-SLURM
runs nothing stops two tasks initialising device 0. `bin/gpu-exec` takes an
`flock` per device and `exec`s the payload so the lock is held for exactly the
process lifetime.

**3. One arch-tagged image, components composed not rebuilt.**
ROCm code objects are not portable across `gfx` targets, so the image is
arch-tagged. Components are `COPY --from`'d out of the images their own repos
publish: component repos keep their release cadence, this repo never builds
component source, and the user still pulls one artefact. The
`--target integration` stage exists so CI can test orchestration without access
to the component images — BuildKit prunes those stages entirely.

Task helpers (`gpu-exec`, `gpu-preflight`) are bash-only with zero runtime
dependencies, so they work in the image and in any component image you might
debug against — verified in a stock biocontainer with no python and no ROCm
userspace.

**4. Preflight before payload, per component image.**
`bin/gpu-preflight` runs inside each GPU component's image with the same device
filter the real payload will see, and fails the run if no Instinct GPU is
visible. Silent CPU fallback is the single most expensive failure mode in GPU
genomics — a run that "works" but is 30× slower.

**5. Stages are not fused.**
Alignment emits an unsorted BAM and releases the GPU; sorting is a separate CPU
process. Fusing them would hold a GPU lock through a CPU-bound sort. The real
answer is to make sort GPU-resident, not to hide it inside the aligner.

**6. The accuracy gate is vendor-neutral.**
`hap.py` + `rtg-tools` run on CPU in their own image with no ROCm dependency.
Concordance numbers produced by vendor-accelerated tooling are not credible.

## Stage coverage

What a complete germline secondary-analysis toolkit covers, against what exists
today:

| Stage | genomics-toolkit status |
|---|---|
| long-read alignment (minimap2) | ✅ GPU (HIP chain + align) |
| short-read small-variant calling (DeepVariant) | ✅ ROCm (`Dockerfile.rocm`, TF-ROCm) |
| long-read small-variant calling (Clair3) | ✅ ROCm, PyTorch — the lane where ROCm leads |
| joint genotyping | ✅ GLnexus, short-read lane |
| trio / somatic / pangenome-aware DeepVariant | ⚠️ images exist upstream, not yet wired into a lane |
| short-read alignment | ⚠️ minimap2 `-x sr`; miniBWA excluded until stable |
| BAM metrics | ⚠️ partial (samtools stats/flagstat/coverage) |
| sort + markdup + BQSR | ❌ **the alignment-to-BAM gap** — CPU samtools today |
| GATK-style callers (HaplotypeCaller, Mutect2) | ❌ |
| RNA alignment (STAR) | ❌ |

### The alignment-to-BAM gap

Fusing short-read alignment, coordinate sort, mark-duplicates and BQSR into one
GPU kernel chain is where most of the achievable speedup on Illumina WGS lives.
Until an equivalent exists, the short-read lane will be bounded by
`samtools sort` regardless of aligner speed.

Scope of the missing piece — a HIP library providing:

1. **Coordinate sort** — radix sort on a 64-bit `(refid << 32 | pos)` key over a
   device-resident record index, `rocThrust`/`hipCUB`.
2. **Mark duplicates** — hash of the 5'-clipped position tuple, segmented
   reduction to pick the best-quality representative per group.
3. **BQSR covariates** — per-(readgroup, cycle, context, quality) accumulation;
   trivially parallel, currently one of the slowest GATK stages.
4. **A shared record buffer** so `minimap2-gpu → BAM prep → make_examples` can
   stream instead of round-tripping BAM through disk. This is where the real
   end-to-end win is; the individual kernels are the easy part.

## Roadmap

| Phase | Deliverable |
|---|---|
| 1 | Long-read lane productized: minimap2-GPU → Clair3-ROCm, one container set, GIAB gate green in CI |
| 2 | GPU sort + markdup + index; wire into both lanes |
| 3 | miniBWA stabilised, GPU seeding/extension + BQSR |
| 4 | DeepSomatic/DeepTrio lanes, joint genotyping, full BAM metrics |
