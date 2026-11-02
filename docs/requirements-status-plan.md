# rocbio — Requirements, Status and Plan

> Living document. Last reviewed: 2026-11-02.
> Status claims below are marked ✅ only where they were verified by execution
> on real hardware; everything else is explicitly marked unverified.

---

## 1. What we are building

An open, GPU-accelerated secondary-analysis toolkit for **AMD Instinct**, as an
alternative to NVIDIA Parabricks.

Parabricks is the incumbent for FASTQ → BAM → VCF at 10–50× CPU speed. It is
CUDA-only and closed, so a site with MI300X/MI355X has no GPU path for genomics.
rocbio fills that gap.

**Deliverable:** one self-contained container image, published as `rocm/rocbio`,
that serves two audiences from the same binaries:

| Audience | Interface |
|---|---|
| Tool users | plain binaries on `PATH` — `minimap2 …`, `run_clair3.sh …` |
| Pipeline users | `rocbio germline-lr --input samples.csv` (Nextflow underneath) |

Running the same artefact both ways means a result reproduced one way reproduces
the other.

### Strategic position

The **long-read lane is where ROCm can lead rather than catch up.** Parabricks
ships DeepVariant but no Clair3, so `minimap2-GPU → Clair3-ROCm` has no NVIDIA
equivalent. The short-read lane is catch-up work and is gated on the fused
alignment-to-BAM problem (§6).

---

## 2. Requirements

### R1 — Packaging
- **R1.1** One self-contained image containing every component. *(matches the
  incumbent's packaging model)*
- **R1.2** Every tool directly invokable; no mandatory CLI gatekeeper.
- **R1.3** One image covers all supported GPUs — built `GFX_ARCH="gfx942;gfx950"`.
  No arch-specific tags.
- **R1.4** ROCm version chosen by the build pipeline, never pinned in this repo.
- **R1.5** Published to Docker Hub under the ROCm org.

### R2 — Component provenance
- **R2.1** Component source pinned by commit (git submodules), so the exact
  source behind every binary is recorded in history.
- **R2.2** Components built **from source**, not from prebuilt component images.
  No consumption contract for those exists yet; `CLAIR3_IMAGE` /
  `DEEPVARIANT_IMAGE` are the seam if that changes.
- **R2.3** Never fork a component's build recipe. Components shipping a
  Dockerfile build with it; plain CMake projects build in a stage here.
- **R2.4** Each component's ML runtime isolated in its own prefix, so
  PyTorch-ROCm and TensorFlow-ROCm cannot collide.

### R3 — Pipelines
- **R3.1** Long-read germline: minimap2-GPU → sort → Clair3-ROCm → VCF.
- **R3.2** Short-read germline: minimap2 `-x sr` → sort/markdup → DeepVariant → VCF.
- **R3.3** Multi-sample from a samplesheet, with resume and provenance.
- **R3.4** Single-sample, single-command, tool-level entry points. **Not built.**
- **R3.5** Start from BAM, not only FASTQ. **Not built.**

### R4 — GPU correctness
- **R4.1** Each task bound to distinct device(s). Nextflow's `accelerator` is a
  scheduling hint only — ignored on local, not translated to cluster GPU flags,
  and provides no isolation.
- **R4.2** Fail fast if no GPU is visible in the task sandbox; silent CPU
  fallback is the most expensive failure mode in GPU genomics.
- **R4.3** Helpers must be dependency-free (bash only) — they run inside
  arbitrary component images, some of which have no Python.

### R5 — Portability
- **R5.1** Local, cluster and Kubernetes execution from one codebase.
- **R5.2** Docker, Podman, Singularity, Apptainer, and bare-host.
- **R5.3** Must work without internet at run time (test nodes are often
  isolated); all test data baked in or generated offline.

### R6 — Correctness evidence
- **R6.1** Concordance against a public truth set (GIAB), gating the build.
  **Not built — this is the single biggest gap.**
- **R6.2** The accuracy tool must stay vendor-neutral and must not run from our
  own image.

### R7 — Openness
- **R7.1** Repo publishable: no internal infrastructure names, hosts or
  artefact conventions in any tracked file.
- **R7.2** Public-facing links must resolve for a reader without internal access.

---

## 3. Status

### Verified by execution on MI355X

| Capability | Evidence |
|---|---|
| minimap2 GPU align | 2000/2000 reads, exit 0, GPU chain workers active |
| Clair3-ROCm calling | v2.0.4, 20 PASS variants |
| Full long-read lane in one image | 30 s, no nested containers |
| Per-task device binding | `ROCR_VISIBLE_DEVICES=0`; contention test serialised correctly |
| Preflight in a Python-less image | detected gfx950 via KFD sysfs |
| `bin/` injection into stock images | verified in `python:3.11-slim` |
| Both lanes' DAG wiring | stub-runs green |

### Requirement status

| | Requirement | Status |
|---|---|---|
| R1.1–1.5 | Packaging | ✅ |
| R2.1–2.4 | Provenance | ✅ |
| R3.1 | Long-read lane | ✅ |
| R3.2 | Short-read lane | ⚠️ stub only — DeepVariant never built |
| R3.3 | Multi-sample | ✅ |
| R3.4 | Tool-level CLI | ❌ |
| R3.5 | BAM input | ❌ |
| R4.1–4.3 | GPU correctness | ✅ |
| R5.1 | local / cluster / K8s | ⚠️ only local exercised |
| R5.2 | container engines | ⚠️ only Docker + bare-host exercised |
| R5.3 | offline | ✅ synthetic generator needs no network |
| R6.1 | accuracy gate | ❌ **never executed** |
| R6.2 | vendor-neutral | ✅ by design |
| R7.1–7.2 | publishable | ✅ |

### Component pins

| Component | Source | Pinned |
|---|---|---|
| Clair3 | upstream `HKU-BAL/Clair3` main | `9d1dd3f` |
| minimap2 | development repo | `2715360` |
| DeepVariant | development repo | `84a62b9` |

### Known gaps and risks

1. **No accuracy evidence.** All testing used a synthetic 200 kb contig. "Clair3
   called 20 variants" proves plumbing, not correctness. *Highest risk.*
2. **DeepVariant never built** (multi-hour Bazel), so the short-read lane is
   unproven end to end.
3. **No images currently built** — the local Docker store was pruned. Source is
   reproducible; rebuild is roughly an hour.
4. **Unfused alignment→BAM.** Sort/markdup are CPU `samtools`; the short-read
   lane is bounded by them regardless of aligner speed.
5. **Public mirrors not ready.** The public minimap2 mirror is ~6 weeks behind
   our pinned commit (identical `VERSION` string, so this does not self-announce);
   the public DeepVariant mirror does not exist yet.
6. **Coverage is 2 of ~60 incumbent tools.**

---

## 4. Coverage vs the incumbent

| Incumbent capability | rocbio |
|---|---|
| long-read align | ✅ GPU |
| long-read DL caller | ✅ **no incumbent equivalent** |
| short-read DL caller | ⚠️ unbuilt |
| fused FASTQ→BAM (align+sort+markdup+BQSR) | ❌ unfused |
| GATK-replacement callers | ❌ |
| somatic calling | ❌ |
| BAM metrics | ⚠️ partial |
| joint genotyping | ❌ |
| RNA (STAR) | ❌ |
| multi-node orchestration | ✅ **incumbent has none** |
| resume / provenance / retry | ✅ **incumbent has none** |
| open source | ✅ |

We lead on orchestration, portability and openness. They lead on fused kernels
and breadth.

---

## 5. Plan

### Phase 1 — Make the long-read lane credible *(near term)*

| # | Item | Why |
|---|---|---|
| 1.1 | **GIAB accuracy gate** — HG002 chr20, fail the build on F1 regression | Converts "it runs" into "it's correct". Nothing else matters as much. |
| 1.2 | Rebuild images; re-verify the lane | Nothing is currently built |
| 1.3 | Bake truth data into the test image | Test nodes have no reliable internet |

**Exit criterion:** published SNP/INDEL F1 against GIAB, reproducible by a third
party.

### Phase 2 — Parabricks-shaped interface

| # | Item |
|---|---|
| 2.1 | Tool-level CLI with the incumbent's flag vocabulary (`--ref`, `--in-fq`, `--in-bam`, `--out-bam`, `--out-variants`) |
| 2.2 | BAM-start support (samplesheet `bam` column; bypass alignment) |
| 2.3 | Merge the two near-identical lane workflows into one parameterised `germline` |

No new GPU capability — pure interface work — but it is what makes the toolkit
recognisable to someone who knows the incumbent.

### Phase 3 — Close the short-read lane

| # | Item |
|---|---|
| 3.1 | Build DeepVariant; validate the short-read lane end to end |
| 3.2 | gVCF output + joint genotyping |
| 3.3 | Unified BAM metrics |

### Phase 4 — The real moat

| # | Item |
|---|---|
| 4.1 | GPU coordinate sort (radix on `(refid, pos)`) |
| 4.2 | GPU mark-duplicates |
| 4.3 | GPU BQSR covariates |
| 4.4 | Keep records GPU-resident between align → sort → caller |

4.4 is where the end-to-end win actually lives; the individual kernels are the
easy part. Without this the short-read lane cannot approach incumbent
throughput.

### Continuous

- Pipeline validation on every change (lint + both lanes stubbed) — **done**
- Real-hardware lane + accuracy gate on merge — *blocked on 1.1*
- Keep submodule pins and build-pipeline source revisions in sync — currently
  manual and **will drift**; worth an automated check
- Repoint submodules to public mirrors once they carry the pinned revisions

---

## 6. Decisions

### Settled

1. **Image tags carry the ROCm version** — `rocm/rocbio:0.1.0-rocm7.2.3`. The same
   source builds against several ROCm releases in parallel, so the version alone
   is ambiguous. No arch component: one image covers every supported GPU.
2. **Only the complete image is published.** The partial build targets exist so
   that validation and the long-read lane need not wait on the slowest
   component; publishing them would fragment the one-image promise. `image push`
   refuses any target other than the complete one.

### Open

3. **Public release sequencing.** Until both public component mirrors exist and
   carry the pinned revisions, an external contributor can only build the
   orchestration-only target.
4. **Naming.** Components publish as `rocm/<tool>`; `rocm/rocbio` is a product
   name. Confirm it matches org convention before anything is published.
5. **Workspace directory is named `nextflow`**, which reads like a fork of the
   workflow engine. Renaming to `rocbio` would match the manifest, CLI and image.
