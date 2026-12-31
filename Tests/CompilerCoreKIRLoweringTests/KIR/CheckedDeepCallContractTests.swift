import Foundation
import RuntimeABI
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CheckedDeepEqualsCallTests {
    @Test
    func sourceDeclaredRuntimeCallsCarryAndRethrowABIChannel() throws {
        let path = "checked-runtime-probe.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.internal.checkedBridge
        fun main() {}
        fun probe(a: Any?, b: Any?) { checkedBridge(a, b) }
        """.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/CheckedRuntimeProbe.kt", contents: Data("""
        package kotlin.internal
        @KsSymbolName("__kk_array_contentDeepEquals")
        external fun checkedBridge(a: Any?, b: Any?): Boolean
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "CheckedDeepEqualsCallTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        try BuildKIRPhase().run(context)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let expected: Set<String> = [
            "__kk_array_contentDeepEquals",
        ]
        for name in expected {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(spec.parameters.last?.isThrownResult == true)
        }
        var seen: Set<String> = []
        var slots: Set<KIRExprID> = []
        for instruction in body {
            guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = instruction else { continue }
            let name = context.interner.resolve(callee)
            guard expected.contains(name) else { continue }
            seen.insert(name)
            #expect(canThrow)
            slots.insert(try #require(thrownResult))
        }
        #expect(seen == expected)
        let rethrownSlots = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .rethrow(value) = instruction else { return nil }
            return value
        })
        #expect(slots.isSubset(of: rethrownSlots))
    }
}

@Suite
struct CheckedDeepHashCallTests {
    @Test
    func sourceDeclaredRuntimeCallsCarryAndRethrowABIChannel() throws {
        let path = "checked-runtime-probe.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data("""
        import kotlin.internal.checkedBridge
        fun main() {}
        fun probe(a: Any?) { checkedBridge(a) }
        """.utf8))
        _ = manager.addFile(path: "__bundled_kotlin/CheckedRuntimeProbe.kt", contents: Data("""
        package kotlin.internal
        @KsSymbolName("__kk_array_contentDeepHashCode")
        external fun checkedBridge(a: Any?): Int
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "CheckedDeepHashCallTests", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runSema(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        try BuildKIRPhase().run(context)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let expected: Set<String> = [
            "__kk_array_contentDeepHashCode",
        ]
        for name in expected {
            let spec = try #require(RuntimeABISpec.byName[name])
            #expect(spec.isThrowing)
            #expect(spec.parameters.last?.isThrownResult == true)
        }
        var seen: Set<String> = []
        var slots: Set<KIRExprID> = []
        for instruction in body {
            guard case let .call(_, callee, _, _, canThrow, thrownResult, _, _) = instruction else { continue }
            let name = context.interner.resolve(callee)
            guard expected.contains(name) else { continue }
            seen.insert(name)
            #expect(canThrow)
            slots.insert(try #require(thrownResult))
        }
        #expect(seen == expected)
        let rethrownSlots = Set(body.compactMap { instruction -> KIRExprID? in
            guard case let .rethrow(value) = instruction else { return nil }
            return value
        })
        #expect(slots.isSubset(of: rethrownSlots))
    }
}
