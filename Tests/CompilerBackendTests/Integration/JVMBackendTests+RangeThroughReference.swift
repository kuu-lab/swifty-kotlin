#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func rangeStepLeanPlanEmitsStandardProgressions(mode: EmitMode) throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                println((1..10 step 2).toList())
                println((10 downTo 1 step 3).toList())
                println((1L..6L step 2L).toList())
                println(('a'..'f' step 2).toList())
                try {
                    println((1..5 step 0).toList())
                } catch (e: IllegalArgumentException) {
                    println("zero rejected")
                }
                try {
                    println((1..5 step -2).toList())
                } catch (e: IllegalArgumentException) {
                    println("negative rejected")
                }
            }
            """
            let compiled = try compile(source, root: root, mode: mode)
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let runtime = try m11Runtime()
            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let output = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(output.stdout == "[1, 3, 5, 7, 9]\n[10, 7, 4, 1]\n[1, 3, 5]\n[a, c, e]\nzero rejected\nnegative rejected\n")
            #expect(output.stderr.isEmpty)

            let inspection = try javap(["-c", "-p", "-classpath", artifact, "HelloKt"])
            #expect(inspection.exitCode == 0, "javap failed: \(inspection.stderr)")
            #expect(inspection.stdout.contains("kotlin/ranges/RangesKt.step:(Lkotlin/ranges/IntProgression;I)Lkotlin/ranges/IntProgression;"))
            #expect(inspection.stdout.contains("kotlin/ranges/RangesKt.step:(Lkotlin/ranges/LongProgression;J)Lkotlin/ranges/LongProgression;"))
            #expect(inspection.stdout.contains("kotlin/ranges/RangesKt.step:(Lkotlin/ranges/CharProgression;I)Lkotlin/ranges/CharProgression;"))
        }
    }

    @Test("Invalid step value types remain rejected by JVM compilation")
    func invalidRangeStepValueType() throws {
        try withWorkspace { root in
            let compiled = try compile("""
            fun main() {
                val step: Long = 2L
                println((1..5 step step).toList())
            }
            """, root: root, mode: .jvmClass)
            #expect(compiled.0 != 0)
            #expect(compiled.1.contains { $0.message == "JVM range step requires an Int value." })
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func referenceArrayAsIterableUsesRepositoryStdlib(mode: EmitMode) throws {
        try repositoryStdlibRuntimeRegression(name: "referenceArrayAsIterable", mode: mode)
    }

    @Test
    func referenceArrayAsIterableRunsOfficialKotlinConsumer() throws {
        try officialKotlinRuntimeRegression(name: "referenceArrayAsIterable")
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func referenceArrayAsListUsesRepositoryStdlib(mode: EmitMode) throws {
        try repositoryStdlibRuntimeRegression(name: "referenceArrayAsList", mode: mode)
    }

    @Test
    func referenceArrayAsListRunsOfficialKotlinConsumer() throws {
        try officialKotlinRuntimeRegression(name: "referenceArrayAsList")
    }
}
#endif
