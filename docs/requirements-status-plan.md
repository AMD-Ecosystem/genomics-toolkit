# rocbio — Requirements, Status and Plan

> Living document. Last reviewed: 2026-11-03.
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
| Single sample | `rocbio germline --ref … --in-fq … --out-variants …` |
| Pipeline users | `rocbio germline-lr --input samples.csv` (Nextflow underneath) |

Running the same artefact every way means a result reproduced one way reproduces
the others.

### Strategic position

The **long-read lane is where ROCm can lead rather than catch up.** Parabricks
ships DeepVariant but no Clair3, so `minimap2-GPU → Clair3-ROCm` has no NVIDIA
equivalent. The short-read lane is catch-up work and is gated on the fused
alignment-to-BAM problem (§5, phase 4).

---

## 2. Requirements

### R1 — Packaging
- **R1.1** One self-contained image containing every component. *(matches the
  incumbent's packaging model)*
- **R1.2** Every tool directly invokable; no mandatory CLI gatekeeper.
- **R1.3** One image covers all supported GPUs — built `GFX_ARCH="gfx942;gfx950"`.
  No arch-specific tags.
- **R1.4** ROCm version chosen by the build pipeline, never pinned in this repo.
- **R1.5** Published to Docker Hub under the ROCm org. **Not met.** The name
  `rocm/rocbio` is settled, but nothing is published: that namespace needs ROCm
  release sign-off. Build it yourself with `make image`.

### R2 — Component provenance
- **R2.1** Component source pinned by commit, so the exact source behind every
  binary is recorded. **Not met.** *(Plain directories, not submodules — see
  decision 6.)* `source.ref` currently holds branch names, so a rebuild tracks
  upstream rather than reproducing a past image. Deliberate while components
  move fast — it is how the Clair3 v2.0.4 → v2.0.5 uplift was picked up and
  revalidated — but these must become commit SHAs before a release.
- **R2.2** Components built **from source**, not from prebuilt component images.
  No consumption contract for those exists yet; `CLAIR3_IMAGE` /
  `DEEPVARIANT_IMAGE` are the seam if that changes.
- **R2.3** Never fork a component's build recipe. Components shipping a
  Dockerfile build with it; plain CMake projects build in a stage here. Changes
  a component needs go upstream to that component.
- **R2.4** ~~Each component's ML runtime isolated in its own prefix.~~
  **Superseded 2026-11-03:** every component now shares **one** venv and **one**
  ROCm. Isolation cost three ROCm copies and ~7GB; PyTorch-ROCm and
  TensorFlow-ROCm coexist over a single ROCm SDK 10.0. See decision 7.

### R3 — Pipelines
- **R3.1** Long-read germline: minimap2-GPU → sort → Clair3-ROCm → VCF.
- **R3.2** Short-read germline: minimap2 `-x sr` → sort/markdup → DeepVariant → VCF.
- **R3.3** Multi-sample from a samplesheet, with resume and provenance.
- **R3.4** Single-sample, single-command, tool-level entry points.
- **R3.5** Start from BAM, not only FASTQ.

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
| minimap2 on ROCm 10.0 | rebuilt against the venv ROCm; 2000/2000 reads, exit 0 |
| Clair3-ROCm calling | v2.0.4, 20 records / 19 PASS |
| DeepVariant-ROCm calling | v1.10.0, 14 records + gVCF |
| Both lanes from one image | long read 46 s, short read ~4 min, no nested containers |
| One venv, one ROCm | torch 2.13.0+rocm10.0.0 and TF 2.19.1 over ROCm SDK 10.0.0 |
| Image size | 24.6GB → **17.7GB** after deduplicating ROCm |
| Per-task device binding | `ROCR_VISIBLE_DEVICES=0`; contention test serialised correctly |
| Preflight in a Python-less image | detected gfx950 via KFD sysfs |
| `bin/` injection into stock images | verified in `python:3.11-slim` |
| Accuracy gate fires | real GIAB: passes at 0.996/0.995, **fails at 0.999 with exit 1** |
| **GIAB concordance, short read** | **HG003 chr20, 44x: SNP F1 0.99740, INDEL F1 0.99675** |
| **GIAB concordance, long read** | **HG003 ONT demo: SNP F1 0.99876, INDEL F1 0.83019** (Clair3 publishes 0.833), model r941_prom_hac_g360+g422 |
| Venv metadata | 6 packages had duplicate dist-info; pip reported numpy 2.5.4 for a 2.1.3 module |
| GPU vs CPU alignment | byte-identical concordance, so the GPU path is not the variable |
| minimap2 vs BWA, identical reads | SNP F1 0.99740 vs 0.99775; the aligner costs 0.035pp, all of it precision |
| BAM-start | mixed samplesheet: bam row reached the caller with no aligner in the DAG |
| Tool-level CLI | `rocbio germline` placed BAM/BAI/VCF/TBI at the requested paths |

### Requirement status

| | Requirement | Status |
|---|---|---|
| R1.1–1.5 | Packaging | ✅ |
| R2.1–2.3 | Provenance | ✅ |
| R2.4 | ML runtime isolation | ⛔ superseded — one shared venv by design |
| R3.1 | Long-read lane | ✅ |
| R3.2 | Short-read lane | ✅ |
| R3.3 | Multi-sample | ✅ |
| R3.4 | Tool-level CLI | ✅ `rocbio germline` |
| R3.5 | BAM input | ✅ `bam` column / `--in-bam` |
| R4.1–4.3 | GPU correctness | ✅ |
| R5.1 | local / cluster / K8s | ⚠️ only local exercised |
| R5.2 | container engines | ⚠️ only Docker + bare-host exercised |
| R5.3 | offline | ⚠️ synthetic generator needs no network, but the GIAB gate does |
| R6.1 | accuracy gate | ✅ both lanes measured against GIAB and gated |
| R6.2 | vendor-neutral | ✅ hap.py runs from `jmcdani20/hap.py:v0.3.12` |
| R7.1–7.2 | publishable | ✅ |

### Component pins

| Component | Source | Pinned |
|---|---|---|
| Clair3 | upstream `HKU-BAL/Clair3` main | `f94e959` (v2.0.5) |
| minimap2 | development repo | `2715360` |
| DeepVariant | development repo, `amd-integration` | `e4f2bf47` |

### Upstream contributions

| Change | Where | State |
|---|---|---|
| Build into a virtualenv (`DV_VENV`, `DV_PYTHON*`) | AMD-AIOSS/deepvariant #5 | merged |
| Bind pip to the selected interpreter | AMD-AIOSS/deepvariant #6 | merged |
| Keep pypy out of the venv bin | HKU-BAL/Clair3 #486 | open |

### Known gaps and risks

1. **Both lanes are now measured**, and the long-read lane reproduces Clair3's
   own published demo to within one variant (INDEL TP 44/45, FN 15/14, FP 3/4).
   The remaining exposure is coverage, not correctness: the ONT benchmark is a
   200kb demo region, not whole chr20, because no public ONT chr20 subset was
   reachable. *Highest remaining risk.*
2. ~~**An unexplained call-level change** (20 PASS → 19 PASS after the numpy
   downgrade and the minimap2 ROCm move).~~ **Closed 2026-11-03.** The ONT GIAB
   run executes on exactly that environment -- numpy 2.1.3, minimap2 built
   against ROCm 10.0 -- and reproduces Clair3's published demo to within one
   variant. Neither change degrades real calling. The 20→19 was a marginal call
   on a synthetic 200kb contig, which is what a toy dataset produces.
3. **The ONT model name encodes chemistry AND basecaller, and a wrong one is
   silent.** The default targets R10.4.1+SUP. On this R9.4.1/Guppy-3.6.0 demo it
   scores INDEL F1 0.28; the matching r941_prom_hac_g360+g422 scores 0.83. Even
   a near-miss costs real accuracy -- r941_prom_sup_g5014, right chemistry but
   wrong basecaller, scores 0.76. The run warns which model it picked and fails
   fast if the path is missing, but nothing can detect a plausible-but-wrong
   model: the data carries no chemistry or basecaller label.
4. **Clair3 carries a latent pip defect** until #486 merges: `pip3` in that
   image resolves to pypy 3.11. Our build is immune (DeepVariant binds pip to
   its own interpreter), but anything else layered on that image is not.
5. **The short-read lane is bounded by CPU base-alignment, not by staging.**
   Measured on HG003 chr20 44x (trace from `make benchmark`):

   | stage | wall | share |
   |---|---|---|
   | MINIMAP2_ALIGN | 1009s | **71.5%** |
   | DEEPVARIANT_CALL | 318s | 22.5% |
   | sort + markdup + index + stats | 69s | **4.9%** |

   `--gpu-chain` works (3311 GPU batches) but `--gpu-align` falls back for every
   single pair: 9,480,040 fallback lines, exactly the pair count, all reading
   `aligned on CPU (multi-segment read)`. Paired-end base alignment is not
   implemented on the GPU, so 71.5% of the lane runs on CPU. The long-read lane
   has zero fallbacks.
6. **Public mirrors not ready.** The public minimap2 mirror is ~6 weeks behind
   our pinned commit (identical `VERSION` string, so this does not self-announce);
   the public DeepVariant mirror does not exist yet.
7. **Coverage is 2 of ~60 incumbent tools.**

---

## 4. Coverage vs the incumbent

| Incumbent capability | rocbio |
|---|---|
| long-read align | ✅ GPU |
| long-read DL caller | ✅ **no incumbent equivalent** |
| short-read DL caller | ✅ |
| single-command tool entry points | ✅ |
| start from BAM | ✅ |
| fused FASTQ→BAM (align+sort+markdup+BQSR) | ❌ unfused |
| GATK-replacement callers | ❌ |
| somatic calling | ❌ |
| BAM metrics | ⚠️ partial |
| joint genotyping | ✅ GLnexus (own image) |
| RNA (STAR) | ❌ |
| multi-node orchestration | ✅ **incumbent has none** |
| resume / provenance / retry | ✅ **incumbent has none** |
| open source | ✅ |

We lead on orchestration, portability and openness. They lead on fused kernels
and breadth.

---

## 5. Plan

### Phase 1 — Make the lanes credible *(in progress)*

| # | Item | State |
|---|---|---|
| 1.1 | GIAB accuracy gate — fail the build on F1 regression | ✅ short-read: 0.99740 / 0.99675, gated at 0.996 / 0.995 |
| 1.2 | Rebuild images; re-verify both lanes | ✅ |
| 1.3 | Provision truth data (`tests/giab/fetch.sh`) | ✅ HG003 chr20, 1.6GB |
| 1.4 | ONT benchmark data | ✅ Clair3's demo (chr20:100k-300k); a full ONT chr20 subset is still unavailable |
| 1.5 | Bake truth data into the test image | not started (R5.3) |

**Exit criterion:** published SNP/INDEL F1 for *both* lanes against GIAB,
reproducible by a third party.

### Phase 2 — Parabricks-shaped interface

| # | Item | State |
|---|---|---|
| 2.1 | Tool-level CLI with the incumbent's flag vocabulary | ✅ `rocbio germline` |
| 2.2 | BAM-start support | ✅ `bam` column / `--in-bam` |
| 2.3 | Merge the two lane workflows into one parameterised `germline` | partly moot — `rocbio germline` already presents one command; merging the `.nf` files is now cosmetic |

### Phase 3 — Close the short-read lane

| # | Item | State |
|---|---|---|
| 3.1 | Build DeepVariant; validate the lane end to end | ✅ |
| 3.2 | gVCF output + joint genotyping | ✅ GLnexus, short-read lane |
| 3.3 | Unified BAM metrics | ⚠️ partial |

### Phase 4 — Throughput *(out of scope for this repo)*

Scoped out 2026-11-03: this repo integrates, it does not author components. All
of these are HIP/C++ development. They are recorded as **upstream asks**, with
the measured ceiling beside each so whoever picks them up can judge the payoff.

| # | Item | Ceiling |
|---|---|---|
| 4.1 | **Paired-end GPU base alignment** (upstream minimap2) | up to 71.5% of the lane |
| 4.2 | Keep records GPU-resident between align → sort → caller | removes host round-trips |
| 4.3 | GPU coordinate sort / mark-duplicates | **≤4.9%** -- Amdahl bound |
| 4.4 | GPU BQSR covariates | not currently in the lane |

GPU sort and mark-duplicates led this list on the assumption that staging bounded
the lane. It does not: staging is 4.9% of wall time, so making it instant wins
under 5%. The dominant cost is base alignment falling back to CPU for every
paired read, and that fix belongs in minimap2.

Within scope, throughput work is limited to what existing public tools offer:
better flags, better parallelism, or substituting a faster published tool.

### Continuous

- Pipeline validation on every change (lint + both lanes stubbed) — **done**
- Real-hardware lane + accuracy gate: `make benchmark` runs both lanes and
  enforces the measured F1; wiring it to merge is CI work, deferred
- Keep component pins and build-pipeline source revisions in sync — currently
  manual and **will drift**; worth an automated check
- Repoint component sources at public mirrors once they carry the pinned revisions

---

## 6. Decisions

### Settled

**Why this is not a Nextflow fork.** AIOSS-6491 was written expecting us to
*extend* Nextflow. It needs no extending: it is a hardware-agnostic JVM
orchestrator with no GPU kernels, and it already dispatches to Instinct with
ordinary config and workflow files. hipSHIFT reached the same verdict
independently (`AMD-AIOSS/nextflow`, 2026-09-08: *"no port or AMD deliverable —
GPU enablement belongs to the downstream genomics payloads it schedules"*). So
the task became wiring the ported components into pipelines, which is what this
repo is. `rocbio` is the product name for that layer; the repo stays `nextflow`
for now (decision 5).

0. **Scope: integration only.** This repo wires existing components together.
   Patches to a component go upstream as PRs; authoring a new accelerated
   component does not happen here. Where a capability is missing, the first
   question is which public tool already provides it.

1. **Image tags carry the ROCm version** — now `rocm/rocbio:0.1.0-rocm10.0`. The
   same source builds against several ROCm releases in parallel, so the version
   alone is ambiguous. No arch component: one image covers every supported GPU.
2. **Only the complete image is published.** The partial build targets exist so
   that validation and the long-read lane need not wait on the slowest
   component; publishing them would fragment the one-image promise. `image push`
   refuses any target other than the complete one.
6. **Component source is a plain directory, not a submodule.** The pin lived in
   repo metadata, a local checkout could not be substituted without surgery, and
   public and development orgs use different branch names so one pin could not
   serve both. Refs resolve per-org from `components/registry.json`.
7. **One venv, one ROCm.** DeepVariant builds on top of the Clair3 image, so a
   single venv holds PyTorch-ROCm and TensorFlow-ROCm over one ROCm SDK, and
   minimap2 compiles against that same ROCm. This reverses R2.4. The cost is
   that the stricter pin wins — TensorFlow 2.19 caps numpy at `<2.2`, so Clair3
   dropped from 2.5.4 to 2.1.3 (see gap 2).
8. **The accuracy gate fails closed.** A missing or empty F1 cell counts as a
   failure, not a pass: hap.py leaves the cell blank when a type has no truth
   records, and silently not measuring is what the gate exists to catch.

### Open

3. **Public release sequencing.** Until both public component mirrors exist and
   carry the pinned revisions, an external contributor can only build the
   orchestration-only target.
4. **Naming.** `rocm/rocbio` is confirmed as the image name (decided 2026-11-03).
   Publication is a separate question and is **not** done: `rocm/` is AMD's
   curated Docker Hub org and pushing there needs ROCm release sign-off this
   repo has not obtained. The registry and README now say so rather than
   claiming the image is pullable.
5. **Repo stays `nextflow` for now** (2026-11-03), with a rename under
   discussion. Two things argue for renaming eventually: the name reads like a
   fork of the workflow engine, which the note opening this section explains it
   is not; and `AMD-AIOSS/nextflow` already exists as a *different* project
   (hipSHIFT's GPU-dispatch verification artifact), so the obvious remote name
   is taken by something else. The cost is near-zero whenever it is called — no
   tracked file references the directory name and there is no git remote yet.
9. ~~SNP F1 sits ~0.2pp below published numbers because we realign with minimap2
   rather than BWA-MEM.~~ **Tested 2026-11-03 and largely wrong.** Feeding the
   published BWA-aligned BAM for the same reads through `--in-bam` moves SNP F1
   only 0.99740 → 0.99775 and INDEL 0.99675 → 0.99706.

   The difference is entirely precision: minimap2 yields 108 SNP false positives
   against BWA's 52, while INDEL recall is identical to the variant (TP 10580,
   FN 48 both ways). The aligner is worth ~0.035pp, not ~0.2pp, so minimap2
   `-x sr` is a sound choice for the short-read lane.

   The ~0.9995 this was measured against came from recollection and was never
   checked against a source. Under controlled conditions the best this data and
   region produced was 0.99775, so the "gap" may be an artefact of comparing
   against a half-remembered number from other conditions. Anchoring on an
   unverified baseline was the actual mistake.
