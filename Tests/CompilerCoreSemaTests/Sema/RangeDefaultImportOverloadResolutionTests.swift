@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct RangeDefaultImportOverloadResolutionTests {
    @Test
    func lexicalDefaultedExtensionsOutrankBundledRangeExtensions() throws {
        let bundled = """
        package kotlin.ranges
        class IntRange
        fun IntRange.toList(): Int = 1
        fun IntRange.randomOrNull(): Int? = null
        """
        let user = """
        private fun IntRange.toList(marker: String = "list"): String = marker
        private fun IntRange.randomOrNull(marker: String = "random"): String = marker
        fun list(range: IntRange): String = range.toList()
        fun random(range: IntRange?): String? = range?.randomOrNull()
        """
        try withTemporaryFile(contents: user) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = ctx.sourceManager.addFile(
                path: "__bundled_range_import_tier.kt", contents: Data(bundled.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let names = [ctx.interner.intern("toList"), ctx.interner.intern("randomOrNull")]
            var calls = 0
            for (index, expression) in ast.arena.exprs.enumerated() {
                let callee: InternedString
                switch expression {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    callee = name
                default:
                    continue
                }
                guard names.contains(callee) else { continue }
                let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                #expect(signature.parameterTypes == [sema.types.stringType])
                #expect(signature.returnType == sema.types.stringType)
                calls += 1
            }
            #expect(calls == 2)
        }
    }
}
