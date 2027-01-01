#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func listTakeLastReadsOnlyTheRequestedSuffix(mode: EmitMode) throws {
        let ownStdlib = try ownStdlibLibrary()
        let runtime = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let consumer = """
                package suffixconsumer
                fun <T> suffix(values: List<T>, n: Int): List<T> = values.takeLast(n)
                """
            let oracle = """
                import suffixconsumer.suffix
                class Tracked(private val values: List<Int>) : java.util.AbstractList<Int>() {
                    val trace = mutableListOf<String>()
                    override val size: Int get() { trace.add("size"); return values.size }
                    override fun get(index: Int): Int { trace.add("get:$index"); return values[index] }
                    override fun iterator(): MutableIterator<Int> {
                        trace.add("iterator")
                        return super.iterator()
                    }
                    override fun listIterator(index: Int): MutableListIterator<Int> {
                        trace.add("listIterator:$index")
                        return super.listIterator(index)
                    }
                }
                class Indexed(private val values: List<Int>) : java.util.AbstractList<Int>(), RandomAccess {
                    val trace = mutableListOf<String>()
                    override val size: Int get() { trace.add("size"); return values.size }
                    override fun get(index: Int): Int { trace.add("get:$index"); return values[index] }
                    override fun iterator(): MutableIterator<Int> {
                        trace.add("iterator")
                        return super.iterator()
                    }
                }
                class NullableTail : java.util.AbstractList<String?>(), RandomAccess {
                    val trace = mutableListOf<String>()
                    override val size: Int get() { trace.add("size"); return 3 }
                    override fun get(index: Int): String? {
                        trace.add("get:$index")
                        if (index == 0) error("prefix accessed")
                        return if (index == 1) "x" else null
                    }
                }
                private class Growing : java.util.AbstractList<Int>(), RandomAccess {
                    var reads = 0
                    val trace = mutableListOf<String>()
                    override val size: Int get() { trace.add("size"); return if (reads++ == 0) 4 else 5 }
                    override fun get(index: Int): Int { trace.add("get:$index"); return index }
                }
                fun main() {
                    val growing=Growing()
                    println("growing:${suffix(growing,2)}:${growing.trace}")
                    println("empty:" + suffix(emptyList<Int>(), 1))
                    for(n in listOf(1,2)) {
                        val tail=NullableTail()
                        try { println("nullable:$n:${suffix(tail,n)}:${tail.trace}") }
                        catch(e:IllegalStateException) { println("nullable:$n:${e.message}:${tail.trace}") }
                    }
                    for (n in listOf(0, 1, 2, 5, 6, -1)) {
                        val x = Tracked(listOf(10,20,30,40,50))
                        try { println("iter:$n:${suffix(x,n)}:${x.trace}") }
                        catch (e: IllegalArgumentException) { println("iter:$n:${e.message}:${x.trace}") }
                        val y = Indexed(listOf(10,20,30,40,50))
                        try { println("index:$n:${suffix(y,n)}:${y.trace}") }
                        catch (e: IllegalArgumentException) { println("index:$n:${e.message}:${y.trace}") }
                    }
                }
                """
            let expected = "growing:[2, 3]:[size, get:2, get:3]\nempty:[]\nnullable:1:[null]:[size, size, size, get:2]\nnullable:2:[x, null]:[size, get:1, get:2]\niter:0:[]:[]\nindex:0:[]:[]\niter:1:[50]:[size, size, size, get:4]\nindex:1:[50]:[size, size, size, get:4]\niter:2:[40, 50]:[size, listIterator:3, size, size, get:3, size, get:4, size]\nindex:2:[40, 50]:[size, get:3, get:4]\niter:5:[10, 20, 30, 40, 50]:[size, size, size, iterator, size, get:0, size, get:1, size, get:2, size, get:3, size, get:4, size]\nindex:5:[10, 20, 30, 40, 50]:[size, size, size, iterator, size, get:0, size, get:1, size, get:2, size, get:3, size, get:4, size]\niter:6:[10, 20, 30, 40, 50]:[size, size, size, iterator, size, get:0, size, get:1, size, get:2, size, get:3, size, get:4, size]\nindex:6:[10, 20, 30, 40, 50]:[size, size, size, iterator, size, get:0, size, get:1, size, get:2, size, get:3, size, get:4, size]\niter:-1:Requested element count -1 is less than zero.:[]\nindex:-1:Requested element count -1 is less than zero.:[]\n"
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try oracle.write(to: root.appendingPathComponent("Oracle.kt"), atomically: true, encoding: .utf8)
            let reference = root.appendingPathComponent("reference.jar")
            let referenceBuild = try jvmTool("kotlinc", ["Consumer.kt", "-cp", runtime.joined(separator: ":"), "-d", reference.path], root: root)
            try #require(referenceBuild.exitCode == 0, "\(referenceBuild.stderr)")
            let app = root.appendingPathComponent("oracle.jar")
            let oracleBuild = try jvmTool("kotlinc", ["Oracle.kt", "-cp", reference.path, "-d", app.path], root: root)
            try #require(oracleBuild.exitCode == 0, "\(oracleBuild.stderr)")
            for classpath in [runtime, [ownStdlib.path]] {
                let result = try java(["-Xverify:all", "-cp", ([reference.path, app.path] + classpath).joined(separator: ":"), "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
            }
            for (index, classpath) in [runtime, [ownStdlib.path]].enumerated() {
                let name = "list-take-last-\(index)" + (mode == .jvmJar ? ".jar" : "")
                let (generated, exit, diagnostics) = try m22Build(root: root,
                    sources: [("Consumer.kt", consumer)], name: name, mode: mode, classpath: classpath)
                try #require(exit == 0, "\(diagnostics.map(\.message))")
                let cp = [generated.path, app.path, ownStdlib.path].joined(separator: ":")
                let result = try java(["-Xverify:all", "-cp", cp, "OracleKt"])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout == expected)
                #expect(result.stderr.isEmpty)
                let listing = try jvmTool("javap", ["-c", "-p", "-s", "-classpath", cp, "suffixconsumer.ConsumerKt"], root: root)
                try #require(listing.exitCode == 0, "\(listing.stderr)")
                #expect(listing.stdout.contains("Method kotlin/collections/CollectionsKt.takeLast:(Ljava/util/List;I)Ljava/util/List;"))
            }
        }
    }
}
#endif
