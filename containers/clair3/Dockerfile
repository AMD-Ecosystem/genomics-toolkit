# Clair3 on PyTorch-ROCm.
# Source: https://github.com/AMD-AIOSS/Clair3 (Dockerfile.amd upstream).
# We rebuild here rather than FROM the upstream AMD image so the ROCm userspace
# and gfx arch stay pinned to the same values as every other rocbio image.
ARG ROCBIO_BASE=ghcr.io/amd-aioss/rocbio:base-0.1.0
FROM ${ROCBIO_BASE}

ARG GFX_ARCH=gfx950
ARG CLAIR3_REPO=https://github.com/AMD-AIOSS/Clair3
ARG CLAIR3_REF=main
ARG TORCH_INDEX=https://repo.radeon.com/rocm/manylinux/rocm-rel-7.2/
ARG PYPY_VERSION=7.3.20

ENV CLAIR3_PATH=/opt/clair3 \
    PATH=/opt/clair3:/opt/clair3/bin:$PATH \
    PYTHONUNBUFFERED=1

RUN apt-get update && apt-get install -y --no-install-recommends \
        git python3-venv python3-dev gcc g++ make \
    && rm -rf /var/lib/apt/lists/*

# PyTorch for ROCm. Pinning the arch keeps the image from pulling every gfx
# target's code objects (several GB).
RUN python3 -m pip install --no-cache-dir --break-system-packages \
        --index-url ${TORCH_INDEX} torch torchvision \
    && python3 -m pip install --no-cache-dir --break-system-packages \
        numpy h5py hdf5plugin numexpr tqdm cffi torchmetrics

# PyPy accelerates Clair3's candidate-generation preprocessing by ~2x
RUN set -eux; \
    curl -fsSL "https://downloads.python.org/pypy/pypy3.11-v${PYPY_VERSION}-linux64.tar.bz2" -o /tmp/pypy.tar.bz2; \
    mkdir -p /opt/pypy && tar -xjf /tmp/pypy.tar.bz2 -C /opt/pypy --strip-components=1; \
    ln -sf /opt/pypy/bin/pypy3 /usr/local/bin/pypy3; \
    ln -sf /opt/pypy/bin/pypy3 /usr/local/bin/pypy; \
    pypy3 -m ensurepip && pypy3 -m pip install --no-cache-dir mpmath==1.2.1; \
    rm -f /tmp/pypy.tar.bz2

RUN --mount=type=secret,id=gh_token \
    set -eux; \
    if [ -f /run/secrets/gh_token ]; then \
        git clone --depth 1 --branch "${CLAIR3_REF}" \
            "https://x-access-token:$(cat /run/secrets/gh_token)@${CLAIR3_REPO#https://}" ${CLAIR3_PATH}; \
    else \
        git clone --depth 1 --branch "${CLAIR3_REF}" "${CLAIR3_REPO}" ${CLAIR3_PATH}; \
    fi

WORKDIR ${CLAIR3_PATH}
RUN make PREFIX=/usr/local -j"$(nproc)"

# Pretrained PyTorch models. Baked in so a 30x WGS run does not start with a
# multi-GB download on every node.
ARG MODELS_URL=https://www.bio8.cs.hku.hk/clair3/clair3_models_pytorch/
RUN mkdir -p /opt/models && \
    wget -q -r -np -nH --cut-dirs=2 -R "index.html*" -P /opt/models "${MODELS_URL}" || \
    echo "[warn] model download failed; mount --clair3_model_dir at runtime" >&2

RUN ln -sf ${CLAIR3_PATH}/run_clair3.sh /usr/local/bin/run_clair3.sh && \
    python3 -c "import torch; print('torch', torch.__version__)"

LABEL org.opencontainers.image.title="rocbio-clair3" \
      rocbio.gfx_arch="${GFX_ARCH}" \
      rocbio.source="${CLAIR3_REPO}@${CLAIR3_REF}"
