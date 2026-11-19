// MIT License
//
// Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

process MINIMAP2_ALIGN {
    tag { meta.id }
    label 'process_high'
    label 'gpu'

    container { Components.image('minimap2', params) }

    input:
    tuple val(meta), path(reads)
    path  index          // .mmi or .fa
    val   preset

    output:
    tuple val(meta), path("*.bam"), emit: bam
    path 'versions.yml'           , emit: versions

    script:
    def args    = task.ext.args   ?: ''
    def prefix  = task.ext.prefix ?: "${meta.id}"
    def bind    = Gpu.bind(task, params)
    def use_gpu = GenomicsToolkit.flag(params.gpu_align) ? 'true' : 'false'
    // minimap2 threads are the bottleneck on the CPU side of the pipe; leave
    // a couple of cores for the BAM encoder downstream
    def mm_cpus = Math.max(1, (task.cpus as int) - 2)
    """
    GPU_ARGS=""
    if [ "${use_gpu}" = "true" ]; then
        GPU_ARGS="--gpu-chain --gpu-align"
        # An image that installs minimap2 elsewhere names its config in MINIMAP2_GPU_CFG.
        CFG="${params.mm2_gpu_cfg}"
        [ -f "\$CFG" ] || CFG="\${MINIMAP2_GPU_CFG:-}"
        if [ -f "\$CFG" ]; then
            GPU_ARGS="\$GPU_ARGS --gpu-cfg \$CFG"
        else
            echo "[warn] minimap2 GPU config not found at ${params.mm2_gpu_cfg}; using built-in defaults" >&2
        fi
    fi

    # pipefail reports samtools' status, which hides a signalled minimap2.
    # Re-raise its signal exit so the GPU retry policy can see it.
    set +e
    ${bind} minimap2 \\
        -ax ${preset} \\
        \$GPU_ARGS \\
        -t ${mm_cpus} \\
        ${args} \\
        ${index} \\
        ${reads} \\
      | samtools view -@ 2 -b -o ${prefix}.bam -
    # one copy: reading PIPESTATUS resets it
    st=( "\${PIPESTATUS[@]}" )
    mm2_st=\${st[0]}
    sam_st=\${st[1]}
    set -e
    if [ "\$mm2_st" -ne 0 ] || [ "\$sam_st" -ne 0 ]; then
        echo "minimap2 exited \$mm2_st, samtools exited \$sam_st" >&2
        [ "\$mm2_st" -gt 128 ] && exit "\$mm2_st"
        exit 1
    fi

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        minimap2: \$(minimap2 --version 2>&1)
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
        gpu: ${use_gpu}
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    "touch ${prefix}.bam; echo '\"${task.process}\": {minimap2: stub}' > versions.yml"
}
