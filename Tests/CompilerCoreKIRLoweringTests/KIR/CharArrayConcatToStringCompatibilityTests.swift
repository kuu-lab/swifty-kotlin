import Foundation
import Testing
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct CharArrayConcatToStringCompatibilityTests {
    @Test(arguments: [false, true])
    func ordinaryLoweringUsesTheSelectedReceiverOnlyDeclaration(_ nullable: Bool) throws {
        let source = nullable
            ? "fun concat(input: CharArray?): String? = input?.concatToString()"
            : "fun concat(input: CharArray): String = input.concatToString()"
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let bundled = try BundledStdlib.collectBundledStdlibSources()
            let declarationPath = "__bundled_kotlin/text/CharArrayConcatToString.kt"
            for name in ["__bundled_kotlin/internal/Annotations.kt", declarationPath] {
                let file = try #require(bundled.first { $0.path == name })
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
            let exceptions = """
                package kotlin
                open class Throwable
                class IndexOutOfBoundsException : Throwable()
                class IllegalArgumentException : Throwable()
                """
            _ = ctx.sourceManager.addFile(
                path: "__bundled_kotlin/TestSliceExceptions.kt",
                contents: Data(exceptions.utf8), origin: .bundledStdlib
            )
            try runToKIR(ctx)
            #expect(!ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            let body = try findKIRFunctionBody(named: "concat", in: try #require(ctx.kir), interner: ctx.interner)
            let fqName = ["kotlin", "text", "concatToString"].map(ctx.interner.intern)
            let calls = body.filter { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction, let symbol else { return false }
                return sema.symbols.symbol(symbol)?.fqName == fqName
            }
            try #require(calls.count == 1)
            guard case let .call(symbol, _, arguments, result, _, _, _, _) = calls[0], let symbol else {
                Issue.record("Expected a selected receiver-only declaration call")
                return
            }
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(sema.symbols.functionSignature(for: symbol)?.parameterTypes.isEmpty == true)
            #expect(arguments.count == 1)
            #expect(result != nil)
        }
    }
}
