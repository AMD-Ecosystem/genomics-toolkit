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
