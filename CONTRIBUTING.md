General process
---------------

* Fork [AMD-Ecosystem/genomics-toolkit](https://github.com/AMD-Ecosystem/genomics-toolkit).
* Make your changes on a topic branch.
* Validate on at least one supported AMD Instinct™ GPU, then open a pull request.

Changes to a **component** ([minimap2](https://github.com/AMD-Ecosystem/minimap2), [DeepVariant](https://github.com/AMD-Ecosystem/google-deepvariant)) belong to that component's repository. Changes to **Clair3** belong upstream at [HKU-BAL/Clair3](https://github.com/HKU-BAL/Clair3), and 
changes to **Nextflow** belong upstream at [nextflow-io/nextflow](https://github.com/nextflow-io/nextflow). This repository carries the integration layer, not component or orchestrator source.

AMD ROCm requirements for a contribution
----------------------------------------

* Validate on at least one supported AMD Instinct GPU (`gfx942` or `gfx950`).
* Run the pipeline end to end and confirm it still produces a VCF, with GPU alignment and GPU calling
  enabled.
* Where accuracy could be affected, run the `hap.py` gate against a GIAB truth set and confirm no
  regression.
* Ensure that your changes do not introduce regressions in the documented test suite.
* **Do not commit measured performance numbers to the repository.** Results
  belong on the release performance page. The one exception is the accuracy baselines the benchmark gate enforces
  (`tests/giab/benchmark.sh`); change them only together with the measurement that justifies it.

Developing and testing
----------------------

Use the following make commands for development and testing:

```bash
make tools        # local JDK 17 + Nextflow, no sudo
make doctor       # report local ROCm / GPU / container readiness
make testdata     # synthetic 200 kb reference + reads
make stub         # run the whole DAG with stub tasks
make test         # unit tests: CLI, gpu-exec and the Groovy helpers (no GPU)
make smoke        # long-read lane end to end on synthetic reads
make smoke-sr     # short-read lane and joint genotyping on synthetic reads
make benchmark    # both lanes against GIAB; enforces the recorded F1
make image-integration   # integration layer only; no component images needed
```

`make image-integration` builds the orchestration layer without access to the component images.
The release pipeline builds the full image and runs the unit tests, both lanes end to end and the GIAB accuracy gates on AMD Instinct GPUs.
