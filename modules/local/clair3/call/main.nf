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
    def bind     = Gpu.bind(task, params)
    def model    = Gpu.clair3Model(params, meta.platform)
    def platform = (meta.platform ?: params.platform).toLowerCase()
    def gpu_flag = GenomicsToolkit.flag(params.gpu_call) ? '--use_gpu' : ''
    def bed      = meta.bed ? "--bed_fn=${meta.bed}" : ''
    """
    mkdir -p ${meta.id}

    # A wrong model is not an error to Clair3 -- it calls happily and the damage
    # shows up only as degraded concordance, so check the path exists up front.
    if [ ! -d "${params.clair3_model_dir}/${model}" ]; then
        echo "genomics-toolkit: Clair3 model '${model}' not found in ${params.clair3_model_dir}" >&2
        echo "genomics-toolkit: available: \$(ls ${params.clair3_model_dir} 2>/dev/null | tr '\\n' ' ')" >&2
        exit 1
    fi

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
        gpu: ${GenomicsToolkit.flag(params.gpu_call)}
    END_VERSIONS
    """

    stub:
    """
    mkdir -p ${meta.id}
    touch ${meta.id}/merge_output.vcf.gz ${meta.id}/merge_output.vcf.gz.tbi ${meta.id}/pileup.vcf.gz
    echo '"${task.process}": {clair3: stub}' > versions.yml
    """
}
