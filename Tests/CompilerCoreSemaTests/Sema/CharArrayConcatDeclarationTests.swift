import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CharArrayConcatDefaultArgumentsTests {
    @Test
    func bundledRangeDeclarationOwnsDefaultAndNamedArguments() throws {
        let source = """
            fun whole(chars: CharArray): String = chars.concatToString()
            fun fromStart(chars: CharArray): String = chars.concatToString(startIndex = 1)
            fun untilEnd(chars: CharArray): String = chars.concatToString(endIndex = 2)
            fun reordered(chars: CharArray): String = chars.concatToString(endIndex = 2, startIndex = 1)
            fun safe(chars: CharArray?): String? = chars?.concatToString(endIndex = 2)
            """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let bundled = try BundledStdlib.collectBundledStdlibSources()
            let declarationPath = "__bundled_kotlin/text/CharArrayConcatToString.kt"
            for name in ["__bundled_kotlin/internal/Annotations.kt", declarationPath] {
                let file = try #require(bundled.first { $0.path == name })
                _ = ctx.sourceManager.addFile(path: file.path, contents: file.contents, origin: .bundledStdlib)
            }
            // The slice implementation only needs the nominal exception surface.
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
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let callIDs = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
                switch expr {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    return ctx.interner.resolve(name) == "concatToString"
                default: return false
                }
            }
            #expect(callIDs.count == 5)
            var mappings: [[Int: Int]] = []
            for call in callIDs {
                let binding = try #require(sema.bindings.callBinding(for: call))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "text", "concatToString"])
                #expect(symbol.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == declarationPath)
                if signature.parameterTypes.count == 2 {
                    #expect(signature.valueParameterHasDefaultValues == [true, true])
                } else {
                    #expect(signature.parameterTypes.isEmpty)
                }
                mappings.append(binding.parameterMapping)
            }
            #expect(mappings.filter { $0 == [:] }.count == 1)
            #expect(mappings.filter { $0 == [0: 0] }.count == 1)
            #expect(mappings.filter { $0 == [0: 1] }.count == 2)
            #expect(mappings.filter { $0 == [0: 1, 1: 0] }.count == 1)
            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            // Bundled functions are not emitted into this stdlib-free client.
            // Calls with omitted parameters must target the declared default stub.
            for name in ["fromStart", "untilEnd", "safe"] {
                let function = try #require(functions.first { ctx.interner.resolve($0.name) == name })
                #expect(function.body.contains { instruction in
                    guard case let .call(symbol, callee, args, _, _, _, _, _) = instruction else { return false }
                    return symbol != nil && ctx.interner.resolve(callee) == "concatToString$default" && args.count == 4
                })
            }
            let reordered = try #require(functions.first { ctx.interner.resolve($0.name) == "reordered" })
            #expect(reordered.body.contains { instruction in
                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction,
                      let symbol else { return false }
                return args.count == 3 && sema.symbols.symbol(symbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "text", "concatToString"]
            })
        }
    }
}

@Suite
struct CharArrayConcatResolutionTests {
    @Test
    func concatRequiresADeclarationWithoutStdlib() throws {
        _ = try semaContext(from: """
        fun direct(values: CharArray): String = values.concatToString()
        fun safe(values: CharArray?): String? = values?.concatToString()
        fun ints(values: IntArray) = values.concatToString()
        fun boxed(values: Array<Char>) = values.concatToString()
        fun wrongLabel(values: CharArray) = values.concatToString(index = 0)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "'concatToString'", count: 5)], includeStdlib: false)
    }

    @Test
    func localAndLexicalConcatExtensionsResolveWithoutStdlib() throws {
        _ = try kirContext(from: """
        fun CharArray.concatToString(): Int = 7
        fun direct(values: CharArray): Int = values.concatToString()
        fun safe(values: CharArray?): Int? = values?.concatToString()
        fun lexical(values: IntArray): String {
            fun IntArray.concatToString(): String = "lexical"
            return values.concatToString()
        }
        """, includeStdlib: false)
    }

    @Test
    func actualCharArrayOverloadsResolveFromKotlinText() throws {
        let context = try semaContext(from: """
        fun direct(values: CharArray): String = values.concatToString()
        fun sliced(values: CharArray): String = values.concatToString(endIndex = 2, startIndex = 1)
        fun safe(values: CharArray?): String? = values?.concatToString()
        """, includeStdlib: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let name = context.interner.intern("concatToString")
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expr in
            switch expr {
            case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                return callee == name
            default:
                return false
            }
        }
        let fqName = ["kotlin", "text", "concatToString"].map(context.interner.intern)
        #expect(calls.count == 3)
        for call in calls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(callee)?.fqName == fqName)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
        }
    }
}
