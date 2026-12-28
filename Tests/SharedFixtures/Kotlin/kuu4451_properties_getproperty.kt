import java.util.*

fun pick(p: Properties, key: String, fallback: String): String = p.getProperty(key) ?: fallback

fun main() {
    val p = Properties()
    p.setProperty("k", "v")
    // Missing key with default: JVM returns the default, not NPE (KUU-4451).
    println(p.getProperty("x", "d"))
    println(p.getProperty("x"))
    println(p.getProperty("k", "d"))
    // Defaults chain: key absent from both maps still yields the default.
    val p3 = Properties()
    val p2 = Properties(p3)
    println(p2.getProperty("x", "d"))
    p3.setProperty("x", "inherited")
    println(p2.getProperty("x", "d"))
    val namesBase = Properties()
    namesBase.setProperty("inherited", "a")
    namesBase.setProperty("shadow", "b")
    namesBase.put("number", 1)
    val namesChild = Properties(namesBase)
    namesChild.setProperty("child", "c")
    namesChild.setProperty("shadow", "d")
    namesChild.put("inherited", 99)
    val namesSnapshot = namesChild.stringPropertyNames() as MutableSet<String>
    namesBase.setProperty("later", "l")
    namesChild.setProperty("localLater", "l")
    println("string-names-snapshot:${namesSnapshot.sorted()}:${namesChild.stringPropertyNames().sorted()}")
    val namesIterator = namesSnapshot.iterator()
    namesIterator.next()
    val addResult = try { namesSnapshot.add("new"); "none" } catch (_: UnsupportedOperationException) { "UOE" }
    val removeResult = try { namesSnapshot.remove("absent"); "none" } catch (_: UnsupportedOperationException) { "UOE" }
    val clearResult = try { namesSnapshot.clear(); "none" } catch (_: UnsupportedOperationException) { "UOE" }
    val iteratorResult = try { namesIterator.remove(); "none" } catch (_: UnsupportedOperationException) { "UOE" }
    println("string-names-readonly:$addResult:$removeResult:$clearResult:$iteratorResult")
    println("string-names-retained:${namesSnapshot.sorted()}:${namesChild.getProperty("inherited")}")
    println(p.getOrDefault("x", "d"))
    // Same platform-typed elvis LHS shape on another java.util surface.
    val q = java.util.ArrayDeque<String>()
    val s: String = q.poll() ?: "empty"
    println(s)
    println(pick(p, "x", "fb"))
}
