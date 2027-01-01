#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jvmInlineComparatorSelectorsUseDeclaredBodies(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            fun <T> factory(selector: (T) -> Comparable<*>?): Comparator<T> = compareBy(selector)
            fun main() {
                var trace = ""
                val stored: (String) -> Comparable<*>? = { trace += "S" + it; it.length }
                val cmp = compareBy<String> { trace += "F" + it; it.length }.thenBy { trace += "T" + it; it }
                println(trace)
                println(cmp.compare("a", "bb"))
                println(trace); trace = ""
                println(cmp.compare("bb", "ba"))
                println(trace); trace = ""
                val fromStored = factory(stored)
                println(fromStored.compare("z", "aa"))
                println(trace); trace = ""
                fun value(s: String): String { trace += "V" + s; return s }
                println(compareValuesBy(value("x"), value("yy")) { trace += "C" + it; it.length })
                println(trace); trace = ""
                val receiver = compareBy<String> { trace += "R" + it; it.length }
                val chained = receiver.thenBy(stored)
                println(chained.compare("b", "c"))
                println(trace)
            }
            """
            let result = try compile(source, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            let bytecode = try javap(["-c", "-p", "-classpath", artifact, "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            #expect(!bytecode.stdout.contains("ComparisonsKt__ComparisonsKt.compareBy:"))
            #expect(!bytecode.stdout.contains("ComparisonsKt__ComparisonsKt.thenBy:"))
            #expect(!bytecode.stdout.contains("ComparisonsKt__ComparisonsKt.compareValuesBy:"))
            let actual = try java(["-Xverify:all", "-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(actual.exitCode == 0, "\(actual.stderr)")
            #expect(actual.stderr.isEmpty)
            #expect(actual.stdout == "\n-1\nFaFbb\n1\nFbbFbaTbbTba\n-1\nSzSaa\n-1\nVxVyyCxCyy\n0\nRbRcSbSc\n")
            let reference = try jvmTool("kotlinc", ["hello.kt", "-d", "reference.jar"], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let official = try java(["-Xverify:all", "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            #expect(official.exitCode == 0, "\(official.stderr)")
            #expect(official.stdout == actual.stdout)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func jvmCompareValuesByAllowsOrdinaryInlineNonlocalReturn(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            fun probe(): Int {
                compareValuesBy(1, 2) { return it + 10 }
                return -1
            }
            fun main() { println(probe()) }
            """
            let result = try compile(source, root: root, mode: mode)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let runtime = try m11Runtime()
            let actual = try java(["-Xverify:all", "-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(actual.exitCode == 0, "\(actual.stderr)")
            #expect(actual.stdout == "11\n")
            #expect(actual.stderr.isEmpty)
        }
    }

    @Test(arguments: [
        "fun bad(): Int { compareBy<Int> { return it }; return -1 }",
        "fun bad(c: Comparator<Int>): Int { c.thenBy { return it }; return -1 }",
    ])
    func jvmComparatorCrossinlineRejectsNonlocalReturn(source: String) throws {
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 != 0)
            #expect(result.1.contains { $0.code == "KSWIFTK-SEMA-0042" && $0.severity == .error })
        }
    }
}
#endif
