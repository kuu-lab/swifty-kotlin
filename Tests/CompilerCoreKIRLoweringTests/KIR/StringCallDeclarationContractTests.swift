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

@Suite
struct SafeJoinToStringDeclarationTests {
    @Test
    func userNamedArgumentsAreNotReplacedWithCollectionDefaults() throws {
        let ctx = try kirContext(from: """
        class Box {
            fun joinToString(limit: Int, b: Int, c: Int): Int = limit * 100 + b * 10 + c
        }
        fun customSafe(box: Box?): Int? = box?.joinToString(limit=1,b=2,c=3)
        fun customDirect(box: Box): Int = box.joinToString(limit=1,b=2,c=3)
        fun customPositional(box: Box?): Int? = box?.joinToString(1,2,3)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        let selected = try #require(sema.symbols.lookup(
            fqName: ["Box", "joinToString"].map(ctx.interner.intern)
        ))
        for name in ["customSafe", "customDirect", "customPositional"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(in: body).first { $0.symbol == selected })
            #expect(call.arguments.count == 4)
            let values = call.arguments.dropFirst().compactMap { operand -> Int64? in
                guard case let .intLiteral(value) = module.arena.expr(operand) else { return nil }
                return value
            }
            #expect(values == [1, 2, 3])
            if name != "customDirect" {
                #expect(body.contains { instruction in
                    if case .jumpIfNotNull = instruction { return true }
                    return false
                })
            }
        }
    }
}

#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharStringPlusBootstrapSafeTests {
    @Test
    func safeBootstrapConcatOnlyEvaluatesArgumentAfterNullGuard() throws {
        let ctx = try kirContext(from: """
        fun suffix(): String = "!"
        fun direct(c: Char): String = c.plus(suffix())
        fun safe(c: Char?): String? = c?.plus(other = suffix())
        fun lexical(c: Char?, s: String): Int? {
            operator fun Char.plus(lexical: String): Int = lexical.length
            return c?.plus(lexical = s)
        }
        """)
        let kir = try #require(ctx.kir)
        let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
            guard case let .function(function) = decl else { return nil }
            return function
        }
        for name in ["direct", "safe"] {
            let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
            let body = function.body
            let suffix = try #require(body.firstIndex {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "suffix"
            })
            let concat = try #require(body.firstIndex {
                guard case let .call(_, callee, args, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "__kk_string_concat_flat" && args.count == 2
            })
            #expect(suffix < concat)
            #expect(!body.contains {
                guard case let .call(nil, callee, _, _, _, _, _, _) = $0 else { return false }
                return ctx.interner.resolve(callee) == "plus"
            })
            if name == "safe" {
                let guardIndex = try #require(body.firstIndex {
                    if case .jumpIfNotNull = $0 { return true }
                    return false
                })
                #expect(guardIndex < suffix)
            }
        }
        let lexical = try #require(functions.first { ctx.interner.resolve($0.name) == "lexical" })
        #expect(lexical.body.contains {
            guard case let .call(symbol?, callee, args, _, _, _, _, _) = $0 else { return false }
            return symbol != .invalid && ctx.interner.resolve(callee) == "plus" && args.count == 2
        })
    }
}
#endif
