.. SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
.. SPDX-License-Identifier: MIT

.. meta::
  :description: genomics-toolkit on ROCm documentation.
  :keywords: ROCm-LS, life sciences, genomics-toolkit for AMD ROCm documentation, AMD genomics-toolkit

.. _index:

**************************************
genomics-toolkit on ROCm documentation
**************************************

.. important::

  genomics-toolkit on ROCm is in an early access state. Running production workloads with the component is not recommended.

genomics-toolkit is a GPU-accelerated genomics pipeline suite that runs a complete secondary
analysis workflow—from raw FASTQ reads through alignment, variant calling, and joint
genotyping to a final VCF. Long-read alignment (`minimap2 <https://rocm.docs.amd.com/projects/minimap2/en/docs-26.11/>`_) and variant calling (Clair3 in the long-read lane,
`DeepVariant <https://rocm.docs.amd.com/projects/deepvariant/en/docs-26.11/>`_ in the short-read lane) run on AMD Instinct™ GPUs via ROCm.

The pipeline integrates GPU-accelerated minimap2 for alignment and GPU-accelerated variant
callers to deliver a fully AMD-native secondary analysis path, orchestrated by Nextflow:

.. code-block:: text

   FASTQ --> minimap2-GPU (map-ont | map-hifi) --> sort -------------> Clair3-ROCm      --> VCF   (long read)
   FASTQ --> minimap2 (-x sr)                  --> sort/markdup -----> DeepVariant-ROCm --> VCF   (short read)
                                                                \--> hap.py vs GIAB --> F1 accuracy gate

Platform (``ont``, ``hifi``, ``ilmn``) selects the lane, the minimap2 preset, the Clair3 model,
and the DeepVariant model type automatically.

genomics-toolkit on ROCm includes the following key features:

- **Full secondary analysis on AMD Instinct GPUs:** Runs the complete FASTQ-to-VCF pipeline, with
  long-read alignment and variant calling on AMD Instinct GPUs via ROCm.

- **Single self-contained container:** All tools, models, and runtime libraries are bundled
  in one Docker image, with no host-side ROCm installation required beyond the ``amdgpu``
  kernel driver.

- **Two variant-calling lanes:** Supports long-read calling via Clair3 on ROCm and
  short-read calling via DeepVariant on ROCm, selected by the sample's platform
  (``ont`` or ``hifi`` for Clair3, ``ilmn`` for DeepVariant).

- **GPU-accelerated alignment:** Uses AMD GPU-accelerated minimap2 for long-read alignment;
  short reads are aligned with minimap2's ``sr`` preset on the CPU.

The code is open and hosted at `<https://github.com/AMD-Ecosystem/genomics-toolkit>`_.

The documentation is structured as follows:

.. grid:: 2
  :gutter: 3

  .. grid-item-card:: Install

    * :doc:`install/installation`

  .. grid-item-card:: Reference

    * :doc:`reference/components`
    * :doc:`reference/supported-features-limitations`

  .. grid-item-card:: How to

    * :doc:`Run genomics-toolkit <howto/run-genomics-toolkit>`

To contribute to genomics-toolkit on ROCm, refer to
`Contributing to genomics-toolkit on ROCm <https://github.com/AMD-Ecosystem/genomics-toolkit/blob/amd-develop/CONTRIBUTING.md>`_.

You can find licensing information on the
:doc:`Licensing <license>` page.
