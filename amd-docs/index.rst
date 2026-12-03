.. SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
.. SPDX-License-Identifier: Apache-2.0

.. meta::
  :description: Genomics Toolkit on ROCm documentation.
  :keywords: ROCm-LS, life sciences, Genomics Toolkit for AMD ROCm documentation, AMD Genomics Toolkit

.. _index:

**********************************
Genomics Toolkit on ROCm documentation
**********************************

Genomics Toolkit is a GPU-accelerated genomics pipeline suite that runs a complete secondary
analysis workflow — from raw FASTQ reads through alignment, variant calling, and joint
genotyping to a final VCF. All compute-intensive stages run on AMD Instinct™ GPUs via ROCm.

The pipeline integrates GPU-accelerated minimap2 for alignment and GPU-accelerated variant
callers to deliver a fully AMD-native secondary analysis path, orchestrated by Nextflow:

.. code-block:: text

   FASTQ reads
       │
       ▼
   minimap2 (GPU) ──► SAM/BAM
       │
       ▼
   samtools sort/index (CPU)
       │
       ├──► Clair3 (GPU)  ──► gVCF   ─┐
       │    (long-read)                │
       │                               ├──► GLnexus ──► joint VCF
       └──► DeepVariant (GPU) ──► gVCF ─┘
            (short-read)

Genomics Toolkit on ROCm includes the following key features:

- **Full secondary analysis on AMD Instinct™ GPUs:** Runs the complete FASTQ-to-VCF pipeline
  — alignment, variant calling, and joint genotyping — on AMD Instinct™ GPUs via ROCm.

- **Single self-contained container:** All tools, models, and runtime libraries are bundled
  in one Docker image, with no host-side ROCm installation required beyond the ``amdgpu``
  kernel driver.

- **Two variant-calling lanes:** Supports long-read calling via Clair3 on ROCm and
  short-read calling via DeepVariant on ROCm, selectable by Nextflow profile.

- **GPU-accelerated alignment:** Uses AMD GPU-accelerated minimap2 for fast alignment of
  long and short reads before variant calling.

What is inside
==============

.. list-table::
   :header-rows: 1
   :widths: 25 15 60

   * - Component
     - Version
     - Role
   * - minimap2 (GPU-accelerated)
     - 2.31.0
     - Short- and long-read alignment; GPU-accelerated via HIP.
   * - Clair3
     - v2.0.5
     - Long-read variant caller (PacBio HiFi, ONT); uses PyTorch on ROCm for GPU inference.
   * - DeepVariant
     - 1.10.0
     - Short-read (Illumina WGS/WES) variant caller; uses TensorFlow on ROCm for GPU inference.
   * - GLnexus
     - v1.4.1
     - Joint genotyping of gVCF files produced by Clair3 or DeepVariant.
   * - samtools / bcftools
     - (bundled)
     - BAM sorting, indexing, and VCF post-processing; runs on CPU.
   * - Nextflow + pipeline scripts
     - (bundled)
     - Orchestrates the full pipeline; select the variant caller lane with a Nextflow profile.

The code is open and hosted at `<https://github.com/AMD-Ecosystem/genomics-toolkit>`_.

The documentation is structured as follows:

.. grid:: 2
  :gutter: 3

  .. grid-item-card:: Install

    * :doc:`install/installation`

  .. grid-item-card:: Reference

    * :doc:`reference/supported-features-limitations`
    * `Genomics Toolkit upstream documentation <https://github.com/AMD-Ecosystem/genomics-toolkit>`_

  .. grid-item-card:: Related content

    * `Genomics Toolkit on ROCm blog <https://TODO-genomics-toolkit-blog>`_

  .. grid-item-card:: About

    * :doc:`license`
