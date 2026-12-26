// DIFF_WASM_JS_EXPORT: probe
// DIFF_SKIP_NATIVE
fun probe(): Long {
    val a = 13L
    return a * a - 171L
}
