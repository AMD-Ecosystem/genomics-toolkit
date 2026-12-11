.. SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
.. SPDX-License-Identifier: MIT

.. meta::
   :description: Supported features and limitations of genomics-toolkit on ROCm, including GPU-accelerated components, pipelines, and execution surfaces.
   :keywords: ROCm-LS, life sciences, genomics-toolkit on ROCm supported features, genomics-toolkit limitations

.. _genomics-toolkit-features:

**********************************
Supported features and limitations
**********************************

This page describes the pipelines, GPU-accelerated components, and execution surfaces supported
by genomics-toolkit on ROCm. It also lists the features that are not supported and some known issues.

Pipelines
=========
genomics-toolkit provides two variant-calling pipelines, selected via ``--pipeline``, plus joint genotyping and an accuracy gate that build on their output. For each, the table gives the platform it supports, its data path through the toolkit, and its current status:

.. list-table::
   :header-rows: 1
   :widths: 20 15 45 20

   * - Pipeline
     - Platform
     - Path
     - Status
   * - ``germline_lr``
     - ``ont``, ``hifi``
     - FASTQ → minimap2-GPU (``map-ont`` / ``map-hifi``) → sort → Clair3-ROCm → VCF
     - Supported
   * - ``germline_sr``
     - ``ilmn``
     - FASTQ → minimap2 (``-x sr``) → sort / markdup → DeepVariant-ROCm → VCF
     - Supported
   * - Joint genotyping
     - ``ilmn``
     - Per-sample DeepVariant gVCF → GLnexus → joint VCF
     - Supported for the short-read pipeline only
   * - Accuracy gate
     - any
     - Called VCF → hap.py vs GIAB truth → F1
     - Supported (runs from the upstream hap.py container)

The ``--pipeline`` values above use underscores (Nextflow convention). The
``genomics-toolkit`` CLI shorthand uses dashes (``germline-lr``, ``germline-sr``).
A samplesheet row may supply FASTQ or an
analysis-ready BAM. BAM rows skip alignment and duplicate marking but are still sorted and
indexed. Both kinds may appear in one samplesheet.

GPU-accelerated components
==========================

.. list-table::
   :header-rows: 1
   :widths: 35 15 50

   * - Component
     - GPU
     - Role
   * - minimap2
     - Yes (HIP)
     - Aligner for both lanes — GPU chaining and alignment for long reads, ``-x sr`` for
       Illumina.
   * - Clair3
     - Yes (PyTorch for ROCm)
     - Long-read variant calling.
   * - DeepVariant
     - Yes (TensorFlow for ROCm)
     - Short-read variant calling.
   * - GLnexus, samtools, bcftools, hap.py
     - No
     - Joint genotyping, file handling, accuracy gate.

Execution surfaces
==================

An execution surface is a container runtime, executor, or scheduler that genomics-toolkit can run under. The table below shows how each surface requests AMD GPUs and its validation status. Each GPU task declares its need with Nextflow's vendor-neutral accelerator directive, and the executor or container engine provides the devices as shown below. All surfaces run on unmodified Nextflow.

.. list-table::
   :header-rows: 1
   :widths: 25 45 30

   * - Surface
     - How AMD GPUs are requested
     - Status
   * - ``accelerator`` directive
     - Vendor-neutral; maps to ``amd.com/gpu`` (Kubernetes) or ``--gres=gpu:N`` (SLURM)
     - Validated on silicon — gfx942 and gfx950
   * - Native host ROCm
     - Payload runs on the host ROCm stack, no container; the in-image default
     - Validated on silicon — gfx942 and gfx950
   * - SLURM executor
     - ``--slurm_gpu_partition`` plus ``--gres=gpu:N``
     - Validated on silicon — gfx942 and gfx950
   * - Docker / Podman
     - ``--device=/dev/kfd --device=/dev/dri --group-add video``
     - Supported
   * - Singularity / Apptainer
     - ``--rocm`` binds the ROCm devices and libraries
     - Supported
   * - Kubernetes executor
     - ``amd.com/gpu`` via the AMD GPU device plugin
     - Not validated in this release

GPU scheduling is controlled by ``--gpus_per_task``, ``--gpu_maxforks``, ``--gpu_binding``
(binds each task to distinct devices), and ``--gpu_lock_dir`` for shared nodes. Set both ``--gpu_align`` 
and ``--gpu_call`` to ``false`` to establish a CPU baseline for comparing CPU and GPU execution times.

Unsupported features
====================

- miniBWA
- omp-bowtie2
- Joint genotyping of long-read samples
- Trio, somatic, and pangenome-aware DeepVariant
- Kubernetes execution

Known issues
============

- **Guava CVE-2026-102554 in the bundled Nextflow:** The image ships Nextflow 26.10.3, whose
  distribution JAR bundles Guava 33.0.0-jre. That Guava version is affected by
  `CVE-2026-102554 <https://avd.aquasec.com/nvd/cve-2026-102554>`_ (denial of service during
  Java deserialization; fixed in Guava 33.7.2). Nextflow is used unmodified, so the JAR is
  not repackaged.

- **Containers run as root by default:** The image sets no non-root default user, so running
  the image directly with ``docker run`` — including the ``genomics-toolkit`` launcher's own
  invocations — executes as root inside the container. Pipeline tasks are not affected:
  ``nextflow.config`` sets ``docker.runOptions = '-u $(id -u):$(id -g)'``, so each task
  container runs as the invoking user's UID and GID, and output files are owned by that user.
  To run the image directly as a non-root user, pass ``-u $(id -u):$(id -g)`` to ``docker run``,
  together with ``--group-add`` for the numeric ``/dev/kfd`` and ``/dev/dri`` GIDs so GPU access
  is preserved (group names such as ``render`` do not resolve, as the image has no matching
  ``/etc/group`` entry). A non-root default user is planned for a future release.
