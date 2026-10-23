process MINIBWA_MAP {
    tag { meta.id }
    label 'process_high'
    label 'gpu'

    container { Components.image('minibwa', params) }

    input:
    tuple val(meta), path(reads)
    tuple path(fasta), path(index_files)

    output:
    tuple val(meta), path("*.bam"), emit: bam
    path 'versions.yml'           , emit: versions

    script:
    def args   = task.ext.args   ?: ''
    def prefix = task.ext.prefix ?: "${meta.id}"
    def bind   = Rocm.bind(task, params)
    def mb_cpus = Math.max(1, (task.cpus as int) - 2)
    // minibwa has no --rg flag; stamp the read group with samtools instead so
    // this module keeps working across minibwa CLI revisions.
    def rg = "'@RG\\tID:${meta.id}\\tSM:${meta.id}\\tPL:${(meta.platform ?: 'ILLUMINA').toUpperCase()}'"
    """
    ${bind} minibwa map -t ${mb_cpus} ${args} ${fasta} ${reads} \\
      | samtools addreplacerg -@ 1 -r ${rg} -u -o - - \\
      | samtools view -@ 1 -b -o ${prefix}.bam -

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        minibwa: \$(minibwa version 2>&1 | head -1 || echo unknown)
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    "touch ${prefix}.bam; echo '\"${task.process}\": {minibwa: stub}' > versions.yml"
}
