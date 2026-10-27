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
#     opinionated) ML runtimes. `rocbio image build` builds those first and
#     passes the resulting tags in as CLAIR3_IMAGE / DEEPVARIANT_IMAGE.
#   * minimap2 is a plain CMake project, compiled in a builder stage here.
#
# hap.py is deliberately NOT in this image: the accuracy gate must stay
# vendor-neutral, so it runs from its own upstream container.
#
# Targets:
#   --target integration  base + samtools + Nextflow + pipelines (no component
#                         images or submodules needed; what CI builds per PR)
#   --target full         the above plus every component

ARG ROCM_VERSION=7.2.3
ARG BASE_IMAGE=rocm/dev-ubuntu-24.04:7.2.3-complete
ARG BUILDER_IMAGE=rocm/dev-ubuntu-24.04:7.2.3-complete
ARG CLAIR3_IMAGE=rocbio-component/clair3:dev
ARG DEEPVARIANT_IMAGE=rocbio-component/deepvariant:dev

# ------------------------------------------------------------- build minimap2
FROM ${BUILDER_IMAGE} AS build-minimap2
ARG GFX_ARCH=gfx950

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

# Component images built from their own Dockerfiles. BuildKit prunes these
# stages when they are not referenced, so `--target integration` never pulls them.
FROM ${CLAIR3_IMAGE}      AS src-clair3
FROM ${DEEPVARIANT_IMAGE} AS src-deepvariant

# ---------------------------------------------------------------- integration
FROM ${BASE_IMAGE} AS integration

ARG GFX_ARCH=gfx950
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

ENV PATH=${ROCBIO_HOME}/bin:/opt/rocm/bin:/usr/local/bin:/usr/bin:/bin

RUN nextflow -version && samtools --version | head -1 && rocm-preflight --help >/dev/null

LABEL org.opencontainers.image.title="rocbio" \
      org.opencontainers.image.description="Self-contained ROCm genomics toolkit: components + integration pipelines" \
      org.opencontainers.image.source="https://github.com/AMD-AIOSS/rocbio" \
      rocbio.rocm="${ROCM_VERSION}" \
      rocbio.gfx_arch="${GFX_ARCH}" \
      rocbio.target="integration"

WORKDIR /work
ENTRYPOINT []
CMD ["/bin/bash"]

# ----------------------------------------------------------------------- full
FROM integration AS full
ARG GFX_ARCH=gfx950

COPY --from=build-minimap2   /opt/minimap2    /opt/minimap2

# Clair3 keeps its own venv (/opt/venv) and source tree (/opt/bin); DeepVariant
# keeps /opt/deepvariant. Separate prefixes so PyTorch-ROCm and TensorFlow-ROCm
# cannot fight over shared site-packages.
COPY --from=src-clair3       /opt/venv        /opt/venv
COPY --from=src-clair3       /opt/bin         /opt/bin
COPY --from=src-clair3       /opt/models      /opt/models
COPY --from=src-deepvariant  /opt/deepvariant /opt/deepvariant

ENV PATH=/opt/rocbio/bin:/opt/minimap2/bin:/opt/venv/bin:/opt/bin:/opt/deepvariant/bin:/opt/rocm/bin:/usr/local/bin:/usr/bin:/bin \
    CLAIR3_PATH=/opt/bin \
    CLAIR3_MODEL_DIR=/opt/models

RUN rocbio components verify

LABEL rocbio.target="full"
