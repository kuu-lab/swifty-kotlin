@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct InlineOnlyImportResolutionTests {
    private func context(_ sources: [String], usePrecompiledStdlib: Bool) -> CompilationContext {
        if usePrecompiledStdlib {
            TestStdlibCache.shared.prepare()
        }
        let userPaths = sources.indices.map { index in
            FileManager.default.temporaryDirectory
                .appendingPathComponent("inline-only-user-\(index)-\(UUID().uuidString).kt").path
        }
        let ctx = makeCompilationContext(
            inputs: userPaths,
            moduleName: "InlineOnlyImportResolution",
            includeStdlib: usePrecompiledStdlib,
            allowDefaultStdlibLibrary: usePrecompiledStdlib
        )
        for (path, source) in zip(userPaths, sources) {
            _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        }

        if !usePrecompiledStdlib {
            let internalAnnotationsPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("inline-only-stdlib-\(UUID().uuidString).kt").path
            _ = ctx.sourceManager.addFile(
                path: internalAnnotationsPath,
                contents: Data("""
                package kotlin.internal

                internal annotation class InlineOnly
                internal annotation class OnlyInputTypes
                """.utf8),
                origin: .bundledStdlib
            )

            let suppressAnnotationPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("inline-only-suppress-annotation-\(UUID().uuidString).kt").path
            _ = ctx.sourceManager.addFile(
                path: suppressAnnotationPath,
                contents: Data("""
                package kotlin

                @kotlin.annotation.Target(kotlin.annotation.AnnotationTarget.FILE)
                annotation class Suppress(vararg val names: String)
                """.utf8),
                origin: .bundledStdlib
            )
        }
        return ctx
    }

    @Test
    func suppressedImportResolvesWhileUnannotatedImportRemainsInaccessible() throws {
        let ctx = context([
            """
            @file:Suppress("INVISIBLE_REFERENCE", "INVISIBLE_MEMBER")
            package repro

            import kotlin.internal.InlineOnly
            import kotlin.internal.OnlyInputTypes

            @InlineOnly
            public inline fun <@OnlyInputTypes T> identity(value: T): T = value

            public inline fun <T> ordinaryInline(value: T): T = value
            """,
            """
            package repro.unsuppressed

            import kotlin.internal.InlineOnly

            public inline fun <T> ordinaryInline(value: T): T = value
            """,
        ], usePrecompiledStdlib: true)

        try runSema(ctx)

        #expect(ctx.options.stdlibLibraryPath != nil)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0044" }, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }
}

@Suite
struct InlineParameterModifierTypeTests {
    @Test func inlineParameterModifiersRequireFunctionTypesNotArbitraryCallableValues() throws {
        let ctx = try semaContext(from: """
        fun interface Action { fun run(): Int }
        class Custom : Function0<Int> { override fun invoke(): Int = 1 }
        class Owner { inline fun member(crossinline x: Int): Int = 0 }
        inline fun primitive(noinline x: Int): Int = 0
        inline fun sam(noinline x: Action): Int = 0
        inline fun collection(noinline x: List<Int>): Int = 0
        inline fun subtype(noinline x: Custom): Int = 0
        inline fun <T> constrained(noinline x: T): Int where T: () -> Int = 0
        inline fun varargCross(crossinline vararg x: () -> Int): Int = 0
        inline fun varargNo(noinline vararg x: () -> Int): Int = 0
        inline fun plain(x: Int): Int = x
        inline fun normal(noinline x: () -> Int): Int = 0
        inline fun cross(crossinline x: () -> Int): Int = x()
        inline fun nominal(noinline x: Function0<Int>): Int = 0
        inline fun nullable(noinline x: (() -> Int)?): Int = 0
        inline fun suspendArg(noinline x: suspend () -> Int): Int = 0
        inline fun extensionArg(crossinline x: Int.() -> Int): Int = 0
        typealias Alias = () -> Int
        inline fun alias(crossinline x: Alias): Int = x()
        @Suppress("ILLEGAL_INLINE_PARAMETER_MODIFIER")
        inline fun quiet(noinline x: Int): Int = x
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-ILLEGAL-INLINE-PARAMETER-MODIFIER", severity: .error).count == 8)
    }
}

@Suite
struct InlineMemberGenericNonLocalReturnInferenceTests {
    /// KUU-4357: the caller's class type parameter must stay rigid while the
    /// generic inline member's result is inferred from the surrounding type.
    @Test func expressionBodyInfersGenericInlineMemberFromNonLocalReturn() throws {
        let ctx = try semaContext(
            from: """
        package probe

        class C<V> {
            private inline fun <T> withLock(proc: () -> T): T = proc()

            fun get(): V? = withLock {
                return null
            }
        }
        """,
            includeStdlib: false
        )

        let diagnostics = ctx.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }
        #expect(!ctx.diagnostics.hasError, Comment(rawValue: diagnostics.joined(separator: " | ")))

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let withLockCall = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == ctx.interner.intern("withLock")
            else {
                return nil
            }
            return id
        }.first
        let call = try #require(withLockCall)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.inlineFunction) == true)
    }
}

@Suite
struct PublicInlineVisibilityTests {
    @Test
    func checksPublicAPIInlineCalls() throws {
        let samples: [(source: String, rejected: Bool)] = [
            ("""
            inline fun around(block: () -> Unit) { block() }
            private inline fun hidden(): Int {
                try { around { return 55 } } finally { println("hidden-finally") }
                return -1
            }
            inline fun exposed(): Int = hidden()
            fun main() { println(exposed()) }
            """, true),
            ("private fun hidden(): Int = 1\ninline fun exposed(): Int = hidden()", true),
            ("internal inline fun hidden(): Int = 1\ninline fun exposed(): Int = hidden()", true),
            ("internal fun hidden(): Int = 1\ninline fun exposed(): Int = hidden()", true),
            ("""
            class Owner private constructor() {
                companion object {
                    inline fun exposed(): Owner = Owner()
                }
            }
            """, true),
            ("""
            private fun hidden(): Int = 1
            @PublishedApi internal inline fun exposed(): Int = hidden()
            """, true),
            ("""
            class Owner {
                private inline fun hidden(): Int = 1
                inline fun exposed(): Int = hidden()
            }
            """, true),
            ("""
            class Owner {
                internal fun hidden(): Int = 1
                inline fun exposed(): Int = this.hidden()
            }
            """, true),
            ("""
            private class Hidden { fun value(): Int = 1 }
            inline fun exposed(): Int = Hidden().value()
            """, true),
            ("""
            open class Owner {
                protected fun hidden(): Int = 1
                inline fun exposed(): Int = hidden()
            }
            """, true),
            ("""
            private fun hidden(): Int = 1
            inline fun exposed(block: () -> Int): Int = block()
            inline fun wrapper(): Int = exposed { hidden() }
            """, true),
            ("""
            private fun hidden(): Int = 1
            inline fun exposed(value: Int = hidden()): Int = value
            """, true),
            ("""
            @PublishedApi internal inline fun hidden(): Int = 55
            inline fun exposed(): Int = hidden()
            """, false),
            ("""
            inline fun around(block: () -> Unit) { block() }
            @PublishedApi internal inline fun hidden(): Int {
                try { around { return 55 } } finally { println("hidden-finally") }
                return -1
            }
            inline fun exposed(): Int = hidden()
            fun main() { println(exposed()) }
            """, false),
            ("""
            @kotlin.PublishedApi internal fun hidden(): Int = 55
            inline fun exposed(): Int = hidden()
            """, false),
            ("""
            private inline fun hidden(): Int = 1
            internal inline fun exposed(): Int = hidden()
            """, false),
            ("""
            private inline fun hidden(): Int = 1
            private inline fun exposed(): Int = hidden()
            fun ordinary(): Int = hidden()
            """, false),
            ("""
            private class Owner {
                private fun hidden(): Int = 1
                inline fun exposed(): Int = hidden()
            }
            """, false),
            ("""
            internal class Owner {
                private fun hidden(): Int = 1
                inline fun exposed(): Int = hidden()
            }
            """, false),
            ("""
            @PublishedApi internal class Owner {
                @PublishedApi internal fun hidden(): Int = 1
                inline fun exposed(): Int = this.hidden()
            }
            """, false),
            ("""
            @PublishedApi internal class Owner
            inline fun exposed(): Any = Owner()
            """, false),
            ("""
            class Owner {
                class Nested @PublishedApi internal constructor()
            }
            inline fun exposed(): Any = Owner.Nested()
            """, false),
            ("""
            inline fun around(block: () -> Unit) { block() }
            fun helper(): Int = 1
            inline fun exposed(): Int = helper()
            """, false),
            ("""
            inline fun exposed(crossinline block: () -> Int): Int {
                val local = { block() }
                return local()
            }
            """, false),
            ("""
            inline fun drive(crossinline block: Int.() -> Unit) {
                val worker = object { fun run() { block(1) } }
                worker.run()
            }
            fun box(): String { drive { }; return "OK" }
            """, false),
            ("""
            fun drive(block: Int.() -> Unit) {
                val worker = object { fun run() { block(1) } }
                worker.run()
            }
            fun box(): String { drive { }; return "OK" }
            """, false),
            ("""
            @Suppress("NON_PUBLIC_CALL_FROM_PUBLIC_INLINE")
            inline fun exposed(): Int = hidden()
            private fun hidden(): Int = 1
            """, false),
        ]
        let sources = samples.enumerated().map { "package sample\($0.offset)\n" + $0.element.source }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, sample) in samples.enumerated() {
                let errors = diagnosticsForPath(paths[index], in: ctx).filter { $0.severity == .error }
                if sample.rejected {
                    #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0045" },
                            "Sample \(index): \(errors)")
                    #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0045" },
                            "Sample \(index): unrelated errors \(errors)")
                } else {
                    #expect(errors.isEmpty, "Sample \(index): \(errors)")
                }
            }
        }
    }
}

@Suite
struct PublicCoroutineBuilderSourceTests {
    @Test
    func allFiveBuildersHaveOneSourceOwner() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        fun prepare(block: suspend () -> Int, completion: Continuation<Int>): Continuation<Unit> =
            block.createCoroutine(completion)
        fun prepareReceiver(block: suspend String.() -> Int, completion: Continuation<Int>): Continuation<Unit> =
            block.createCoroutine("abc", completion)
        fun start(block: suspend () -> Int, completion: Continuation<Int>) = block.startCoroutine(completion)
        fun startReceiver(block: suspend String.() -> Int, completion: Continuation<Int>) =
            block.startCoroutine("abc", completion)
        suspend fun value(): Int = suspendCoroutine<Int> { continuation -> continuation.resume(42) }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")
        let symbols = try #require(ctx.sema?.symbols)
        let prefix = ["kotlin", "coroutines"].map(ctx.interner.intern)
        for (name, count) in [("startCoroutine", 2), ("createCoroutine", 2), ("suspendCoroutine", 1)] {
            let overloads = symbols.lookupAll(fqName: prefix + [ctx.interner.intern(name)])
            #expect(overloads.count == count)
            for symbol in overloads {
                #expect(symbols.isSourceBackedSymbol(symbol))
                #expect(symbols.externalLinkName(for: symbol) == nil)
                if name != "suspendCoroutine" {
                    #expect(symbols.symbol(symbol)?.flags.contains(.inlineFunction) == false)
                }
                let file = try #require(symbols.sourceFileID(for: symbol))
                #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/coroutines/Continuation.kt")
            }
        }
    }
}

@Suite
struct PublicAPIVisibilityTests {
    @Test
    func appliesProtectedPolicyAlongOwnerChain() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        let host = define("Host", kind: .class, visibility: .public, in: symbols, interner: interner)
        let owner = define("Owner", kind: .class, visibility: .protected, in: symbols, interner: interner)
        let member = define("member", kind: .function, visibility: .public, in: symbols, interner: interner)
        let constructor = define(
            "constructor", kind: .constructor, visibility: .public, flags: [.constructorVisibilityInherited],
            in: symbols, interner: interner
        )
        symbols.setParentSymbol(host, for: owner)
        symbols.setParentSymbol(owner, for: member)
        symbols.setParentSymbol(owner, for: constructor)

        let memberSymbol = try #require(symbols.symbol(member))
        let constructorSymbol = try #require(symbols.symbol(constructor))
        #expect(checker.isPublicAPI(memberSymbol, allowProtected: false))
        #expect(!checker.isPublicAPI(constructorSymbol, allowProtected: false))
        #expect(checker.isPublicAPI(constructorSymbol))

        symbols.setJVMPackageAccess([], for: host)
        #expect(!checker.isPublicAPI(memberSymbol))
        #expect(!checker.isPublicAPI(constructorSymbol))

        symbols.setParentSymbol(.invalid, for: constructor)
        #expect(checker.isPublicAPI(constructorSymbol, allowProtected: false))
    }

    @Test
    func readsDeferredCallablesAndOnlyRequiredAnnotations() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let checker = VisibilityChecker(symbols: symbols, interner: interner)
        let function = define("function", kind: .function, visibility: .public, in: symbols, interner: interner)
        let constructor = define(
            "constructor", kind: .constructor, visibility: .public, flags: [.constructorVisibilityInherited],
            in: symbols, interner: interner
        )
        let published = define("published", kind: .class, visibility: .internal, in: symbols, interner: interner)
        let hidden = define("hidden", kind: .property, visibility: .internal, in: symbols, interner: interner)
        symbols.setParentSymbol(published, for: function)
        symbols.setParentSymbol(published, for: constructor)
        symbols.setParentSymbol(published, for: hidden)

        var signatureReads: [SymbolID] = []
        symbols.deferFunctionSignatures([function, constructor, hidden]) { id in
            signatureReads.append(id)
            if id == constructor {
                symbols.setJVMPackageAccess([], for: id)
            }
        }
        var metadataReads: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { id in
            metadataReads.append(id)
            if id == published {
                symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.PublishedApi")], for: id)
            } else if id == hidden {
                symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "other.PublishedApi")], for: id)
            }
        }

        let constructorSymbol = try #require(symbols.symbol(constructor))
        #expect(!checker.isPublicAPI(constructorSymbol))
        #expect(metadataReads.isEmpty)

        let hiddenSymbol = try #require(symbols.symbol(hidden))
        #expect(!checker.isPublicAPI(hiddenSymbol))
        #expect(metadataReads == [hidden])

        let functionSymbol = try #require(symbols.symbol(function))
        #expect(checker.isPublicAPI(functionSymbol, allowProtected: false))
        #expect(metadataReads == [hidden, function, published])
        #expect(signatureReads == [constructor, function])
    }

    @Test
    func diagnosesNonPublicCallsFromPublicInlineFunctions() throws {
        _ = try semaContext(
            from: """
            private fun hidden(): Int = 1
            inline fun exposed(): Int = hidden()
            internal inline fun moduleOnly(): Int = hidden()
            """,
            expecting: [.error("KSWIFTK-SEMA-0045", containing: "'hidden'")],
            includeStdlib: false
        )
    }

    private func define(
        _ name: String, kind: SymbolKind, visibility: Visibility, flags: SymbolFlags = [],
        in symbols: SymbolTable, interner: StringInterner
    ) -> SymbolID {
        let name = interner.intern(name)
        return symbols.define(
            kind: kind, name: name, fqName: [name], declSite: nil, visibility: visibility, flags: flags
        )
    }
}
