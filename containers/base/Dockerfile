# rocbio base image: ROCm runtime + htslib toolchain + the rocbio bin/ helpers.
# Every other rocbio image FROMs this so the ROCm userspace version is pinned in
# exactly one place.
ARG ROCM_VERSION=7.2.3
ARG UBUNTU_VERSION=24.04
FROM rocm/dev-ubuntu-${UBUNTU_VERSION}:${ROCM_VERSION}-complete

ARG GFX_ARCH=gfx950
ARG SAMTOOLS_VERSION=1.21

ENV DEBIAN_FRONTEND=noninteractive \
    PATH=/opt/rocm/bin:/usr/local/bin:$PATH \
    HSA_XNACK=0 \
    PYTHONNOUSERSITE=1 \
    ROCBIO_GFX_ARCH=${GFX_ARCH}

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget bzip2 xz-utils unzip \
        build-essential autoconf automake \
        zlib1g-dev libbz2-dev liblzma-dev libcurl4-openssl-dev libssl-dev libdeflate-dev libncurses-dev \
        python3 python3-pip \
        util-linux parallel tabix pigz jq \
    && rm -rf /var/lib/apt/lists/*

# samtools/bcftools/htslib built against libdeflate - materially faster BAM IO
# than the distro packages, which is the CPU-side bottleneck of every lane here.
RUN set -eux; \
    for pkg in samtools bcftools htslib; do \
        url="https://github.com/samtools/${pkg}/releases/download/${SAMTOOLS_VERSION}/${pkg}-${SAMTOOLS_VERSION}.tar.bz2"; \
        curl -fsSL "$url" -o /tmp/${pkg}.tar.bz2; \
        mkdir -p /tmp/${pkg} && tar -xjf /tmp/${pkg}.tar.bz2 -C /tmp/${pkg} --strip-components=1; \
        cd /tmp/${pkg} && ./configure --prefix=/usr/local --with-libdeflate >/dev/null && \
        make -j"$(nproc)" >/dev/null && make install >/dev/null; \
        cd / && rm -rf /tmp/${pkg} /tmp/${pkg}.tar.bz2; \
    done; \
    ldconfig

# rocbio task helpers (rocm-exec, rocm-preflight). Nextflow also mounts bin/ from
# the project, but baking them in keeps the image usable standalone.
COPY bin/ /usr/local/bin/
RUN chmod -R +x /usr/local/bin

LABEL org.opencontainers.image.title="rocbio-base" \
      org.opencontainers.image.description="ROCm runtime + htslib toolchain for rocbio pipelines" \
      org.opencontainers.image.source="https://github.com/AMD-AIOSS/rocbio" \
      rocbio.rocm="${ROCM_VERSION}" \
      rocbio.gfx_arch="${GFX_ARCH}"

CMD ["/bin/bash"]
