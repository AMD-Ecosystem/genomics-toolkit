/*
 * BCF -> bgzipped, indexed VCF.
 *
 * Separate from the GLnexus process because it runs in the genomics-toolkit image, which
 * has bcftools; the GLnexus image is not guaranteed to.
 */
process BCFTOOLS_VIEW {
    tag { meta.id }
    label 'process_medium'

    container { Components.image('samtools', params) }

    input:
    tuple val(meta), path(bcf)

    output:
    tuple val(meta), path("${meta.id}.vcf.gz"), path("${meta.id}.vcf.gz.tbi"), emit: vcf_tbi
    path 'versions.yml', emit: versions

    script:
    """
    bcftools view --threads ${task.cpus} -Oz -o ${meta.id}.vcf.gz ${bcf}
    tabix -p vcf ${meta.id}.vcf.gz

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        bcftools: \$(bcftools --version 2>&1 | head -1 | sed 's/^bcftools //' || echo unknown)
    END_VERSIONS
    """

    stub:
    """
    touch ${meta.id}.vcf.gz ${meta.id}.vcf.gz.tbi
    echo '"${task.process}": {bcftools: stub}' > versions.yml
    """
}
