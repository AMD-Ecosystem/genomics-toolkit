process DEEPVARIANT_CALL {
    tag { meta.id }
    label 'process_high'
    label 'gpu'

    container { Components.image('deepvariant', params) }

    input:
    tuple val(meta), path(bam), path(bai)
    tuple path(fasta), path(fai)

    output:
    tuple val(meta), path("*.vcf.gz")      , emit: vcf
    tuple val(meta), path("*.vcf.gz.tbi")  , emit: tbi
    tuple val(meta), path("*.g.vcf.gz")    , emit: gvcf, optional: true
    tuple val(meta), path("*.visual_report.html"), emit: report, optional: true
    path 'versions.yml'                    , emit: versions

    script:
    def args   = task.ext.args ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    def bind   = Rocm.bind(task, params)
    def model  = Rocm.dvModelType(params, meta.platform)
    def bed    = meta.bed ? "--regions=${meta.bed}" : ''
    // make_examples is CPU-bound and shards well; call_variants is the GPU stage.
    """
    ${bind} /opt/deepvariant/bin/run_deepvariant \\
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
        deepvariant: \$(/opt/deepvariant/bin/run_deepvariant --version 2>&1 | head -1 || echo unknown)
        model_type: ${model}
        gpu: ${Rocbio.flag(params.gpu_call)}
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.vcf.gz ${prefix}.vcf.gz.tbi ${prefix}.g.vcf.gz
    echo '"${task.process}": {deepvariant: stub}' > versions.yml
    """
}
