.. SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
.. SPDX-License-Identifier: MIT

.. meta::
   :description: genomics-toolkit is a GPU-accelerated genomics pipeline suite for AMD Instinct GPUs.
   :keywords: life sciences, genomics-toolkit on ROCm installation, install genomics-toolkit for AMD ROCm

.. |nbsp| unicode:: 0xA0
   :trim:

.. _installing-genomics-toolkit:

***********************************
Installing genomics-toolkit on ROCm
***********************************

genomics-toolkit is delivered as a single self-contained Docker image that bundles all tools,
models, and runtime libraries. No host-side ROCm installation is required beyond the ``amdgpu``
kernel driver.

.. note::

   genomics-toolkit requires an AMD Instinct™ GPU (MI300X, MI325X, or MI355X)    
   with the ``amdgpu`` kernel driver installed on the host. ROCm 10.0.0 is carried inside 
   the image.                                                                
   Check `Kernel driver and firmware bundle support <https://rocm.docs.amd.com/en
   /docs-10.0.0/install/rocm.html#kernel-driver-and-firmware-bundle-support>`_   
   for the supported ``amdgpu``
   versions for your system. Then `install the amdgpu driver                     
   <https://instinct.docs.amd.com/projects/amdgpu-docs/en/docs-31.50.0/install/de
   tailed-install/package-manager/package-manager-ubuntu.html>`_ and follow the
   `configure GPU access <https://rocm.docs.amd.com/en/docs-10.0.0/install/rocm.html#conigure-permissions-for-gpu-access-i-pkgman-i-pip-i-tar-os-ubuntu-os-debian-os-rhel-os-oracle-linux-os-rocky-linux-os-sles-os-wsl>`_ instructions.

System requirements
===================

.. list-table::
   :header-rows: 1

   * - ROCm |nbsp| version
     - OS
     - AMD Instinct GPU
     - Container engine
   * - 10.0.0
     - Ubuntu 24.04
     - MI300X, MI325X, or MI355X
     - Docker, Podman, Singularity, or Apptainer (or run natively inside the image)

Install genomics-toolkit using the Docker image
===============================================

1. Pull the image
-----------------

.. code-block:: bash

   IMAGE=rocm/genomics-toolkit:26.11
   docker pull "$IMAGE"

The tag is the toolkit version. The image carries ROCm 10.0.0 and covers every supported GPU
(gfx942 and gfx950); there is no architecture-specific tag.

2. Verify GPU access
--------------------

Confirm that the GPUs are reachable:

.. code-block:: bash

   docker run --rm --device=/dev/kfd --device=/dev/dri "$IMAGE" genomics-toolkit doctor

``genomics-toolkit doctor`` reports GPU visibility and the suggested flags. Inside the image the ROCm userspace row shows as not found. ROCm is installed as a Python wheel rather than under ``/opt/rocm``. That does not affect the run.

Build from source
=================

Most users should pull the prebuilt image instead; build from source only when developing genomics-toolkit itself.

.. code-block:: bash

   git clone https://github.com/AMD-Ecosystem/genomics-toolkit.git
   cd genomics-toolkit

   make image              # full: components + integration layer
   make image-integration  # integration layer only (no component images needed)
   make image-shell        # interactive shell with GPUs passed through

``make image`` produces ``rocm/genomics-toolkit:26.11``. ``make image-integration`` produces ``rocm/genomics-toolkit:26.11-integration``.

Develop without the image
=========================
To iterate on the pipeline's Nextflow logic without building or pulling an image, and without needing a GPU, install a local toolchain and run the DAG with stub tasks:

.. code-block:: bash

   make tools      # local JDK 17 + Nextflow, no sudo
   make testdata   # synthetic 200 kb reference + reads
   make stub       # run the long-read pipeline with stub tasks
