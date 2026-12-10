.. SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
.. SPDX-License-Identifier: MIT

.. meta::
   :description: genomics-toolkit is a GPU-accelerated genomics pipeline suite for AMD Instinct GPUs.
   :keywords: ROCm-LS, life sciences, genomics-toolkit on ROCm installation, install genomics-toolkit for AMD ROCm

.. _installing-genomics-toolkit:

***********************************
Installing genomics-toolkit on ROCm
***********************************

This page covers system requirements, installation, and verification for genomics-toolkit on ROCm.

genomics-toolkit is delivered as a single self-contained Docker image that bundles all tools,
models, and runtime libraries. No host-side ROCm installation is required beyond the ``amdgpu``
kernel driver.

.. note::

   genomics-toolkit requires an AMD Instinct™ GPU (MI300X, MI325X, or MI355X) with the
   ``amdgpu`` kernel driver installed on the host. ROCm 10.0 is carried inside the image.
   Install the ``amdgpu`` driver and configure GPU access per the AMD Instinct Data Center GPU
   install guide before starting.

System requirements
===================

.. list-table::
   :header-rows: 1

   * - ROCm version
     - OS
     - AMD Instinct GPU
     - Container engine
   * - 10.0.0 (included in the Docker image)
     - Ubuntu 24.04 (included in the Docker image)
     - MI300X, MI325X, or MI355X
     - Docker, Podman, Singularity, or Apptainer (or run natively inside the image)

Install genomics-toolkit using the Docker image
===============================================

1. Pull the image
-----------------

.. code-block:: bash

   IMAGE=rocm/genomics-toolkit:26.11
   docker pull "$IMAGE"

The tag is the toolkit version. The image carries ROCm 10.0 and covers every supported GPU
(gfx942 and gfx950); there is no architecture-specific tag.

2. Verify GPU access
--------------------

Confirm that ROCm, the container engine, and the GPUs are all reachable:

.. code-block:: bash

   docker run --rm --device=/dev/kfd --device=/dev/dri "$IMAGE" genomics-toolkit doctor

``genomics-toolkit doctor`` reports local ROCm, GPU, and container readiness.

3. Run a single tool
--------------------

Every component is directly invocable; no Nextflow or orchestration is required:

.. code-block:: bash

   docker run --rm --device=/dev/kfd --device=/dev/dri "$IMAGE" \
       minimap2 -ax map-ont --gpu-chain --gpu-align ref.fa reads.fq.gz > aln.sam

   docker run --rm --device=/dev/kfd --device=/dev/dri "$IMAGE" \
       run_clair3.sh --bam_fn=in.bam --ref_fn=ref.fa --platform=ont --use_gpu --output=out

4. Run the pipeline
-------------------

To run the integrated pipeline instead of invoking tools directly, use the ``genomics-toolkit germline`` subcommand's familiar flag vocabulary for the common single-sample case. ``--platform`` picks the variant-calling lane — ``ont`` or ``hifi`` routes to Clair3, ``ilmn`` routes to DeepVariant — and defaults to ``ilmn``.

.. code-block:: bash

   genomics-toolkit germline --ref GRCh38.fa \
       --in-fq HG003_R1.fq.gz HG003_R2.fq.gz \
       --out-bam HG003.bam --out-variants HG003.vcf.gz

   genomics-toolkit germline --ref GRCh38.fa --platform ont \
       --in-bam HG003.bam --out-variants HG003.vcf.gz

For multiple samples, pass a samplesheet:

.. code-block:: bash

   docker run --rm --device=/dev/kfd --device=/dev/dri "$IMAGE" \
       genomics-toolkit germline-lr --input samples.csv --fasta GRCh38.fa --outdir results

Use ``germline-lr`` for long reads and ``germline-sr`` for short reads.

Samplesheet
~~~~~~~~~~~

A samplesheet is a CSV file with one row per sample — sample name, platform, input reads or a BAM, and an optional target BED. Each row provides either ``fastq_1`` (plus ``fastq_2`` for paired-end reads) or ``bam``, never both: a ``bam`` row is treated as analysis-ready (alignment and duplicate marking are skipped) but is still sorted and indexed by the pipeline. A single samplesheet can mix both row types

.. code-block:: text

   sample,platform,fastq_1,fastq_2,bam,bed
   HG002,ont,/data/HG002.fastq.gz,,,
   HG003,ilmn,/data/HG003_R1.fq.gz,/data/HG003_R2.fq.gz,,/data/exome.bed
   HG004,ilmn,,,/data/HG004.bam,

Profiles
~~~~~~~~

Profiles select the container engine and execution backend via Nextflow's ``-profile`` flag, as a comma-separated list: one container engine and one executor, plus optional extras:

.. list-table::
   :header-rows: 1
   :widths: 20 80

   * - Kind
     - Values
   * - Container engine
     - ``docker`` ``podman`` ``singularity`` ``apptainer`` ``native``
   * - Executor
     - ``local`` ``slurm`` ``k8s``
   * - Extras
     - ``test`` ``gpu_ci`` ``debug``

Inside the image, pipelines default to ``-profile native,local`` — everything is already on
``PATH``, so there are no nested containers. Outside the image, they default to ``-profile docker,local``.

.. code-block:: bash

   nextflow run . -profile singularity,slurm --pipeline germline_lr \
       --input samples.csv --fasta GRCh38.fa \
       --slurm_gpu_partition mi300 --gpus_per_task 1

Key options
~~~~~~~~~~~
Beyond ``--input``/``--fasta``/``--outdir``, these options tune GPU usage and pipeline behavior:
.. list-table::
   :header-rows: 1
   :widths: 30 15 55

   * - Option
     - Default
     - Notes
   * - ``--gfx_arch``
     - autodetect
     - GPU architecture to target, e.g. ``gfx942`` or ``gfx950``; detected from the device
       when unset. The image is built for both.
   * - ``--gpus_per_task``
     - ``1``
     - Number of GPUs a single GPU task requests.
   * - ``--gpu_maxforks``
     - ``1``
     - Concurrent GPU tasks (the CLI sets this to the GPU count).
   * - ``--gpu_binding``
     - ``true``
     - Bind each task to distinct devices.
   * - ``--gpu_align`` / ``--gpu_call``
     - ``true``
     - Turn off for a CPU baseline, for comparison against the GPU baseline.
   * - ``--markdup``
     - ``true``
     - Duplicate marking; skipped automatically for long-read lanes.
   * - ``--joint``
     - ``false``
     - Joint genotyping of per-sample gVCFs with GLnexus; short-read lane only.
   * - ``--truth_vcf`` / ``--truth_bed``
     - —
     - Enables the hap.py accuracy gate.

Build from source
=================

Most users should pull the prebuilt image instead; build from source only when developing genomics-toolkit itself.

.. code-block:: bash

   git clone https://github.com/AMD-Ecosystem/genomics-toolkit.git
   cd genomics-toolkit

   make image              # full: components + integration layer
   make image-integration  # integration layer only (no component images needed)
   make image-shell        # interactive shell with GPUs passed through

A source build is tagged with the same name as the pulled image (``rocm/genomics-toolkit:26.11``).

Develop without the image
=========================
To iterate on the pipeline's Nextflow logic without building or pulling an image, and without needing a GPU, install a local toolchain and run the DAG with stub tasks:
.. code-block:: bash

   make tools      # local JDK 17 + Nextflow, no sudo
   make testdata   # synthetic 200 kb reference + reads
   make stub       # run the whole DAG with stub tasks
