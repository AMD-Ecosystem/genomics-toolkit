// MIT License
//
// Copyright (c) 2026 Advanced Micro Devices, Inc. All rights reserved.
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

/*
 * CPU staging steps around the GPU payloads.
 *
 * NOTE: sort / markdup / BQSR are the alignment-to-BAM stages and are currently the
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
    tuple val(meta), path("*.coverage"), emit: coverage
    tuple val(meta), path("*.metrics.tsv"), emit: metrics
    path 'versions.yml'                                 , emit: versions

    script:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    samtools stats    -@ ${task.cpus} --reference ${fasta} ${bam} > ${prefix}.stats
    samtools flagstat -@ ${task.cpus} ${bam}                      > ${prefix}.flagstat
    samtools coverage ${bam}                                      > ${prefix}.coverage

    # One tidy row per sample. samtools stats is authoritative but unreadable;
    # the numbers people actually ask for are scattered across three files.
    sn() { grep -m1 "^SN\\s*\$1" ${prefix}.stats | cut -f3 | tr -d ' '; }
    reads=\$(sn 'raw total sequences:')
    mapped=\$(sn 'reads mapped:')
    paired=\$(sn 'reads properly paired:')
    dups=\$(sn 'reads duplicated:')

    # coverage/meandepth are length-weighted over contigs that actually carry
    # reads: a chr-subset BAM still lists every contig in its header, and
    # including the empty ones would divide the depth by the whole genome.
    read -r cov depth <<<"\$(awk 'NR>1 && \$4>0 {b+=\$3-\$2; c+=\$6*(\$3-\$2); d+=\$7*(\$3-\$2)}
                             END{ if(b>0) printf "%.2f %.2f", c/b, d/b; else print "0 0" }' ${prefix}.coverage)"

    pct() { awk -v n="\$1" -v d="\$2" 'BEGIN{ printf "%.2f", (d>0 ? 100*n/d : 0) }'; }

    {
      printf 'sample\\treads\\tmapped_pct\\tproperly_paired_pct\\tduplicate_pct\\tmean_depth\\tcoverage_pct\\n'
      printf '%s\\t%s\\t%s\\t%s\\t%s\\t%s\\t%s\\n' \\
        "${meta.id}" "\${reads:-0}" "\$(pct "\${mapped:-0}" "\${reads:-0}")" \\
        "\$(pct "\${paired:-0}" "\${reads:-0}")" "\$(pct "\${dups:-0}" "\${reads:-0}")" \\
        "\${depth:-0}" "\${cov:-0}"
    } > ${prefix}.metrics.tsv

    cat <<-END_VERSIONS > versions.yml
    "${task.process}":
        samtools: \$(samtools --version | head -1 | sed 's/samtools //')
    END_VERSIONS
    """

    stub:
    def prefix = task.ext.prefix ?: "${meta.id}"
    """
    touch ${prefix}.stats ${prefix}.flagstat ${prefix}.coverage
    printf 'sample\\treads\\tmapped_pct\\tproperly_paired_pct\\tduplicate_pct\\tmean_depth\\tcoverage_pct\\n${meta.id}\\t0\\t0\\t0\\t0\\t0\\t0\\n' > ${prefix}.metrics.tsv
    echo '"${task.process}": {samtools: stub}' > versions.yml
    """
}
