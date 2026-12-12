#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct JVMAdaptedReferenceTargetIRTests {
    @Test("adapted bound, unbound, and inner-constructor references emit the expected captures")
    func adaptedReferenceCaptureShapesInIR() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let input = root.appendingPathComponent("AdaptedReferenceCapture.kt")
        try """
            class Target {
                fun add(value: Int, extra: Int = 3): Int = value + extra
            }
            class Outer(val base: Int) {
                inner class Inner(val value: Int, val extra: Int = 5) {
                    fun total(): Int = base + value + extra
                }
                fun make(): (Int) -> Inner = ::Inner
            }
            fun bound(target: Target): (Int) -> Int = target::add
            fun unbound(): (Target, Int) -> Int = Target::add
            """.write(to: input, atomically: true, encoding: .utf8)
        let context = CompilerTestSupport.makeCompilationContext(
            inputs: [input.path],
            moduleName: "AdaptedReferenceCapture",
            emit: .jvmClass,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try CompilerTestSupport.runSema(context)
        try JVMFrontendPhase().run(context)

        let program = try #require(context.jvmProgram)
        let adapters = program.classes.filter {
            $0.superclass == "kotlin/jvm/internal/AdaptedFunctionReference"
        }
        #expect(adapters.count == 3)
        #expect(adapters.contains { adapter in
            adapter.extraFields.count == 1 && adapter.extraFields[0].type.referenceName == "Target"
        })
        #expect(adapters.contains { $0.extraFields.isEmpty })
        #expect(adapters.contains { adapter in
            adapter.extraFields.count == 1 && adapter.extraFields[0].type.referenceName == "Outer"
        })
        let functions = program.functions + program.classes.flatMap(\.functions)
        #expect(functions.filter { $0.reference.name.hasPrefix("$lambdaAdapter") }.count == 3)
    }
}
#endif
