process MINIBWA_INDEX {
    tag { fasta.baseName }
    label 'process_high_memory'
    label 'process_medium'

    container { Containers.image('minibwa', params) }

    input:
    path fasta

    output:
    tuple path(fasta), path("${fasta}.*"), emit: index
    path 'versions.yml'                  , emit: versions

    script:
    """
    minibwa index -t ${task.cpus} ${fasta}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        minibwa: \$(minibwa version 2>&1 | head -1 || echo unknown)
    END_VERSIONS
    """

    stub:
    "touch ${fasta}.l2b ${fasta}.mbw; echo '\"${task.process}\": {minibwa: stub}' > versions.yml"
}
