# minibwa (short-read aligner, lh3) with AMD Instinct enablement.
# Source: https://github.com/AMD-AIOSS/miniBWA (branch amd-integration-0.3)
ARG ROCBIO_BASE=ghcr.io/amd-aioss/rocbio:base-0.1.0
FROM ${ROCBIO_BASE} AS build

ARG GFX_ARCH=gfx950
ARG MBWA_REPO=https://github.com/AMD-AIOSS/miniBWA
ARG MBWA_REF=amd-integration-0.3

RUN apt-get update && apt-get install -y --no-install-recommends git libomp-dev \
    && rm -rf /var/lib/apt/lists/*

RUN --mount=type=secret,id=gh_token \
    set -eux; \
    if [ -f /run/secrets/gh_token ]; then \
        git clone --depth 1 --branch "${MBWA_REF}" \
            "https://x-access-token:$(cat /run/secrets/gh_token)@${MBWA_REPO#https://}" /src/minibwa; \
    else \
        git clone --depth 1 --branch "${MBWA_REF}" "${MBWA_REPO}" /src/minibwa; \
    fi

WORKDIR /src/minibwa
RUN make -j"$(nproc)" GPU_ARCH="${GFX_ARCH}" && install -m 0755 minibwa /usr/local/bin/minibwa

# ----------------------------------------------------------------------- runtime
FROM ${ROCBIO_BASE}
ARG GFX_ARCH=gfx950

COPY --from=build /usr/local/bin/minibwa /usr/local/bin/minibwa
RUN minibwa 2>&1 | head -3 || true

LABEL org.opencontainers.image.title="rocbio-minibwa" \
      rocbio.gfx_arch="${GFX_ARCH}"
