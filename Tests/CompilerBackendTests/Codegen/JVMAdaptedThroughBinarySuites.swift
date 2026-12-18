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

@Suite
struct JVMArrayAccessLeanTests {
    @Test
    func preservesPrimitiveUnsignedReferenceAndNestedElements() {
        #expect(LeanJVMArrayAccess.element(of: .reference("[Z", nullable: false)) == .element(.boolean))
        #expect(LeanJVMArrayAccess.element(of: .unsignedArray(.ulong, nullable: true)) == .element(.ulong))
        #expect(LeanJVMArrayAccess.element(of: .reference("[[I", nullable: false)) == .element(.reference("[I", nullable: true)))
        #expect(LeanJVMArrayAccess.element(of: .reference("[L漢字;", nullable: false)) == .element(.reference("漢字", nullable: true)))
        #expect(LeanJVMArrayAccess.element(of: .reference("[Ljava/lang/String", nullable: false)) == .unsupported)
        #expect(LeanJVMArrayAccess.element(of: .string) == .notArray)
    }

    @Test
    func emitsLoadAndStoreOpcodesForAllCarriers() {
        let families: [(JVMValueType, UInt8, UInt8)] = [
            (.int, 0x2e, 0x4f), (.uint, 0x2e, 0x4f), (.ulong, 0x2f, 0x50),
            (.float, 0x30, 0x51), (.double, 0x31, 0x52), (.string, 0x32, 0x53),
            (.boolean, 0x33, 0x54), (.ubyte, 0x33, 0x54), (.char, 0x34, 0x55), (.ushort, 0x35, 0x56),
        ]
        for (type, load, store) in families {
            #expect(LeanJVMArrayAccess.opcode(for: type, store: false) == load)
            #expect(LeanJVMArrayAccess.opcode(for: type, store: true) == store)
        }
    }
}

#endif
