#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledLazySerializationUsesInitializedReplacement() throws {
        let ownStdlib = try ownStdlibLibrary()
        let officialStdlib = try m11Runtime()
        try withWorkspace { root in
            let positive = """
                import java.io.*
                class Captured(val value: String)
                private fun roundtrip(value: Lazy<*>): Lazy<*> {
                    val bytes = ByteArrayOutputStream()
                    ObjectOutputStream(bytes).use { it.writeObject(value) }
                    return ObjectInputStream(ByteArrayInputStream(bytes.toByteArray())).use { it.readObject() as Lazy<*> }
                }
                private fun check(label:String, original: Lazy<*>, count: () -> Int) {
                    println("$label:${original.isInitialized()}:${count()}")
                    try {
                        val copy = roundtrip(original)
                        println("$label:${original.isInitialized()}:${copy.isInitialized()}:${copy.value}:${count()}")
                    } catch (e: NotSerializableException) {
                        println("$label:NotSerializableException:${original.isInitialized()}:${count()}")
                    }
                }
                fun main() {
                    val captured = Captured("value")
                    for (mode in listOf(LazyThreadSafetyMode.SYNCHRONIZED, LazyThreadSafetyMode.PUBLICATION, LazyThreadSafetyMode.NONE)) {
                        var calls = 0
                        check(mode.name, lazy(mode) { ++calls; captured.value }) { calls }
                        var nullCalls = 0
                        check(mode.name + "-null", lazy(mode) { ++nullCalls; null }) { nullCalls }
                    }
                    var calls = 0
                    check("explicit-lock", lazy(Any()) { ++calls; captured.value }) { calls }
                    check("ready", lazyOf("ready")) { 0 }
                    check("ready-null", lazyOf(null)) { 0 }
                }
                """
            let negative = """
                import java.io.*
                class Unserializable
                private fun write(value: Lazy<*>) {
                    val bytes = ByteArrayOutputStream()
                    ObjectOutputStream(bytes).use { it.writeObject(value) }
                }
                private fun roundtrip(value: Lazy<*>): Any? {
                    val bytes = ByteArrayOutputStream()
                    ObjectOutputStream(bytes).use { it.writeObject(value) }
                    return ObjectInputStream(ByteArrayInputStream(bytes.toByteArray())).use { (it.readObject() as Lazy<*>).value }
                }
                fun main() {
                    var calls = 0
                    val retry = lazy { ++calls; if (calls == 1) throw IllegalStateException("retry"); "ok" }
                    try { write(retry); println("unexpected") }
                    catch (e: Exception) { println("${e.javaClass.simpleName}:${retry.isInitialized()}:$calls") }
                    try { println("retry:${roundtrip(retry)}:${retry.isInitialized()}:$calls") }
                    catch (e: Exception) { println("retry:${e.javaClass.simpleName}:${retry.isInitialized()}:$calls") }
                    var badCalls = 0
                    val bad = lazy { ++badCalls; Unserializable() }
                    try { write(bad); println("unexpected") }
                    catch(e:NotSerializableException) { println("value:${bad.isInitialized()}:$badCalls") }
                }
                """
            let fixtures = [
                ("Probe", positive, "SYNCHRONIZED:false:0\nSYNCHRONIZED:true:true:value:1\nSYNCHRONIZED-null:false:0\nSYNCHRONIZED-null:true:true:null:1\nPUBLICATION:false:0\nPUBLICATION:true:true:value:1\nPUBLICATION-null:false:0\nPUBLICATION-null:true:true:null:1\nNONE:false:0\nNONE:true:true:value:1\nNONE-null:false:0\nNONE-null:true:true:null:1\nexplicit-lock:false:0\nexplicit-lock:true:true:value:1\nready:true:0\nready:true:true:ready:0\nready-null:true:0\nready-null:true:true:null:0\n"),
                ("Negative", negative, "IllegalStateException:false:1\nretry:ok:true:2\nvalue:true:1\n"),
            ]
            for (name, source, expected) in fixtures {
                try source.write(to: root.appendingPathComponent(name + ".kt"), atomically: true, encoding: .utf8)
                let app = root.appendingPathComponent(name + ".jar")
                let compiled = try jvmTool("kotlinc", [name + ".kt", "-d", app.path], root: root)
                try #require(compiled.exitCode == 0, "\(compiled.stderr)")
                for classpath in [officialStdlib, ownStdlib.path] {
                    let result = try java(["-Xverify:all", "-cp", app.path + ":" + classpath, name + "Kt"])
                    #expect(result.exitCode == 0, "\(result.stderr)")
                    #expect(result.stdout == expected)
                    #expect(result.stderr.isEmpty)
                }
            }
        }
    }
}
#endif
