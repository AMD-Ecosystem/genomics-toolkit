import groovy.json.JsonSlurper

/**
 * Resolves tool name -> fully qualified container reference from
 * containers/manifest.json.
 *
 * GPU images are arch-tagged (`...-rocm7.2.3-gfx950`) because ROCm code objects
 * are not portable across gfx targets; CPU images are not.
 */
class Containers {

    private static Map cache = null

    static synchronized Map manifest(params) {
        if (cache == null) {
            def f = new File(params.container_manifest.toString())
            if (!f.exists())
                throw new IllegalStateException("rocbio: container manifest not found at ${f}")
            cache = new JsonSlurper().parse(f) as Map
        }
        return cache
    }

    static String image(String tool, params) {
        def m = manifest(params)
        def spec = m.images[tool]
        if (spec == null)
            throw new IllegalArgumentException("rocbio: no container defined for '${tool}' in ${params.container_manifest}")

        // explicit per-tool override wins: --container_minimap2 quay.io/me/thing:dev
        def key = "container_${tool}".toString()
        if( params.containsKey(key) && params[key] )
            return params[key].toString()

        def registry = params.container_registry ?: m.registry
        def arch     = params.gfx_arch ?: m.default_arch
        def tag      = spec.gpu ? "${spec.tag}-rocm${m.rocm}-${arch}" : "${spec.tag}"
        return "${registry}:${tag}".toString()
    }

    /** Tools that must be rebuilt when the target gfx arch changes. */
    static List<String> gpuTools(params) {
        manifest(params).images.findAll { k, v -> v.gpu }*.key
    }
}
