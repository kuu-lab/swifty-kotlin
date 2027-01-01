@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BundledFlatMapArgumentLabelTests {
    @Test(arguments: [false, true])
    func unknownLabelDoesNotAcquireBundledFlatMapBinding(safe: Bool) throws {
        let source = """
        fun bad(xs: List<Int>\(safe ? "?" : ""), f: (Int) -> Iterable<Int>) =
            xs\(safe ? "?." : ".")flatMap(wrong = f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            #expect(!sema.bindings.callBindings.values.contains {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
        }
    }

    @Test
    func declaredLabelAndLexicalDifferentLabelResolveTheirOwnDeclarations() throws {
        let source = """
        fun List<Int>.flatMap(wrong: (Int) -> Iterable<Int>): String = "lexical"
        fun lexical(xs: List<Int>, f: (Int) -> Iterable<Int>): String = xs.flatMap(wrong = f)
        fun declared(xs: List<Int>, f: (Int) -> Iterable<Int>): List<Int> = xs.flatMap(transform = f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let flatMaps = sema.bindings.callBindings.values.filter {
                sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("flatMap")
            }
            #expect(flatMaps.count == 2)
            #expect(flatMaps.filter { sema.symbols.sourceFileID(for: $0.chosenCallee) == library }.count == 1)
            #expect(flatMaps.allSatisfy { $0.parameterMapping == [0: 0] })
        }
    }

    @Test(arguments: ["Int", "Int, Int, Int", "String, Int"])
    func invalidExplicitTypeArgumentsDoNotAcquireBundledBinding(typeArguments: String) throws {
        let source = """
        fun bad(xs: List<Int>, f: (Int) -> Iterable<Int>) =
            xs.flatMap<\(typeArguments)>(f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            #expect(!sema.bindings.callBindings.values.contains {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
        }
    }

    @Test
    func correctExplicitTypeArgumentsResolveBundledDeclaration() throws {
        let source = """
        fun good(xs: List<Int>, f: (Int) -> Iterable<Int>): List<Int> =
            xs.flatMap<Int, Int>(f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let binding = try #require(sema.bindings.callBindings.values.first {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
            #expect(binding.parameterMapping == [0: 0])
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.intType])
        }
    }

    @Test(arguments: ["", "f, f", "*spread"])
    func malformedArityOrSpreadDoesNotCreateUnboundCall(arguments: String) throws {
        let source = """
        fun bad(xs: List<Int>, f: (Int) -> Iterable<Int>, spread: Array<(Int) -> Iterable<Int>>) =
            xs.flatMap(\(arguments))
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            #expect(!sema.bindings.callBindings.values.contains {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
        }
    }

    @Test(arguments: ["f", "transform = f"])
    func applicableLexicalTypedCallbackWinsOverBundledEarlyBinding(argument: String) throws {
        let source = """
        fun List<Int>.flatMap(transform: (Int) -> Iterable<Int>): String = "lexical"
        fun lexical(xs: List<Int>, f: (Int) -> Iterable<Int>): String = xs.flatMap(\(argument))
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let flatMap = try #require(sema.bindings.callBindings.values.first {
                sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("flatMap")
            })
            #expect(sema.symbols.sourceFileID(for: flatMap.chosenCallee) != library)
            #expect(flatMap.parameterMapping == [0: 0])
        }
    }

    @Test
    func incompatibleLexicalCallbackDoesNotSuppressBundledOverload() throws {
        let source = """
        fun List<Int>.flatMap(transform: (String) -> Iterable<Int>): String = "lexical"
        fun bundled(xs: List<Int>, f: (Int) -> Iterable<Int>): List<Int> = xs.flatMap(f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
        }
    }

    @Test
    func lexicalLambdaGetsDeclaredContextBeforeBundledInference() throws {
        let source = """
        fun List<Int>.flatMap(transform: (Int) -> Iterable<Int>): String = "lexical"
        fun body(x: Int): Iterable<Int> = null!!
        fun lexical(xs: List<Int>): String = xs.flatMap { body(it) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let binding = try #require(sema.bindings.callBindings.values.first {
                sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("flatMap")
            })
            #expect(sema.symbols.sourceFileID(for: binding.chosenCallee) != library)
        }
    }

    @Test
    func lexicalLambdaReturnMismatchIsNotHiddenByBundledRecovery() throws {
        let source = """
        fun List<Int>.flatMap(transform: (Int) -> String): String = "lexical"
        fun body(x: Int): Iterable<Int> = null!!
        fun bad(xs: List<Int>): List<Int> = xs.flatMap { body(it) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = addBundledDeclaration(ctx)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
        }
    }

    @Test
    func incompatibleLexicalLambdaArityDoesNotSuppressBundledCall() throws {
        let source = """
        fun List<Int>.flatMap(transform: (Int, Int) -> Iterable<Int>): String = "lexical"
        fun body(x: Int): Iterable<Int> = null!!
        fun bundled(xs: List<Int>): List<Int> = xs.flatMap { body(it) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            #expect(sema.bindings.callBindings.values.contains {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
        }
    }

    @Test(arguments: [
        "fun bad(xs: List<Int>?, f: (Int) -> Iterable<Int>) = xs.flatMap(f)",
        "fun <T: List<Int>?> bad(xs: T, f: (Int) -> Iterable<Int>) = xs.flatMap(f)",
    ])
    func nullableReceiverCannotAcquireNonNullBundledBinding(source: String) throws {
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try? runSema(ctx)
            #expect(ctx.diagnostics.hasError)
            let sema = try #require(ctx.sema)
            #expect(!sema.bindings.callBindings.values.contains {
                sema.symbols.sourceFileID(for: $0.chosenCallee) == library
            })
        }
    }

    @Test
    func nullableLexicalExtensionAndSafeBundledCallsRemainApplicable() throws {
        let source = """
        fun List<Int>?.flatMap(transform: (Int) -> Iterable<Int>): String = "nullable"
        fun direct(xs: List<Int>?, f: (Int) -> Iterable<Int>): String = xs.flatMap(f)
        fun safe(xs: List<Int>?, f: (Int) -> Iterable<Int>): String? = xs?.flatMap(f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let calls = sema.bindings.callBindings.values.filter {
                sema.symbols.symbol($0.chosenCallee)?.name == ctx.interner.intern("flatMap")
            }
            #expect(calls.count == 2)
            #expect(calls.allSatisfy { sema.symbols.sourceFileID(for: $0.chosenCallee) != library })
        }
    }

    @Test
    func safeAndNonNullBoundBundledCallsAreUnchanged() throws {
        let source = """
        fun safe(xs: List<Int>?, f: (Int) -> Iterable<Int>): List<Int>? = xs?.flatMap(f)
        fun <T: List<Int>?> bounded(xs: T, f: (Int) -> Iterable<Int>) = xs?.flatMap(f)
        fun <T: List<Int>> good(xs: T, f: (Int) -> Iterable<Int>) = xs.flatMap(f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func contextualLambdaOnBoundedTypeParameterReceiverResolvesBundledOverload() throws {
        let source = """
        fun iterable(x: Int): Iterable<Int> = null!!
        fun <T: List<Int>> lambda(xs: T): List<Int> = xs.flatMap { iterable(it) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            _ = addBundledDeclaration(ctx)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func typedCallbacksResolveBundledIterableAndSequenceOverloads() throws {
        let source = """
        fun iterable(xs: List<Int>, f: (Int) -> Iterable<String>): List<String> = xs.flatMap(f)
        fun sequence(xs: List<Int>, f: (Int) -> Sequence<String>): List<String> = xs.flatMap(transform = f)
        fun safe(xs: List<Int>?, f: (Int) -> Iterable<String>): List<String>? = xs?.flatMap(f)
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let library = addBundledDeclaration(ctx)
            let sequenceLibrary = ctx.sourceManager.addFile(
                path: "__bundled_kotlin/collections/FlatMapSequenceFixture.kt",
                contents: Data("""
                package kotlin.collections
                inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Sequence<R>): List<R> = null!!
                """.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let bindings = sema.bindings.callBindings.values.filter {
                [library, sequenceLibrary].contains(sema.symbols.sourceFileID(for: $0.chosenCallee))
            }
            #expect(bindings.count == 3)
            #expect(bindings.filter { sema.symbols.sourceFileID(for: $0.chosenCallee) == sequenceLibrary }.count == 1)
            #expect(bindings.allSatisfy {
                $0.parameterMapping == [0: 0]
                    && $0.substitutedTypeArguments == [sema.types.intType, sema.types.stringType]
            })
        }
    }

    @Test
    func contextualLambdaWithinOneReceiverOwnerResolvesActualOverloads() throws {
        let source = """
        fun iterable(x: Int): Iterable<String> = null!!
        fun sequence(x: Int): Sequence<String> = null!!
        fun fromCollectionIterable(xs: Collection<Int>): List<String> = xs.flatMap { iterable(it) }
        fun fromCollectionSequence(xs: Collection<Int>): List<String> = xs.flatMap { sequence(it) }
        fun fromIterableIterable(xs: Iterable<Int>): List<String> = xs.flatMap { iterable(it) }
        fun fromIterableSequence(xs: Iterable<Int>): List<String> = xs.flatMap { sequence(it) }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            let iterableLibrary = addBundledDeclaration(ctx)
            let sequenceLibrary = ctx.sourceManager.addFile(
                path: "__bundled_kotlin/collections/FlatMapSequenceLambdaFixture.kt",
                contents: Data("""
                package kotlin.collections
                @OptIn(kotlin.experimental.ExperimentalTypeInference::class)
                @OverloadResolutionByLambdaReturnType
                inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Sequence<R>): List<R> = null!!
                """.utf8), origin: .bundledStdlib
            )
            _ = ctx.sourceManager.addFile(
                path: "__bundled_kotlin/collections/FlatMapListLambdaFixture.kt",
                contents: Data("""
                package kotlin.collections
                inline fun <T, R> List<T>.flatMap(transform: (T) -> Iterable<R>): List<R> = null!!
                """.utf8), origin: .bundledStdlib
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let bindings = sema.bindings.callBindings.values.filter {
                [iterableLibrary, sequenceLibrary].contains(sema.symbols.sourceFileID(for: $0.chosenCallee))
            }
            #expect(bindings.count == 4)
            #expect(bindings.filter { sema.symbols.sourceFileID(for: $0.chosenCallee) == sequenceLibrary }.count == 2)
            #expect(bindings.allSatisfy {
                $0.parameterMapping == [0: 0]
                    && $0.substitutedTypeArguments == [sema.types.intType, sema.types.stringType]
            })
        }
    }

    private func addBundledDeclaration(_ ctx: CompilationContext) -> FileID {
        let declaration = """
        package kotlin.collections
        inline fun <T, R> Iterable<T>.flatMap(transform: (T) -> Iterable<R>): List<R> = null!!
        """
        return ctx.sourceManager.addFile(
            path: "__bundled_kotlin/collections/FlatMapFixture.kt",
            contents: Data(declaration.utf8), origin: .bundledStdlib
        )
    }
}
