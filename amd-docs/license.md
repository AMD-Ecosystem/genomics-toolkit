% SPDX-FileCopyrightText: Copyright (C) 2026 Advanced Micro Devices, Inc. All rights reserved.
% SPDX-License-Identifier: Apache-2.0

# License

The AMD-contributed artefacts in this repository are licensed under MIT.

## Attribution

| Item | Detail |
|---|---|
| AMD copyright | Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved. |
| AMD artefacts licence | MIT (`LICENSE.txt`) |

## Third-party components

| Component | Role | Licence |
|---|---|---|
| Nextflow | Workflow orchestrator — used unmodified; its launcher is installed in the image | Apache-2.0 |
| minimap2 | GPU aligner, both lanes (HIP chain+align for long reads, `-x sr` for Illumina) | MIT |
| Clair3 | Variant caller, long-read lane — upstream `HKU-BAL/Clair3` `v2.0.5`, no AMD fork | BSD-3-Clause |
| DeepVariant | Variant caller, short-read lane | BSD-3-Clause |
| GLnexus | Joint genotyping | Apache-2.0 |
| samtools / bcftools | Alignment and variant file handling | MIT/Expat (bcftools is dual-licensed MIT/Expat or GPL-3.0) |
| PyTorch | Runtime for Clair3 | BSD-3-Clause |
| TensorFlow | Runtime for DeepVariant | Apache-2.0 |
| OpenJDK 17 | Java runtime for Nextflow | GPL-2.0 with Classpath Exception |
| GNU parallel | Used by DeepVariant's launcher to run its shards | GPL-3.0-or-later |
| hap.py | Accuracy gate vs GIAB — runs from its own upstream container, not this image | BSD-2-Clause |

Upstream LICENSE and NOTICE files are preserved unchanged. The repository's own artefacts are
MIT, and the earlier statement that all components are Category 1 licences covered the
repository. **The image, unlike the repository, contains GPL components**: GNU parallel
(GPL-3.0-or-later), OpenJDK (GPL-2.0 with Classpath Exception) and Ubuntu base packages,
alongside the ROCm libraries under their own licences. **The OSRB category for the image needs
to be confirmed before it is published**, and approval re-run before bundling any further
GPL-3 component.
