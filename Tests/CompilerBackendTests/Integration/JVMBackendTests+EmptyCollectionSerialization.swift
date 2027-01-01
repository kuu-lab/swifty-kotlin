#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledEmptyCollectionSerializationRetainsSingletonIdentity() throws {
        let ownStdlib = try ownStdlibLibrary()
        let officialStdlib = try m11Runtime()
        try withWorkspace { root in
            let source = """
                import java.io.*
                private fun roundtrip(value: Any): Any {
                    val bytes = ByteArrayOutputStream()
                    ObjectOutputStream(bytes).use { it.writeObject(value) }
                    return ObjectInputStream(ByteArrayInputStream(bytes.toByteArray())).use { it.readObject() }
                }
                fun main() {
                    val list = emptyList<String>()
                    val set = emptySet<String>()
                    val map = emptyMap<String,Int>()
                    val copiedList = roundtrip(list) as List<*>
                    val copiedSet = roundtrip(set) as Set<*>
                    val copiedMap = roundtrip(map) as Map<*,*>
                    println("list:${copiedList === list}:${copiedList == list}:${copiedList.hashCode()}")
                    println("set:${copiedSet === set}:${copiedSet == set}:${copiedSet.hashCode()}")
                    println("map:${copiedMap === map}:${copiedMap == map}:${copiedMap.hashCode()}")
                    println("repeat:${roundtrip(copiedList) === list}:${roundtrip(copiedSet) === set}:${roundtrip(copiedMap) === map}")
                    println("views:${copiedMap.keys === map.keys}:${copiedMap.values === map.values}:${copiedMap.entries === map.entries}")
                    println("factory:${listOf<String>() === copiedList}:${setOf<String>() === copiedSet}:${mapOf<String,Int>() === copiedMap}")
                    val nonempty = arrayListOf("a","b")
                    val other = roundtrip(nonempty) as List<*>
                    println("nonempty:${other == nonempty}:${other === nonempty}")
                }
                """
            let expected = "list:true:true:1\nset:true:true:0\nmap:true:true:0\nrepeat:true:true:true\nviews:true:true:true\nfactory:true:true:true\nnonempty:true:false\n"
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            for classpath in [officialStdlib, ownStdlib.path] {
                let result = try java(["-Xverify:all", "-cp", app.path + ":" + classpath, "ProbeKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
        }
    }
}
#endif
