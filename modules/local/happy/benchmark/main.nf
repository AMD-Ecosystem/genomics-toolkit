/*
 * Accuracy gate. Every pipeline run that has a truth set attached produces a
 * hap.py summary; CI fails the build on SNP/INDEL F1 regression. This is the
 * claim that makes a GPU caller adoptable - speed without concordance is noise.
 */
process HAPPY_BENCHMARK {
    tag { meta.id }
    label 'process_medium'

    container { Components.image('happy', params) }

    input:
    tuple val(meta), path(query_vcf), path(query_tbi)
    tuple path(truth_vcf), path(truth_tbi), path(truth_bed)
    tuple path(fasta), path(fai)

    output:
    tuple val(meta), path("*.summary.csv"), emit: summary
    tuple val(meta), path("*.extended.csv"), emit: extended, optional: true
    path "*.roc.*"     , emit: roc, optional: true
    path 'versions.yml', emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}.happy"
    def engine = params.happy_engine
    """
    # This image ships both hap.py and RTG off PATH, so resolve them rather than
    # assume. Falling back to PATH keeps a differently-built image working.
    export PATH="/opt/hap.py/bin:\$PATH"
    RTG=\$(command -v rtg || echo /opt/hap.py/libexec/rtg-tools-install/rtg)

    VCFEVAL_ARGS=""
    if [ "${engine}" = "vcfeval" ]; then
        "\$RTG" format -o \$PWD/sdf ${fasta}
        VCFEVAL_ARGS="--engine-vcfeval-path \$RTG --engine-vcfeval-template \$PWD/sdf"
    fi

    hap.py \\
        ${truth_vcf} \\
        ${query_vcf} \\
        -f ${truth_bed} \\
        -r ${fasta} \\
        -o ${prefix} \\
        --engine ${engine} \\
        \${VCFEVAL_ARGS} \\
        --threads ${task.cpus}

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        hap.py: \$(hap.py --version 2>&1 | tail -1 || echo unknown)
        engine: ${engine}
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}.happy"
    """
    printf 'Type,Filter,METRIC.Recall,METRIC.Precision,METRIC.F1_Score\\nSNP,PASS,1.0,1.0,1.0\\nINDEL,PASS,1.0,1.0,1.0\\n' > ${prefix}.summary.csv
    echo '"${task.process}": {hap.py: stub}' > versions.yml
    """
}
