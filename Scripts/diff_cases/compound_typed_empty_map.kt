// KSWIFTK_EXECUTION_TEST: module=CompoundTypedEmptyMap artifact=fresh
fun main() {
    val scopes = ArrayDeque<MutableMap<String, Boolean>>()
    scopes += mutableMapOf()
    println(scopes.size)
}
