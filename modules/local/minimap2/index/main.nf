process MINIMAP2_INDEX {
    tag { fasta.baseName }
    label 'process_high_memory'
    label 'process_medium'

    container { Components.image('minimap2', params) }

    input:
    path fasta
    val  preset

    output:
    path "*.mmi"       , emit: index
    path 'versions.yml', emit: versions

    script:
    """
    minimap2 -t ${task.cpus} -x ${preset} -d ${fasta.baseName}.${preset}.mmi ${fasta}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        minimap2: \$(minimap2 --version 2>&1)
    END_VERSIONS
    """

    stub:
    "touch ${fasta.baseName}.${preset}.mmi; echo '\"${task.process}\": {minimap2: stub}' > versions.yml"
}
