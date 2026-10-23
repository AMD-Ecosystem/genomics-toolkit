import groovy.json.JsonSlurper

/**
 * Component name -> published container reference.
 *
 * rocbio consumes the images each component repo already releases; it does not
 * rebuild them. Resolution order, most specific first:
 *
 *   1. --component_image_<name> <ref>   explicit pin for one component
 *   2. registry digest                  immutable, for regulated/reproducible runs
 *   3. registry tag (+ arch suffix)     the convenience path
 *
 * --image_registry rewrites the registry host only, so an air-gapped mirror
 * works without editing the registry file.
 */
class Components {

    private static Map cache = null

    static synchronized Map registry(params) {
        if( cache == null ) {
            def f = new File(params.component_registry.toString())
            if( !f.exists() )
                throw new IllegalStateException("rocbio: component registry not found at ${f}")
            cache = new JsonSlurper().parse(f) as Map
        }
        return cache
    }

    static Map spec(String name, params) {
        def c = registry(params).components[name]
        if( c == null )
            throw new IllegalArgumentException(
                "rocbio: unknown component '${name}'. Known: ${registry(params).components.keySet().join(', ')}")
        return c as Map
    }

    static String arch(params) {
        params.gfx_arch ?: registry(params).default_arch
    }

    static String image(String name, params) {
        def key = "component_image_${name}".toString()
        if( params.containsKey(key) && params[key] )
            return params[key].toString()

        def c = spec(name, params)
        def ref = c.digest ? "${c.image}@${c.digest}" : "${c.image}:${tag(name, params)}"

        def mirror = params.containsKey('image_registry') ? params.image_registry : null
        if( mirror ) {
            def path = c.image.toString()
            // strip the existing registry host if there is one (contains a dot or colon)
            def head = path.tokenize('/')[0]
            if( head.contains('.') || head.contains(':') )
                path = path.substring(head.length() + 1)
            ref = c.digest ? "${mirror}/${path}@${c.digest}" : "${mirror}/${path}:${tag(name, params)}"
        }
        return ref.toString()
    }

    static String tag(String name, params) {
        def c = spec(name, params)
        c.arch_tagged ? "${c.tag}-${arch(params)}".toString() : c.tag.toString()
    }

    static List<String> names(params) {
        new ArrayList<String>(registry(params).components.keySet())
    }

    static List<String> gpuComponents(params) {
        registry(params).components.findAll { k, v -> v.gpu }*.key
    }

    /** Components whose image must match the host gfx arch. */
    static String summary(params) {
        gpuComponents(params).collect { "${it}=${image(it, params)}" }.join(', ')
    }
}
