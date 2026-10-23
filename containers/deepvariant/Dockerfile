# DeepVariant on TensorFlow-ROCm.
#
# DeepVariant's build is a large Bazel tree; rather than reproduce it, we FROM
# the AMD-AIOSS ROCm image (built from Dockerfile.rocm on amd-integration) and
# layer the rocbio task helpers on top. Swap ROCBIO_DV_UPSTREAM to pin a digest.
ARG ROCBIO_DV_UPSTREAM=ghcr.io/amd-aioss/deepvariant:rocm-latest
FROM ${ROCBIO_DV_UPSTREAM}

ARG GFX_ARCH=gfx950

ENV PATH=/opt/deepvariant/bin:/opt/rocm/bin:$PATH \
    PYTHONNOUSERSITE=1 \
    ROCBIO_GFX_ARCH=${GFX_ARCH}

USER root
RUN apt-get update && apt-get install -y --no-install-recommends \
        util-linux tabix pigz jq python3 \
    && rm -rf /var/lib/apt/lists/*

COPY bin/ /usr/local/bin/
RUN chmod -R +x /usr/local/bin

RUN /opt/deepvariant/bin/run_deepvariant --helpshort >/dev/null 2>&1 || true

LABEL org.opencontainers.image.title="rocbio-deepvariant" \
      rocbio.gfx_arch="${GFX_ARCH}" \
      rocbio.source="https://github.com/AMD-AIOSS/deepvariant@amd-integration"
