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

/*
 * Joint genotyping: per-sample gVCFs -> one cohort VCF.
 *
 * Runs from GLnexus's own published image rather than ours. Joint calling is a
 * separate concern from the per-sample callers, needs no GPU, and keeping it
 * out avoids growing the accelerated image for a CPU tool.
 *
 * GLnexus writes BCF on stdout; bcftools comes from the genomics-toolkit image via the
 * PATH Nextflow injects, so the conversion happens in a second process.
 */
process GLNEXUS_JOINT {
    tag { "${meta.id} (${meta.n} samples)" }
    label 'process_high'

    container { Components.image('glnexus', params) }

    input:
    tuple val(meta), path(gvcfs)

    output:
    tuple val(meta), path("${meta.id}.cohort.bcf"), emit: bcf
    path 'versions.yml'                           , emit: versions

    script:
    def config = params.glnexus_config
    """
    # GLnexus refuses to start if its scratch database already exists, and the
    # task directory is reused on retry.
    rm -rf ./GLnexus.DB

    # Scoped to this process: a global preload would also land on torch and TF.
    # Under -profile native the host may have no libjemalloc2, in which case this
    # is a no-op and GLnexus falls back to the system allocator with a warning.
    JE=\$(ls /usr/lib/*/libjemalloc.so.2 2>/dev/null | head -1)
    [ -n "\$JE" ] && export LD_PRELOAD="\$JE\${LD_PRELOAD:+:\$LD_PRELOAD}"

    glnexus_cli \\
        --config ${config} \\
        --threads ${task.cpus} \\
        --mem-gbytes ${task.memory.toGiga()} \\
        ${gvcfs} \\
        > ${meta.id}.cohort.bcf

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        glnexus: \$(glnexus_cli --help 2>&1 | grep -oE 'v[0-9]+\\.[0-9]+\\.[0-9]+' | head -1 || echo unknown)
        config: ${config}
        samples: ${meta.n}
    END_VERSIONS
    """

    stub:
    """
    touch ${meta.id}.cohort.bcf
    echo '"${task.process}": {glnexus: stub}' > versions.yml
    """
}
