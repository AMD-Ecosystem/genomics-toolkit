# hap.py + rtg-tools for the accuracy gate. CPU only, no ROCm needed - this must
# stay vendor-neutral so the concordance numbers are credible.
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive \
    HGREF=/ref/genome.fa \
    PATH=/opt/hap.py/bin:/opt/rtg:$PATH

ARG HAPPY_VERSION=0.3.15
ARG RTG_VERSION=3.12.1

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl unzip wget \
        python3 python3-pip python3-dev \
        build-essential cmake autoconf \
        zlib1g-dev libbz2-dev liblzma-dev libncurses-dev \
        default-jre-headless \
    && rm -rf /var/lib/apt/lists/*

RUN pip3 install --no-cache-dir 'numpy<2' pandas scipy pysam bx-python

RUN set -eux; \
    curl -fsSL "https://github.com/Illumina/hap.py/archive/refs/tags/v${HAPPY_VERSION}.tar.gz" -o /tmp/happy.tar.gz; \
    mkdir -p /src/happy && tar -xzf /tmp/happy.tar.gz -C /src/happy --strip-components=1; \
    cd /src/happy && python3 install.py /opt/hap.py --no-tests --python=$(which python3); \
    rm -rf /src /tmp/happy.tar.gz

RUN set -eux; \
    curl -fsSL "https://github.com/RealTimeGenomics/rtg-tools/releases/download/${RTG_VERSION}/rtg-tools-${RTG_VERSION}-nojre.zip" -o /tmp/rtg.zip; \
    unzip -q /tmp/rtg.zip -d /opt && mv /opt/rtg-tools-${RTG_VERSION} /opt/rtg; \
    printf 'RTG_TALKBACK=false\nRTG_USAGE=false\n' > /opt/rtg/rtg.cfg; \
    rm -f /tmp/rtg.zip

RUN hap.py --version && rtg version

LABEL org.opencontainers.image.title="rocbio-happy" \
      org.opencontainers.image.description="hap.py + rtg-tools variant concordance (CPU, vendor-neutral)"
