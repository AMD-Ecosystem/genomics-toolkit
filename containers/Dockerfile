# rocbio - one self-contained image with every component installed.
#
#   docker run --rm rocbio minimap2 -ax map-ont ref.fa reads.fq.gz > aln.sam
#   docker run --rm rocbio run_clair3.sh --bam_fn=... --use_gpu
#   docker run --rm rocbio rocbio germline-lr --input samples.csv --fasta ref.fa
#
# Component SOURCE comes from the git submodules under components/src, so the
# exact commit behind every binary is recorded in this repo's history.
#
# Two strategies, by component:
#   * Clair3 and DeepVariant ship their own Dockerfiles and own their (large,
#     opinionated) ML runtimes, each bringing its own ROCm via pip wheels.
#     `rocbio image build` builds those FROM SOURCE first and passes the tags in.
#   * minimap2 is a plain CMake project, compiled in a builder stage here.
#
# Every component is built from the pinned submodule source. We deliberately do
# NOT consume the prebuilt images the component pipelines publish: there is no
# agreed contract yet for how a downstream image should pick those up. Revisit
# once that exists -- the CLAIR3_IMAGE/DEEPVARIANT_IMAGE args below are the
# seam, so switching costs one build-arg.
#
# The base is plain Ubuntu, not a ROCm image: minimap2 needs only ~670MB of
# HIP runtime (measured), and the ML components carry their own ROCm. Pulling
# rocm/dev-ubuntu (>30GB) would add nothing.
#
# hap.py is deliberately NOT here: the accuracy gate must stay vendor-neutral,
# so it runs from its own upstream container.
#
# Targets:
#   integration  base + samtools + Nextflow + pipelines. No submodules or
#                component images needed; what CI builds on every PR.
#   lr           + minimap2 + Clair3  -> the long-read lane, end to end
#   full         + DeepVariant        -> both lanes

ARG ROCM_VERSION=7.2.3
ARG BASE_IMAGE=ubuntu:24.04
# Must provide /opt/rocm with hipcc; only used to compile and to source the
# HIP runtime libraries.
ARG BUILDER_IMAGE=rocm/dev-ubuntu-24.04:7.2.3
ARG CLAIR3_IMAGE=rocbio-component/clair3:gfx942_gfx950
ARG DEEPVARIANT_IMAGE=rocbio-component/deepvariant:gfx942_gfx950

# ------------------------------------------------------------- build minimap2
FROM ${BUILDER_IMAGE} AS build-minimap2
# ';'-separated list: CI builds one image covering every supported target
ARG GFX_ARCH="gfx942;gfx950"

RUN apt-get update && apt-get install -y --no-install-recommends \
        build-essential cmake ninja-build zlib1g-dev git \
    && rm -rf /var/lib/apt/lists/*

COPY components/src/minimap2 /src/minimap2
WORKDIR /src/minimap2

# -DGPU=AMD selects the HIP backend; -DGPUARCH pins the code-object target.
RUN cmake -S . -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DGPU=AMD \
        -DGPUARCH=${GFX_ARCH} \
        -DCMAKE_INSTALL_PREFIX=/opt/minimap2 \
    && cmake --build build -j"$(nproc)" \
    && cmake --install build \
    && /opt/minimap2/bin/minimap2 --version

# on PATH so this stage is also usable as a standalone minimap2 image
ENV PATH=/opt/minimap2/bin:${PATH} \
    MINIMAP2_GPU_CFG=/opt/minimap2/share/minimap2/configs/gpu_config.json

# BuildKit prunes stages the target does not depend on, so `--target integration`
# never pulls these.
FROM ${CLAIR3_IMAGE}      AS src-clair3
FROM ${DEEPVARIANT_IMAGE} AS src-deepvariant

# ---------------------------------------------------------------- integration
FROM ${BASE_IMAGE} AS integration

ARG GFX_ARCH="gfx942;gfx950"
ARG ROCM_VERSION
ARG NXF_VER=26.10.3

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    PYTHONNOUSERSITE=1 \
    ROCBIO_IN_CONTAINER=1 \
    ROCBIO_GFX_ARCH=${GFX_ARCH} \
    ROCBIO_HOME=/opt/rocbio \
    NXF_HOME=/opt/nextflow \
    JAVA_HOME=/usr/lib/jvm/java-17-openjdk-amd64

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget bzip2 xz-utils unzip procps \
        python3 python3-pip \
        openjdk-17-jre-headless \
        samtools bcftools tabix \
        util-linux parallel pigz jq bc \
    && rm -rf /var/lib/apt/lists/*

# The installer must be piped: run as a file it behaves as the launcher itself.
RUN cd /tmp \
    && curl -fsSL https://get.nextflow.io | NXF_VER=${NXF_VER} bash \
    && mv /tmp/nextflow /usr/local/bin/nextflow \
    && chmod 0755 /usr/local/bin/nextflow \
    && NXF_VER=${NXF_VER} nextflow -version \
    && chmod -R a+rX ${NXF_HOME}

# The integration layer: pipelines, helpers, CLI. Component source is dropped
# afterwards - only the built artefacts belong in the final image.
COPY . ${ROCBIO_HOME}
RUN rm -rf ${ROCBIO_HOME}/components/src ${ROCBIO_HOME}/.git ${ROCBIO_HOME}/.tools \
    && chmod +x ${ROCBIO_HOME}/bin/* ${ROCBIO_HOME}/rocbio \
    && ln -sf ${ROCBIO_HOME}/rocbio /usr/local/bin/rocbio

ENV PATH=${ROCBIO_HOME}/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

RUN nextflow -version && samtools --version | head -1 && rocm-preflight --help >/dev/null

LABEL org.opencontainers.image.title="rocbio" \
      org.opencontainers.image.description="Self-contained ROCm genomics toolkit: components + integration pipelines" \
      org.opencontainers.image.source="https://github.com/AMD-Ecosystem/rocbio" \
      rocbio.rocm="${ROCM_VERSION}" \
      rocbio.gfx_arch="${GFX_ARCH}"

WORKDIR /work
ENTRYPOINT []
CMD ["/bin/bash"]

# ------------------------------------------------------------- long-read lane
FROM integration AS lr
ARG GFX_ARCH="gfx942;gfx950"

RUN apt-get update && apt-get install -y --no-install-recommends \
        libdrm2 libdrm-amdgpu1 libnuma1 libelf1 zlib1g \
        libgomp1 libbz2-1.0 liblzma5 libcurl4 libssl3 libdeflate0 \
        g++ \
    && rm -rf /var/lib/apt/lists/*

# COPY --from brings files but NOT the apt packages the source image installed.
# libgomp1 (torch), g++ (MIOpen JIT-compiles kernels at runtime) and the htslib
# runtime libs all come from Clair3's own Dockerfile and must be re-declared.
COPY --from=build-minimap2 /opt/minimap2 /opt/minimap2

# Exactly the HIP runtime minimap2 links against - ~670MB, versus >20GB for a
# full /opt/rocm. comgr + LLVM are required for code-object loading at init.
COPY --from=build-minimap2 /opt/rocm/lib/libamdhip64.so*            /opt/rocm/lib/
COPY --from=build-minimap2 /opt/rocm/lib/libhsa-runtime64.so*       /opt/rocm/lib/
COPY --from=build-minimap2 /opt/rocm/lib/librocprofiler-register.so* /opt/rocm/lib/
COPY --from=build-minimap2 /opt/rocm/lib/libamd_comgr.so*           /opt/rocm/lib/
COPY --from=build-minimap2 /opt/rocm/lib/llvm/lib/libLLVM.so*       /opt/rocm/lib/llvm/lib/

# ldconfig rather than LD_LIBRARY_PATH: the ML components bundle their own,
# newer ROCm inside their venvs, and LD_LIBRARY_PATH would shadow it.
RUN printf '/opt/rocm/lib\n/opt/rocm/lib/llvm/lib\n' > /etc/ld.so.conf.d/rocm.conf \
    && ldconfig

# Clair3 keeps its own venv (/opt/venv) and source tree (/opt/bin), with models
# under /opt/models. Separate prefixes so PyTorch-ROCm and TensorFlow-ROCm
# cannot fight over shared site-packages.
COPY --from=src-clair3 /opt/venv   /opt/venv
COPY --from=src-clair3 /opt/bin    /opt/bin
COPY --from=src-clair3 /opt/models /opt/models

ENV PATH=/opt/rocbio/bin:/opt/minimap2/bin:/opt/venv/bin:/opt/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin \
    CLAIR3_PATH=/opt/bin \
    CLAIR3_MODEL_DIR=/opt/models \
    MIOPEN_USER_DB_PATH=/tmp/miopen \
    MIOPEN_CUSTOM_CACHE_DIR=/tmp/miopen

# Clair3's pileup Bi-LSTM JIT-compiles through MIOpen on first run, so the cache
# must be writable even when the image runs read-only or as a non-root user.
RUN mkdir -p /tmp/miopen && chmod 1777 /tmp/miopen

RUN rocbio components verify minimap2 clair3 samtools

LABEL rocbio.target="lr"

# ----------------------------------------------------------------------- full
FROM lr AS full
ARG GFX_ARCH="gfx942;gfx950"

COPY --from=src-deepvariant /opt/deepvariant /opt/deepvariant

# DeepVariant keeps its runtime in the SYSTEM dist-packages and expects a global
# LD_LIBRARY_PATH into its own ROCm SDK wheels. Both would collide with Clair3,
# so relocate them under /opt/deepvariant and set the environment per-process in
# wrapper shims instead. Children inherit the exported vars, so wrapping the
# entrypoints is enough.
COPY --from=src-deepvariant /usr/local/lib/python3.12/dist-packages /opt/deepvariant/python
COPY --from=src-deepvariant /opt/conda/envs/bio /opt/conda/envs/bio

# Both components hardcode /opt/models, and run_deepvariant.py maps model_type to
# /opt/models/<type> with no override. The two model-name sets are disjoint, so
# they merge; the guard below fails the build if that ever stops being true
# rather than letting one silently shadow the other.
COPY --from=src-deepvariant /opt/models /opt/models
COPY --from=src-deepvariant /opt/smallmodels /opt/smallmodels
RUN set -eux; \
    for m in ont hifi ilmn; do \
        [ -d "/opt/models/${m}" ] || { echo "Clair3 model '${m}' lost in merge"; exit 1; }; \
    done; \
    for m in wgs wes pacbio ont_r104; do \
        [ -d "/opt/models/${m}" ] || { echo "DeepVariant model '${m}' lost in merge"; exit 1; }; \
    done

RUN set -eux; \
    mkdir -p /opt/deepvariant/wrappers; \
    dvpy=/opt/deepvariant/python; \
    for t in run_deepvariant make_examples call_variants postprocess_variants \
             vcf_stats_report show_examples; do \
        [ -e "/opt/deepvariant/bin/${t}" ] || continue; \
        { echo '#!/bin/bash'; \
          echo "export PYTHONPATH=${dvpy}\${PYTHONPATH:+:\$PYTHONPATH}"; \
          echo "export LD_LIBRARY_PATH=${dvpy}/_rocm_sdk_core/lib:${dvpy}/_rocm_sdk_core/lib/rocm_sysdeps/lib:${dvpy}/_rocm_sdk_libraries/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"; \
          echo 'export PATH=/opt/conda/envs/bio/bin:$PATH'; \
          echo "exec /opt/deepvariant/bin/${t} \"\$@\""; \
        } > "/opt/deepvariant/wrappers/${t}"; \
        chmod +x "/opt/deepvariant/wrappers/${t}"; \
    done; \
    ls /opt/deepvariant/wrappers

ENV PATH=/opt/rocbio/bin:/opt/minimap2/bin:/opt/venv/bin:/opt/bin:/opt/deepvariant/wrappers:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

RUN rocbio components verify

LABEL rocbio.target="full"
