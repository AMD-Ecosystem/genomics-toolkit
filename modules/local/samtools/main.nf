/*
 * CPU staging steps around the GPU payloads.
 *
 * NOTE: sort / markdup / BQSR are the `fq2bam` equivalents and are currently the
 * serial bottleneck of the short-read lane. They are isolated in their own
 * processes (rather than fused into the aligner) precisely so they can be
 * swapped for GPU implementations without touching the workflows.
 */

process SAMTOOLS_FAIDX {
    tag { fasta.name }
    label 'process_single'

    container { Components.image('samtools', params) }

    input:
    path fasta

    output:
    tuple path(fasta), path("${fasta}.fai"), emit: fasta_fai
    path 'versions.yml'                    , emit: versions

    script:
    """
    samtools faidx ${fasta}
    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    "touch ${fasta}.fai; echo '\"${task.process}\": {samtools: stub}' > versions.yml"
}


process SAMTOOLS_SORT {
    tag { meta.id }
    label 'process_medium'

    container { Components.image('samtools', params) }

    input:
    tuple val(meta), path(bam)
    val  by_name

    output:
    tuple val(meta), path("*.bam"), emit: bam
    path 'versions.yml'           , emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}.sorted"
    def order  = by_name ? '-n' : ''
    // ~70% of the task memory budget, split across threads
    def mem_mb = Math.max(256, ((task.memory.toMega() as long) * 0.7 / task.cpus) as int)
    """
    samtools sort ${order} -@ ${task.cpus} -m ${mem_mb}M -T \$PWD/tmp.${prefix} -o ${prefix}.bam ${bam}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}.sorted"
    "touch ${prefix}.bam; echo '\"${task.process}\": {samtools: stub}' > versions.yml"
}


process SAMTOOLS_MARKDUP {
    tag { meta.id }
    label 'process_medium'

    container { Components.image('samtools', params) }

    input:
    tuple val(meta), path(bam)

    output:
    tuple val(meta), path("*.bam")      , emit: bam
    tuple val(meta), path("*.metrics.txt"), emit: metrics
    path 'versions.yml'                 , emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}.markdup"
    """
    samtools collate -@ ${task.cpus} -O -u ${bam} \$PWD/collate.tmp \\
      | samtools fixmate -@ ${task.cpus} -m -u - - \\
      | samtools sort -@ ${task.cpus} -u -T \$PWD/sort.tmp - \\
      | samtools markdup -@ ${task.cpus} -f ${prefix}.metrics.txt -T \$PWD/md.tmp - ${prefix}.bam

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}.markdup"
    "touch ${prefix}.bam ${prefix}.metrics.txt; echo '\"${task.process}\": {samtools: stub}' > versions.yml"
}


process SAMTOOLS_INDEX {
    tag { meta.id }
    label 'process_low'

    container { Components.image('samtools', params) }

    input:
    tuple val(meta), path(bam)

    output:
    tuple val(meta), path(bam), path("*.bai"), emit: bam_bai
    path 'versions.yml'                      , emit: versions

    script:
    """
    samtools index -@ ${task.cpus} ${bam}
    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    "touch ${bam}.bai; echo '\"${task.process}\": {samtools: stub}' > versions.yml"
}


process SAMTOOLS_STATS {
    tag { meta.id }
    label 'process_low'

    container { Components.image('samtools', params) }

    input:
    tuple val(meta), path(bam), path(bai)
    tuple path(fasta), path(fai)

    output:
    tuple val(meta), path("*.stats"), path("*.flagstat"), emit: stats
    path 'versions.yml'                                 , emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    samtools stats    -@ ${task.cpus} --reference ${fasta} ${bam} > ${prefix}.stats
    samtools flagstat -@ ${task.cpus} ${bam}                      > ${prefix}.flagstat

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    "touch ${prefix}.stats ${prefix}.flagstat; echo '\"${task.process}\": {samtools: stub}' > versions.yml"
}
