# rocbio - one self-contained image with every component installed.
#
#   docker run --rm rocbio minimap2 -ax map-ont ref.fa reads.fq.gz > aln.sam
#   docker run --rm rocbio run_clair3.sh --bam_fn=... --use_gpu
#   docker run --rm rocbio rocbio germline-lr --input samples.csv --fasta ref.fa
#
# Components are not built here. Each is COPY --from'd out of the image that its
# own repo publishes, so component repos keep their release cadence while the
# end user gets a single artefact to pull, validate, sign and ship.
#
# Two build targets:
#   --target integration  base + samtools + Nextflow + pipelines  (no AMD images
#                         needed; what CI builds and tests on every PR)
#   --target full         the above plus every component           (default)

ARG ROCM_VERSION=7.2.3
ARG BASE_IMAGE=rocm/dev-ubuntu-24.04:7.2.3-complete

ARG MINIMAP2_IMAGE=ghcr.io/amd-aioss/minimap2:2.28-rocm7.2.3-gfx950
ARG MINIBWA_IMAGE=ghcr.io/amd-aioss/minibwa:0.3-rocm7.2.3-gfx950
ARG CLAIR3_IMAGE=ghcr.io/amd-aioss/clair3:2.0.3-rocm7.2.3-gfx950
ARG DEEPVARIANT_IMAGE=ghcr.io/amd-aioss/deepvariant:1.10.0-rocm7.2.3-gfx950
ARG HAPPY_IMAGE=jmcdani20/hap.py:v0.3.12

# BuildKit prunes stages the target does not depend on, so `--target integration`
# never pulls these.
FROM ${MINIMAP2_IMAGE}    AS src-minimap2
FROM ${MINIBWA_IMAGE}     AS src-minibwa
FROM ${CLAIR3_IMAGE}      AS src-clair3
FROM ${DEEPVARIANT_IMAGE} AS src-deepvariant
FROM ${HAPPY_IMAGE}       AS src-happy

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

# Nextflow launcher, with its runtime deps pre-fetched so the image works offline
# Nextflow launcher, with its runtime deps pre-fetched so the image works offline.
# The installer must be piped: run as a file it behaves as the launcher itself.
RUN cd /tmp \
    && curl -fsSL https://get.nextflow.io | NXF_VER=${NXF_VER} bash \
    && mv /tmp/nextflow /usr/local/bin/nextflow \
    && chmod 0755 /usr/local/bin/nextflow \
    && NXF_VER=${NXF_VER} nextflow -version \
    && chmod -R a+rX ${NXF_HOME}

# The integration layer itself: pipelines, helpers, CLI
COPY . ${ROCBIO_HOME}
RUN chmod +x ${ROCBIO_HOME}/bin/* ${ROCBIO_HOME}/rocbio \
    && ln -sf ${ROCBIO_HOME}/rocbio /usr/local/bin/rocbio \
    && rm -rf ${ROCBIO_HOME}/.git ${ROCBIO_HOME}/.tools ${ROCBIO_HOME}/work \
              ${ROCBIO_HOME}/results* ${ROCBIO_HOME}/.nextflow*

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

COPY --from=src-minimap2    /opt/minimap2              /opt/minimap2
COPY --from=src-minibwa     /usr/local/bin/minibwa     /opt/minibwa/bin/minibwa
COPY --from=src-clair3      /opt/clair3                /opt/clair3
COPY --from=src-clair3      /opt/models                /opt/models
COPY --from=src-clair3      /opt/pypy                  /opt/pypy
COPY --from=src-deepvariant /opt/deepvariant           /opt/deepvariant
COPY --from=src-happy       /opt/hap.py                /opt/hap.py
COPY --from=src-happy       /opt/rtg-tools             /opt/rtg-tools

# Clair3 and DeepVariant carry their own Python runtimes (PyTorch-ROCm /
# TensorFlow-ROCm). They are kept in their own prefixes rather than merged into
# the system site-packages so the two frameworks cannot fight over shared deps.
ENV PATH=/opt/rocbio/bin:/opt/minimap2/bin:/opt/minibwa/bin:/opt/clair3:/opt/clair3/bin:/opt/pypy/bin:/opt/deepvariant/bin:/opt/hap.py/bin:/opt/rtg-tools:/opt/rocm/bin:/usr/local/bin:/usr/bin:/bin \
    CLAIR3_PATH=/opt/clair3 \
    CLAIR3_MODEL_DIR=/opt/models

RUN rocbio components verify

LABEL rocbio.target="full"
