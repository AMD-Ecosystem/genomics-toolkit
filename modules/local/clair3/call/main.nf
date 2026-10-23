process CLAIR3_CALL {
    tag { meta.id }
    label 'process_high'
    label 'gpu'

    container { Components.image('clair3', params) }

    input:
    tuple val(meta), path(bam), path(bai)
    tuple path(fasta), path(fai)

    output:
    tuple val(meta), path("${meta.id}/merge_output.vcf.gz")    , emit: vcf
    tuple val(meta), path("${meta.id}/merge_output.vcf.gz.tbi"), emit: tbi
    tuple val(meta), path("${meta.id}/pileup.vcf.gz")          , emit: pileup_vcf, optional: true
    path 'versions.yml'                                        , emit: versions

    script:
    def args     = task.ext.args ?: ''
    def bind     = Rocm.bind(task, params)
    def model    = Rocm.clair3Model(params, meta.platform)
    def platform = (meta.platform ?: params.platform).toLowerCase()
    def gpu_flag = Rocbio.flag(params.gpu_call) ? '--use_gpu' : ''
    def bed      = meta.bed ? "--bed_fn=${meta.bed}" : ''
    """
    mkdir -p ${meta.id}

    ${bind} run_clair3.sh \\
        --bam_fn=${bam} \\
        --ref_fn=${fasta} \\
        --threads=${task.cpus} \\
        --platform=${platform} \\
        --model_path=${params.clair3_model_dir}/${model} \\
        --output=\$PWD/${meta.id} \\
        ${gpu_flag} \\
        ${bed} \\
        ${args}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        clair3: \$(run_clair3.sh --version 2>&1 | head -1 || echo unknown)
        model: ${model}
        gpu: ${Rocbio.flag(params.gpu_call)}
    END_VERSIONS
    """

    stub:
    """
    mkdir -p ${meta.id}
    touch ${meta.id}/merge_output.vcf.gz ${meta.id}/merge_output.vcf.gz.tbi ${meta.id}/pileup.vcf.gz
    echo '"${task.process}": {clair3: stub}' > versions.yml
    """
}
