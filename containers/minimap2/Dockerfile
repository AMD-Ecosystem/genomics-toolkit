# minimap2 with AMD GPU chaining + alignment (ROCm/HIP).
# Source: https://github.com/AMD-AIOSS/minimap2 (branch amd-integration)
ARG ROCBIO_BASE=ghcr.io/amd-aioss/rocbio:base-0.1.0
FROM ${ROCBIO_BASE} AS build

ARG GFX_ARCH=gfx950
ARG MM2_REPO=https://github.com/AMD-AIOSS/minimap2
ARG MM2_REF=amd-integration

RUN apt-get update && apt-get install -y --no-install-recommends git cmake ninja-build \
    && rm -rf /var/lib/apt/lists/*

RUN --mount=type=secret,id=gh_token \
    set -eux; \
    if [ -f /run/secrets/gh_token ]; then \
        git clone --depth 1 --branch "${MM2_REF}" \
            "https://x-access-token:$(cat /run/secrets/gh_token)@${MM2_REPO#https://}" /src/minimap2; \
    else \
        git clone --depth 1 --branch "${MM2_REF}" "${MM2_REPO}" /src/minimap2; \
    fi

WORKDIR /src/minimap2
RUN set -eux; \
    cmake -S . -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/opt/minimap2 \
        -DCMAKE_HIP_ARCHITECTURES="${GFX_ARCH}" \
        -DGPU_BACKEND=HIP \
        -DCMAKE_PREFIX_PATH=/opt/rocm; \
    cmake --build build -j"$(nproc)"; \
    cmake --install build

# ----------------------------------------------------------------------- runtime
FROM ${ROCBIO_BASE}
ARG GFX_ARCH=gfx950

COPY --from=build /opt/minimap2 /opt/minimap2
ENV PATH=/opt/minimap2/bin:$PATH

# Default GPU config consumed by `minimap2 --gpu-cfg`; overridable with
# --mm2_gpu_cfg at the pipeline level.
RUN mkdir -p /usr/share/minimap2/configs && \
    if [ -f /opt/minimap2/share/minimap2/configs/gpu_config.json ]; then \
        cp /opt/minimap2/share/minimap2/configs/gpu_config.json /usr/share/minimap2/configs/; \
    fi

RUN minimap2 --version

LABEL org.opencontainers.image.title="rocbio-minimap2" \
      rocbio.gfx_arch="${GFX_ARCH}" \
      rocbio.source="${MM2_REPO}@${MM2_REF}"
