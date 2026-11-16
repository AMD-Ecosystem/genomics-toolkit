# MIT License
#
# Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved.
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.

# genomics-toolkit - one self-contained image with every component installed.
#
#   docker run --rm genomics-toolkit minimap2 -ax map-ont ref.fa reads.fq.gz > aln.sam
#   docker run --rm genomics-toolkit run_clair3.sh --bam_fn=... --use_gpu
#   docker run --rm genomics-toolkit genomics-toolkit germline-lr --input samples.csv --fasta ref.fa
#
# Component SOURCE comes from the git submodules under components/src, so the
# exact commit behind every binary is recorded in this repo's history.
#
# Two strategies, by component:
#   * Clair3 and DeepVariant ship their own Dockerfiles and own their (large,
#     opinionated) ML runtimes. DeepVariant builds ON TOP of the Clair3 image, so
#     one venv ends up holding PyTorch-ROCm and TensorFlow-ROCm over a single
#     ROCm SDK rather than each component carrying its own copy.
#   * minimap2 is a plain CMake project, compiled in a builder stage here --
#     against that same venv ROCm, so the image contains exactly one.
#
# Every component is built from the pinned submodule source. We deliberately do
# NOT consume the prebuilt images the component pipelines publish: there is no
# agreed contract yet for how a downstream image should pick those up. Revisit
# once that exists -- the CLAIR3_IMAGE/DEEPVARIANT_IMAGE args below are the
# seam, so switching costs one build-arg.
#
# The base is plain Ubuntu, not a ROCm image: the only ROCm in the image is the
# one the venv already carries for PyTorch and TensorFlow, which minimap2 is
# built against too. Pulling rocm/dev-ubuntu (>30GB) would add nothing.
#
# hap.py is deliberately NOT here: the accuracy gate must stay vendor-neutral,
# so it runs from its own upstream container.
#
# Targets:
#   integration  base + samtools + Nextflow + pipelines. No submodules or
#                component images needed; what CI builds on every PR.
#   full         + minimap2 + Clair3 + DeepVariant  -> both lanes, assembled on
#                plain Ubuntu by copying the components out of their images.
#   unified      the same contents, assembled on DeepVariant's image instead of
#                copying from it, with minimap2 installed from its published
#                .deb instead of compiled. One venv rather than two copies of
#                one, and no source checkout needed; this is what CI builds,
#                with BASE_IMAGE resolved from the deepvariant ci_package.

ARG ROCM_VERSION=10.0
ARG BASE_IMAGE=ubuntu:24.04
ARG CLAIR3_IMAGE=genomics-toolkit-component/clair3:gfx942_gfx950
ARG DEEPVARIANT_IMAGE=genomics-toolkit-component/deepvariant:gfx942_gfx950
ARG GLNEXUS_IMAGE=ghcr.io/dnanexus-rnd/glnexus:v1.4.1
# minimap2 compiles against the ROCm the venv already carries (rocm[devel]
# ships hipcc and the HIP cmake package), so the image ends up with exactly one
# ROCm instead of a system /opt/rocm from a different release.
ARG BUILDER_IMAGE=${CLAIR3_IMAGE}
# Clair3 gained an upstream ROCm Dockerfile in v2.0.5 (HKU-BAL/Clair3#480), so
# `unified` builds that release from source rather than consuming a component
# image. Bioconda is not an option: its only build is py3.11 and pulls
# pytorch-cpu, which neither shares DeepVariant's 3.12 nor reaches the GPU.
ARG CLAIR3_VERSION=2.0.5
ARG TORCH_VERSION=2.13
ARG ROCM_INDEX_URL=https://stable.repo.amd.com/rocm/whl-next/
ARG PYPY_BUILD=pypy3.11-v7.3.20-linux64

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
# Compile against the devel tree (hipcc, headers, HIP cmake package) but RPATH
# to _rocm_sdk_core: devel is materialised on demand by the rocm-sdk tooling and
# is absent from a venv that has merely been copied, whereas core always ships.
RUN ROCM_PATH="$(rocm-sdk path --root)" \
    && ROCM_RT="$(python3 -c 'import sysconfig; print(sysconfig.get_path("purelib"))')/_rocm_sdk_core/lib" \
    && echo "minimap2: compiling against ${ROCM_PATH}, linking ${ROCM_RT}" \
    && test -e "${ROCM_RT}/libamdhip64.so.7" \
    && cmake -S . -B build -G Ninja \
        -DCMAKE_BUILD_TYPE=Release \
        -DGPU=AMD \
        -DGPUARCH=${GFX_ARCH} \
        -DROCM_PATH="${ROCM_PATH}" \
        -DCMAKE_PREFIX_PATH="${ROCM_PATH}" \
        -DCMAKE_INSTALL_RPATH="${ROCM_RT}" \
        -DCMAKE_BUILD_WITH_INSTALL_RPATH=ON \
        -DCMAKE_INSTALL_PREFIX=/opt/minimap2 \
    && cmake --build build -j"$(nproc)" \
    && cmake --install build \
    && /opt/minimap2/bin/minimap2 --version

# on PATH so this stage is also usable as a standalone minimap2 image
ENV PATH=/opt/minimap2/bin:${PATH} \
    MINIMAP2_GPU_CFG=/opt/minimap2/share/minimap2/configs/gpu_config.json

# --------------------------------------------------------------- build clair3
# Follows upstream's Dockerfile.amd, with one change: it builds against this
# image's own interpreter instead of creating a venv, so `unified` can drop the
# result into the base image's dist-packages and keep a single Python env.
# Only the built tree travels; the toolchain stays in this stage.
FROM ${BASE_IMAGE} AS build-clair3
ARG CLAIR3_VERSION
ARG PYPY_BUILD

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget bzip2 xz-utils \
        build-essential autoconf automake libboost-graph-dev \
        zlib1g-dev libbz2-dev liblzma-dev libcurl4-openssl-dev libssl-dev libdeflate-dev \
        python3 python3-dev python3-pip \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/bin
RUN curl -fsSL "https://github.com/HKU-BAL/Clair3/archive/refs/tags/v${CLAIR3_VERSION}.tar.gz" \
        | tar -xz --strip-components=1 \
    && test -f run_clair3.sh

# build.py drives cffi, which needs setuptools; 3.12 images no longer ship it.
RUN python3 -m pip install --no-cache-dir --break-system-packages cffi setuptools wheel

# PREFIX only feeds -I/-L/-rpath; htslib itself is built in-tree and linked
# statically into libclair3.so, which is why the sources can be dropped after.
RUN make PREFIX=/usr PYTHON=python3 \
    && cd /opt/bin/preprocess/realign \
    && g++ -std=c++14 -O1 -shared -fPIC -o realigner ssw_cpp.cpp ssw.c realigner.cpp \
    && g++ -std=c++11 -shared -fPIC -o debruijn_graph -O3 debruijn_graph.cpp \
    && rm -rf /opt/bin/samtools-* /opt/bin/longphase-* \
    && test -f /opt/bin/libclair3.so

# Clair3 runs its pileup/full-alignment scripts under pypy, not CPython.
RUN cd /opt/bin \
    && wget -q "https://downloads.python.org/pypy/${PYPY_BUILD}.tar.bz2" \
    && tar -xjf "${PYPY_BUILD}.tar.bz2" \
    && rm "${PYPY_BUILD}.tar.bz2" \
    && "/opt/bin/${PYPY_BUILD}/bin/pypy3" -m ensurepip \
    && "/opt/bin/${PYPY_BUILD}/bin/pypy3" -m pip install --no-cache-dir mpmath==1.2.1

# BuildKit prunes stages the target does not depend on, so `--target integration`
# never pulls these. Clair3 is not a source stage of its own: DeepVariant's image
# is built on it, so its venv, binaries and models arrive with src-deepvariant.
FROM ${DEEPVARIANT_IMAGE} AS src-deepvariant
FROM ${GLNEXUS_IMAGE}     AS src-glnexus

# ---------------------------------------------------------------- integration
FROM ${BASE_IMAGE} AS integration

ARG GFX_ARCH="gfx942;gfx950"
ARG ROCM_VERSION
ARG NXF_VER=26.10.3

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=C.UTF-8 \
    PYTHONNOUSERSITE=1 \
    GENOMICS_TOOLKIT_IN_CONTAINER=1 \
    GENOMICS_TOOLKIT_GFX_ARCH=${GFX_ARCH} \
    GENOMICS_TOOLKIT_HOME=/opt/genomics-toolkit \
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
COPY . ${GENOMICS_TOOLKIT_HOME}
RUN rm -rf ${GENOMICS_TOOLKIT_HOME}/components/src ${GENOMICS_TOOLKIT_HOME}/.git ${GENOMICS_TOOLKIT_HOME}/.tools \
    && chmod +x ${GENOMICS_TOOLKIT_HOME}/bin/* ${GENOMICS_TOOLKIT_HOME}/genomics-toolkit \
    && ln -sf ${GENOMICS_TOOLKIT_HOME}/genomics-toolkit /usr/local/bin/genomics-toolkit

ENV PATH=${GENOMICS_TOOLKIT_HOME}/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

RUN nextflow -version && samtools --version | head -1 && gpu-preflight --help >/dev/null

LABEL org.opencontainers.image.title="genomics-toolkit" \
      org.opencontainers.image.description="Self-contained ROCm genomics toolkit: components + integration pipelines" \
      org.opencontainers.image.source="https://github.com/AMD-Ecosystem/genomics-toolkit" \
      genomics-toolkit.rocm="${ROCM_VERSION}" \
      genomics-toolkit.gfx_arch="${GFX_ARCH}"

WORKDIR /work
ENTRYPOINT []
CMD ["/bin/bash"]

# --------------------------------------------------- shared component runtime
# The OS-level runtime the components need. The venv is deliberately NOT here:
# `full` lays it down in a single layer, and stacking one venv over another
# would leave the superseded copy behind in a lower layer.
FROM integration AS components
ARG GFX_ARCH="gfx942;gfx950"

RUN apt-get update && apt-get install -y --no-install-recommends \
        libdrm2 libdrm-amdgpu1 libnuma1 libelf1 zlib1g \
        libgomp1 libbz2-1.0 liblzma5 libcurl4 libssl3 libdeflate0 \
        g++ libjemalloc2 \
    && rm -rf /var/lib/apt/lists/*

# COPY --from brings files but NOT the apt packages the source image installed.
# libgomp1 (torch), g++ (MIOpen JIT-compiles kernels at runtime) and the htslib
# runtime libs all come from Clair3's own Dockerfile and must be re-declared.
#
# minimap2 is NOT here: `full` compiles it from source and copies it in, while
# `unified` installs the published .deb from the apt repo its base image carries.
# Keeping it out of the shared stage is what lets `unified` avoid needing the
# source checkout at all.

# GLnexus is one self-contained binary over glibc, so it travels; its own image
# warns when jemalloc is absent, hence libjemalloc2 above. hap.py deliberately
# does NOT travel: it is the tool that judges our output, so it keeps running
# from its upstream image (and it is Python 2.7 on 18.04, which 24.04 cannot host).
COPY --from=src-glnexus /usr/local/bin/glnexus_cli /usr/local/bin/glnexus_cli

# No /opt/rocm here: minimap2 is RPATH'd to the ROCm inside the venv that `full`
# lays down, which is the same one PyTorch and TensorFlow use.

ENV PATH=/opt/genomics-toolkit/bin:/opt/minimap2/bin:/opt/venv/bin:/opt/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin \
    CLAIR3_PATH=/opt/bin \
    CLAIR3_MODEL_DIR=/opt/models \
    MIOPEN_USER_DB_PATH=/tmp/miopen \
    MIOPEN_CUSTOM_CACHE_DIR=/tmp/miopen

# Clair3's pileup Bi-LSTM JIT-compiles through MIOpen on first run, so the cache
# must be writable even when the image runs read-only or as a non-root user.
RUN mkdir -p /tmp/miopen && chmod 1777 /tmp/miopen

# ----------------------------------------------------------------------- full
# src-deepvariant is itself built on top of the Clair3 image, so its venv already
# holds PyTorch-ROCm and TensorFlow-ROCm over a single ROCm SDK, and its /opt/bin
# and /opt/models carry Clair3's as well. One venv, laid down once.
FROM components AS full
ARG GFX_ARCH="gfx942;gfx950"

# Compiled by the build-minimap2 stage above, against this image's own venv ROCm.
COPY --from=build-minimap2 /opt/minimap2 /opt/minimap2

COPY --from=src-deepvariant /opt/venv           /opt/venv
COPY --from=src-deepvariant /opt/bin            /opt/bin
COPY --from=src-deepvariant /opt/deepvariant    /opt/deepvariant

# DeepVariant pins its own samtools/bcftools 1.15 and shells out to them. Its
# image parks these under /opt/conda/envs/bio, which reads like a conda env but
# holds no interpreter and no conda-meta -- only bin/ and lib/ were copied out of
# the builder. Renaming it here says what it is and whose it is; the binaries are
# RPATH'd to $ORIGIN/../lib, so they relocate as long as bin/ and lib/ stay
# siblings. Note this is NOT the image's samtools: /usr/bin/samtools is 1.19.
COPY --from=src-deepvariant /opt/conda/envs/bio /opt/deepvariant/htslib

# Both components hardcode /opt/models, and run_deepvariant.py maps model_type to
# /opt/models/<type> with no override. The two model-name sets are disjoint, so
# they merge; the guard below fails the build if that ever stops being true
# rather than letting one silently shadow the other.
COPY --from=src-deepvariant /opt/models      /opt/models
COPY --from=src-deepvariant /opt/smallmodels /opt/smallmodels

RUN venv-ldconfig

# DeepVariant installs into Clair3's venv, and some of those installs leave the
# previous distribution's metadata behind. Fails the build if a duplicate cannot
# be resolved, rather than shipping an image whose reported versions are wrong.
RUN venv-dedup-metadata --apply
RUN set -eux; \
    for m in ont hifi ilmn; do \
        [ -d "/opt/models/${m}" ] || { echo "Clair3 model '${m}' lost in merge"; exit 1; }; \
    done; \
    for m in wgs wes pacbio ont_r104; do \
        [ -d "/opt/models/${m}" ] || { echo "DeepVariant model '${m}' lost in merge"; exit 1; }; \
    done

# TensorFlow dlopens the ROCm SDK, so the shims export a path into the venv.
# Scoping it per-process rather than globally keeps it off every unrelated
# process; it is the same ROCm minimap2 and PyTorch use, so nothing is shadowed.
# PYTHONPATH is still required even though these run the venv's own interpreter:
# the entrypoints are bazel py_binary zips whose stub rewrites sys.path, so
# site-packages is not visible to them unless it is on PYTHONPATH.
RUN set -eux; \
    mkdir -p /opt/deepvariant/wrappers; \
    dvpy="$(/opt/venv/bin/python3 -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"; \
    for t in run_deepvariant make_examples call_variants postprocess_variants \
             vcf_stats_report show_examples; do \
        [ -e "/opt/deepvariant/bin/${t}" ] || continue; \
        { echo '#!/bin/bash'; \
          echo "export PYTHONPATH=${dvpy}\${PYTHONPATH:+:\$PYTHONPATH}"; \
          echo "export LD_LIBRARY_PATH=${dvpy}/_rocm_sdk_core/lib:${dvpy}/_rocm_sdk_core/lib/rocm_sysdeps/lib:${dvpy}/_rocm_sdk_libraries/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"; \
          echo 'export PATH=/opt/deepvariant/htslib/bin:$PATH'; \
          echo "exec /opt/deepvariant/bin/${t} \"\$@\""; \
        } > "/opt/deepvariant/wrappers/${t}"; \
        chmod +x "/opt/deepvariant/wrappers/${t}"; \
    done; \
    ls /opt/deepvariant/wrappers

ENV PATH=/opt/genomics-toolkit/bin:/opt/minimap2/bin:/opt/venv/bin:/opt/bin:/opt/deepvariant/wrappers:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

RUN genomics-toolkit components verify

LABEL genomics-toolkit.target="full"

# -------------------------------------------------------------------- unified
# Same image as `full`, assembled the other way round: for CI, where BASE_IMAGE
# is DeepVariant's published image instead of plain Ubuntu. Everything `full`
# copies out of src-deepvariant is then already in the base, so this target adds
# only the integration layer and minimap2.
#
# That is not just shorter, it is smaller: `full` writes a second 15GB copy of
# /opt/venv into a fresh layer, whereas here the venv is inherited and shared
# with the base image. One venv on disk, one in the registry.
#
# The guards `full` runs after its COPYs are not repeated: venv-dedup-metadata
# fixes duplicate dist-info left by installing DeepVariant over Clair3, and the
# model-merge check covers that same COPY. Both already happened in the base.
FROM components AS unified
ARG GFX_ARCH="gfx942;gfx950"
ARG ROCM_VERSION
ARG TORCH_VERSION
ARG ROCM_INDEX_URL
ARG PYPY_BUILD

# Clair3 is absent from the base: DeepVariant's published image is built on
# plain Ubuntu, not on Clair3's, so it brings TensorFlow-ROCm but no PyTorch.
# Install torch into the base's own dist-packages rather than a second venv --
# that is what keeps this a single Python environment. The device extras pull
# the per-architecture code objects; a bare `torch==` ships none, and every
# launch then falls back to CPU. rocm is pinned to the series the base already
# carries so pip reuses that SDK instead of unpacking a second copy.
RUN set -eux; \
    gfx_extras="$(echo "${GFX_ARCH}" | tr ',;' '\n\n' | sed '/^$/d; s/^/device-/' | paste -sd, -)"; \
    python3 -m pip install --no-cache-dir --break-system-packages \
        --index-url "${ROCM_INDEX_URL}" \
        "rocm[libraries,devel,${gfx_extras}]==${ROCM_VERSION}.*" \
        "torch[${gfx_extras}]==${TORCH_VERSION}.*"; \
    python3 -m pip install --no-cache-dir --break-system-packages \
        numpy h5py hdf5plugin numexpr tqdm cffi torchmetrics whatshap; \
    python3 -c 'import importlib.metadata as m; [print(d, m.version(d)) for d in ("rocm", "torch", "tensorflow")]'

# Must follow the install above: torch brings _rocm_sdk_libraries with it, and
# the loader cache has to cover that too.
RUN venv-ldconfig

# minimap2 arrives as the published .deb rather than being compiled here: the
# pipeline lists it as a ci_package, so the base image carries an apt source
# pointing at its Nexus repo. That is why this target needs no minimap2
# checkout, and why the image never runs a compiler.
#
# The package Depends on amdrocm-runtime10.1, so apt will pull a system ROCm
# alongside the one already inside the venv. Both end up present; the venv copy
# is the one everything is linked against (venv-ldconfig above puts it in the
# loader cache first). Worth watching if the image grows unexpectedly.
ARG MINIMAP2_PACKAGE=amd-minimap2
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends "${MINIMAP2_PACKAGE}" \
        || { echo "unified: '${MINIMAP2_PACKAGE}' not installable -- the base image"; \
             echo "         must carry the minimap2 apt source (ci_packages entry)."; \
             apt-cache policy "${MINIMAP2_PACKAGE}" || true; exit 1; }; \
    rm -rf /var/lib/apt/lists/*; \
    minimap2 --version

# The .deb installs under /usr, not /opt/minimap2, so the GPU config moves too.
ENV MINIMAP2_GPU_CFG=/usr/share/minimap2/configs/gpu_config.json

# Built in build-clair3 against this same base, so the cffi extension matches
# the interpreter it is being dropped next to.
COPY --from=build-clair3 /opt/bin /opt/bin
RUN set -eux; \
    ln -sf "/opt/bin/${PYPY_BUILD}/bin/pypy3" /usr/local/bin/pypy3; \
    ln -sf "/opt/bin/${PYPY_BUILD}/bin/pypy3" /usr/local/bin/pypy; \
    pypy3 --version

# Clair3's models land in the same /opt/models DeepVariant uses. The two name
# sets are disjoint, so they merge; the guard below fails the build if that ever
# stops being true rather than letting one silently shadow the other.
ARG CLAIR3_MODELS_URL=https://www.bio8.cs.hku.hk/clair3/clair3_models_pytorch/
ARG CLAIR3_RERIO_MODELS_URL=https://www.bio8.cs.hku.hk/clair3/clair3_models_rerio_pytorch/
ARG CLAIR3_BUNDLED_RERIO_MODELS="r1041_e82_400bps_sup_v520 r1041_e82_400bps_hac_v520 r1041_e82_400bps_hac_v600"
RUN set -eux; \
    mkdir -p /opt/models /tmp/clair3-models; \
    wget -r -np -nH --cut-dirs=2 -R "index.html*" -P /tmp/clair3-models "${CLAIR3_MODELS_URL%/}/"; \
    if [ -d /tmp/clair3-models/clair3_models_pytorch ]; then \
        cp -a /tmp/clair3-models/clair3_models_pytorch/. /opt/models/; \
    else \
        cp -a /tmp/clair3-models/. /opt/models/; \
    fi; \
    rm -rf /tmp/clair3-models; \
    for m in ${CLAIR3_BUNDLED_RERIO_MODELS}; do \
        rm -rf "/opt/models/${m}"; mkdir -p "/opt/models/${m}"; \
        wget -r -np -nd -R "index.html*" -P "/opt/models/${m}" "${CLAIR3_RERIO_MODELS_URL%/}/${m}/"; \
        test -f "/opt/models/${m}/pileup.pt" -a -f "/opt/models/${m}/full_alignment.pt"; \
    done

# Fail loudly if BASE_IMAGE was not in fact a DeepVariant image: without it this
# target would silently produce something that cannot call a variant. The venv
# is deliberately not checked -- upstream installs into dist-packages, and this
# target follows that layout.
RUN set -eux; \
    for d in /opt/bin /opt/deepvariant /opt/models; do \
        [ -d "${d}" ] || { echo "unified: ${d} missing -- BASE_IMAGE must be a DeepVariant image"; exit 1; }; \
    done; \
    python3 -c 'import tensorflow' >/dev/null \
        || { echo "unified: TensorFlow missing -- BASE_IMAGE must be a DeepVariant image"; exit 1; }; \
    for m in ont hifi ilmn; do \
        [ -d "/opt/models/${m}" ] || { echo "unified: Clair3 model '${m}' lost in merge"; exit 1; }; \
    done; \
    for m in wgs wes pacbio ont_r104; do \
        [ -d "/opt/models/${m}" ] || { echo "unified: DeepVariant model '${m}' missing from the base image"; exit 1; }; \
    done

# Identical to the wrappers `full` writes: TensorFlow dlopens the ROCm SDK and
# the bazel py_binary zips rewrite sys.path, so each entrypoint gets its env
# scoped per-process rather than exported image-wide. The htslib DeepVariant
# shells out to sits under /opt/conda/envs/bio in its own image; `full` renames
# it on the way in, so accept either.
RUN set -eux; \
    mkdir -p /opt/deepvariant/wrappers; \
    dvpy="$(python3 -c 'import sysconfig; print(sysconfig.get_path("purelib"))')"; \
    hts=""; \
    for d in /opt/deepvariant/htslib /opt/conda/envs/bio; do \
        if [ -d "${d}/bin" ]; then hts="${d}/bin"; break; fi; \
    done; \
    [ -n "${hts}" ] || { echo "unified: DeepVariant's htslib tools not found"; exit 1; }; \
    for t in run_deepvariant make_examples call_variants postprocess_variants \
             vcf_stats_report show_examples; do \
        [ -e "/opt/deepvariant/bin/${t}" ] || continue; \
        { echo '#!/bin/bash'; \
          echo "export PYTHONPATH=${dvpy}\${PYTHONPATH:+:\$PYTHONPATH}"; \
          echo "export LD_LIBRARY_PATH=${dvpy}/_rocm_sdk_core/lib:${dvpy}/_rocm_sdk_core/lib/rocm_sysdeps/lib:${dvpy}/_rocm_sdk_libraries/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}"; \
          echo "export PATH=${hts}:\$PATH"; \
          echo "exec /opt/deepvariant/bin/${t} \"\$@\""; \
        } > "/opt/deepvariant/wrappers/${t}"; \
        chmod +x "/opt/deepvariant/wrappers/${t}"; \
    done; \
    ls /opt/deepvariant/wrappers

ENV PATH=/opt/genomics-toolkit/bin:/opt/bin:/opt/deepvariant/wrappers:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin

RUN genomics-toolkit components verify

LABEL genomics-toolkit.target="unified"
