.. SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
.. SPDX-License-Identifier: Apache-2.0

.. meta::
   :description: Components bundled in the genomics-toolkit on ROCm image, including versions and roles.
   :keywords: ROCm-LS, life sciences, genomics-toolkit components, genomics-toolkit on ROCm

.. _genomics-toolkit-components:

************************
Components inside
************************

The genomics-toolkit on ROCm image bundles the following components:

.. list-table::
   :header-rows: 1
   :widths: 25 15 60

   * - Component
     - Version
     - Role
   * - minimap2 (GPU-accelerated)
     - 2.31.0
     - Long- and short-read alignment; GPU-accelerated via HIP for long reads.
   * - Clair3
     - 2.0.5
     - Long-read variant caller (PacBio HiFi, ONT); uses PyTorch for ROCm for GPU inference.
   * - DeepVariant
     - 1.10.0
     - Short-read (Illumina WGS/WES) variant caller; uses TensorFlow for ROCm for GPU inference.
   * - GLnexus
     - 1.4.1
     - Joint genotyping of the per-sample gVCF files produced by DeepVariant (short-read lane only).
   * - samtools / bcftools
     - samtools 1.19.2 / bcftools 1.19
     - BAM sorting, indexing, and VCF post-processing; runs on CPU.
   * - Nextflow + pipeline scripts
     - 26.10.3
     - Orchestrates the full pipeline; the sample's platform selects the variant-calling lane.
