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

process DEEPVARIANT_CALL {
    tag { meta.id }
    label 'process_high'
    label 'gpu'

    container { Components.image('deepvariant', params) }

    input:
    tuple val(meta), path(bam), path(bai)
    tuple path(fasta), path(fai)

    output:
    // Exact names, not globs: `*.vcf.gz` also matches `*.g.vcf.gz`, which put
    // two files in the vcf slot and handed hap.py three positional VCFs.
    tuple val(meta), path("${task.ext.prefix ?: meta.id}.vcf.gz")      , emit: vcf
    tuple val(meta), path("${task.ext.prefix ?: meta.id}.vcf.gz.tbi")  , emit: tbi
    tuple val(meta), path("${task.ext.prefix ?: meta.id}.g.vcf.gz")    , emit: gvcf, optional: true
    tuple val(meta), path("${task.ext.prefix ?: meta.id}.g.vcf.gz.tbi"), emit: gtbi, optional: true
    tuple val(meta), path("*.visual_report.html")  , emit: report, optional: true
    path 'versions.yml'                    , emit: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    def bind   = Gpu.bindOrHide(task, params)
    def model  = Gpu.dvModelType(params, meta.platform)
    def bed    = meta.bed ? "--regions=${meta.bed}" : ''
    // make_examples is CPU-bound and shards well; call_variants is the GPU stage.
    """
    ${bind} run_deepvariant \\
        --model_type=${model} \\
        --ref=${fasta} \\
        --reads=${bam} \\
        --output_vcf=${prefix}.vcf.gz \\
        --output_gvcf=${prefix}.g.vcf.gz \\
        --num_shards=${task.cpus} \\
        --intermediate_results_dir=\$PWD/tmp \\
        --logging_dir=\$PWD/logs \\
        ${bed} \\
        ${args}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        deepvariant: \$(run_deepvariant --version 2>&1 | head -1 || echo unknown)
        model_type: ${model}
        gpu: ${GenomicsToolkit.flag(params.gpu_call)}
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.vcf.gz ${prefix}.vcf.gz.tbi ${prefix}.g.vcf.gz ${prefix}.g.vcf.gz.tbi
    echo '"${task.process}": {deepvariant: stub}' > versions.yml
    """
}
