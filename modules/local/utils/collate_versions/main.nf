process COLLATE_VERSIONS {
    label 'process_single'

    container { Containers.image('base', params) }

    input:
    path versions

    output:
    path 'software_versions.yml', emit: yml

    script:
    """
    cat ${versions} | sort -u > software_versions.yml
    """

    stub:
    "touch software_versions.yml"
}
