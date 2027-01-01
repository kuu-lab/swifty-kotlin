@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StringNullableQueriesDeclarationTests {
    @Test
    func declaredNullableQueriesRetainReceiverContract() throws {
        let context = try analyze("""
        fun empty(s: String?): Int = if (!s.isNullOrEmpty()) s.length else -1
        fun blank(s: CharSequence?): Int = if (!s.isNullOrBlank()) s.length else -1
        """)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [String] = []
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id) else { continue }
            let name = context.interner.resolve(callee)
            guard ["isNullOrEmpty", "isNullOrBlank"].contains(name) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", name])
            names.append(name)
        }
        #expect(names == ["isNullOrEmpty", "isNullOrBlank"])
    }

    private func analyze(_ source: String) throws -> CompilationContext {
        let manager = SourceManager()
        let input = "nullable-string-declarations.kt"
        _ = manager.addFile(path: input, contents: Data(source.utf8))
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let receiver = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: receiver.path, contents: receiver.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/contracts/ContractFixture.kt", contents: Data("""
        package kotlin.contracts
        @RequiresOptIn annotation class ExperimentalContracts
        interface Returns { infix fun implies(value: Boolean): Unit }
        interface ContractBuilder { fun returns(value: Any?): Returns }
        fun contract(builder: ContractBuilder.() -> Unit) {}
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/NullableStringFixture.kt", contents: Data("""
        package kotlin.text
        import kotlin.contracts.ExperimentalContracts
        import kotlin.contracts.contract
        @OptIn(ExperimentalContracts::class)
        fun CharSequence?.isNullOrEmpty(): Boolean {
            contract { returns(false) implies (this@isNullOrEmpty != null) }
            return this == null
        }
        @OptIn(ExperimentalContracts::class)
        fun CharSequence?.isNullOrBlank(): Boolean {
            contract { returns(false) implies (this@isNullOrBlank != null) }
            return this == null
        }
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringNullableQueriesDeclaration", inputs: [input],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}

@Suite
struct StringEmptyOverloadResolutionTests {
    @Test
    func selectedDependentReturnTypesWidenAndKeepSafeCallNullability() throws {
        let context = try analyze("""
        fun direct(value: String): Any = value.ifEmpty { 41 }
        fun safe(value: String?): Any? = value?.ifBlank { 42 }
        fun nominal(value: CharSequence): Any? = value.ifEmpty { null }
        """)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var count = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            let name: InternedString
            let safe: Bool
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?:
                name = callee
                safe = false
            case let .safeMemberCall(_, callee, _, _, _)?:
                name = callee
                safe = true
            default:
                continue
            }
            guard ["ifEmpty", "ifBlank"].contains(context.interner.resolve(name)) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let decl = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(decl.fqName.map(context.interner.resolve) == ["kotlin", "text", context.interner.resolve(name)])
            #expect(binding.substitutedTypeArguments.count == 2)
            let result = try #require(sema.bindings.exprType(for: id))
            #expect(result != sema.types.stringType && result != sema.types.makeNullable(sema.types.stringType))
            if safe {
                #expect(sema.types.makeNonNullable(result) != result)
            }
            count += 1
        }
        #expect(count == 3)
    }

    @Test
    func missingOrInapplicableHelpersAreDiagnosed() throws {
        for name in ["ifEmpty", "ifBlank"] {
            let context = try analyze("fun invalid(value: String) { value.\(name)(41) }")
            #expect(context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func analyze(_ source: String) throws -> CompilationContext {
        let path = "string-empty-overload.kt"
        let manager = SourceManager()
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let sources = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(sources.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/EmptyOverloadFixture.kt", contents: Data("""
        package kotlin.text
        fun <C, R> C.ifEmpty(defaultValue: () -> R): R where C : CharSequence, C : R = defaultValue()
        fun <C, R> C.ifBlank(defaultValue: () -> R): R where C : CharSequence, C : R = defaultValue()
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringEmptyOverload", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        return context
    }
}

@Suite
struct StringToCollectionOrdinaryTests {
    @Test(arguments: [false, true])
    func typedAndUntypedDestinationUseOrdinaryResolution(nested: Bool) throws {
        let source = """
        fun String.toCollection(value: Int): String = "lexical"
        fun user(s: String?): String? = s?.toCollection(2)
        fun typed(s: String, chars: CharSequence, d: MutableList<Char>, any: MutableList<Any>): MutableList<Char> {
            val copy: MutableList<Any> = chars.toCollection(any)
            val result: MutableList<Char> = s.toCollection(d)
            return result
        }
        """ + (nested ? """
        \nfun nested(chars: CharSequence): Char {
            val inferred = chars.toCollection(makeDestination())
            return inferred[0]
        }
        fun expected(chars: CharSequence): MutableList<Any> = chars.toCollection(makeDestination())
        """ : "")
        let manager = SourceManager()
        let path = "string-to-collection.kt"
        _ = manager.addFile(path: path, contents: Data(source.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let charSequence = try #require(bundled.first { $0.path == "__bundled_kotlin/CharSequence.kt" })
        _ = manager.addFile(path: charSequence.path, contents: charSequence.contents, origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/collections/Destination.kt", contents: Data("""
        package kotlin.collections
        interface MutableCollection<E> { fun add(value: E): Boolean }
        interface MutableList<E> : MutableCollection<E> { operator fun get(index: Int): E }
        external fun <T> makeDestination(): MutableList<T>
        """.utf8), origin: .bundledStdlib)
        _ = manager.addFile(path: "__bundled_kotlin/text/ToCollection.kt", contents: Data("""
        package kotlin.text
        fun <C : MutableCollection<in Char>> CharSequence.toCollection(destination: C): C = destination
        """.utf8), origin: .bundledStdlib)
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringToCollectionOrdinary", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var names: [[String]] = []
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                guard context.interner.resolve(callee) == "toCollection" else { continue }
                let binding = try #require(sema.bindings.callBinding(for: id))
                let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
                names.append(symbol.fqName.map(context.interner.resolve))
            default:
                continue
            }
        }
        let kotlin = ["kotlin", "text", "toCollection"]
        #expect(names == [["toCollection"], kotlin, kotlin] + (nested ? [kotlin, kotlin] : []))
    }
}

@Suite
struct StringSequenceDeclarationResolutionTests {
    @Test(arguments: [false, true])
    func noArgumentFallbackDoesNotEraseTypeArguments(safe: Bool) throws {
        let access = safe ? "?." : "."
        let receiverType = safe ? "String?" : "String"
        let context = makeContextFromSource("""
        fun String.lines(): Int = 1
        fun String.lineSequence(): Int = 2
        fun String.asSequence(): Int = 3
        fun test(x: \(receiverType)) {
            x\(access)lines<Int>()
            x\(access)lineSequence<Int>()
            x\(access)asSequence<Int>()
        }
        """, includeStdlib: false)
        try runSema(context)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        for name in ["lines", "lineSequence", "asSequence"] {
            let call = try #require(firstExprID(in: ast) { _, expr in
                switch expr {
                case let .memberCall(_, callee, _, _, _), let .safeMemberCall(_, callee, _, _, _):
                    return context.interner.resolve(callee) == name
                default: return false
                }
            })
            let range = try #require(ast.arena.exprRange(call))
            #expect(sema.bindings.callBinding(for: call) == nil)
            #expect(context.errorDiagnostics.contains { diagnostic in
                diagnostic.primaryRange.map { range.contains($0) } == true
            }, "Expected a declaration diagnostic for \(name), not fallback success")
        }
    }

    @Test
    func ordinaryGenericExtensionStillAcceptsItsOwnTypeArgument() throws {
        let context = makeContextFromSource("""
        fun String.lines(): Int = 1
        fun <T : String> String.lines(): T = this as T
        fun ordinary(x: String): String = x.lines<String>()
        """, includeStdlib: false)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let call = try #require(firstExprID(in: ast) { _, expr in
            if case let .memberCall(_, callee, _, _, _) = expr { return context.interner.resolve(callee) == "lines" }
            return false
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.typeParameterSymbols.count == 1)
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName.map(context.interner.resolve) == ["lines"])
        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
    }
}

@Suite
struct CollectionAsSequenceDeclarationTests {
    enum ContextualArgument: CaseIterable {
        case call, template, mutableLocal

        var expression: String {
            switch self {
            case .call: "marker()"
            case .template: "\"${marker()}\""
            case .mutableLocal: "mutable"
            }
        }
    }

    @Test(arguments: ContextualArgument.allCases)
    func userExtensionsUseOrdinaryResolutionWithoutAProbe(_ argument: ContextualArgument) throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun Collection<Int>.asSequence(marker: String, suffix: String = "custom"): String = suffix + marker
            """,
            """
            package witness
            import alternate.asSequence
            fun marker(): String = "hello"
            fun use(values: Collection<Int>): String {
                var mutable = "value"
                return values.asSequence(marker = \(argument.expression))
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, args, _) = expression, args.count == 1,
                  name == ctx.interner.intern("asSequence") else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "asSequence"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}

#if canImport(Testing)
@Suite
struct CollectionAsSequenceBootstrapTests {
    @Test(arguments: ["List<Int>", "MutableList<Int>", "Array<Int>", "LongArray"])
    func existingNativeBootstrapCallsStillResolve(receiver: String) throws {
        let ctx = try kirContext(from: """
        fun probe(v: \(receiver)) = v.asSequence()
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        _ = try #require(ctx.kir)
    }
}
#endif

@Suite
struct StringOrdinaryLookupTests {
    @Test
    func actualTextDeclarationsRetainAliasLexicalAndSafeReceiverSelection() throws {
        let manager = SourceManager()
        let path = "ordinary-string-lookup.kt"
        let user = manager.addFile(path: path, contents: Data("""
        package client
        import kotlin.text.toBooleanStrictOrNull as parseStrict
        fun plain(s: String): Boolean? = s.parseStrict()
        fun safe(s: String?): Boolean? = s?.parseStrict()
        fun lexical(s: String): Int {
            fun String.parseStrict(value: Int): Int = value
            return s.parseStrict(5)
        }
        fun iterate(s: String, action: (Int, Char) -> Unit): Unit = s.forEachIndexed(action = action)
        fun nominal(s: CharSequence, action: (Int, Char) -> Unit): Unit = s.forEachIndexed(action)
        fun safeIterate(s: String?, action: (Int, Char) -> Unit): Unit? = s?.forEachIndexed(action)
        """.utf8))
        let bundled = try BundledStdlib.collectBundledStdlibSources()
        let names = ["__bundled_kotlin/CharSequence.kt",
                     "__bundled_kotlin/text/StringsParsingBoolean.kt",
                     "__bundled_kotlin/text/CharSequenceForEach.kt"]
        var sourceIDs: [String: FileID] = [:]
        for name in names {
            let source = try #require(bundled.first { $0.path == name })
            sourceIDs[name] = manager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        // Include the real exception constructor dependency without pulling unrelated stack APIs.
        func text(_ name: String) throws -> String {
            String(decoding: try #require(bundled.first { $0.path == "__bundled_kotlin/" + name }).contents, as: UTF8.self)
        }
        func section(_ source: String, _ begin: String, _ end: String) throws -> String {
            let lower = try #require(source.range(of: begin)).lowerBound
            let upper = try #require(source.range(of: end, range: lower..<source.endIndex)).lowerBound
            return String(source[lower..<upper])
        }
        let throwable = try text("Throwable.kt"), exceptions = try text("Exceptions.kt")
        let support = "package kotlin\nimport kotlin.internal.KsSymbolName\n" + (try [
            section(throwable, "public open class Throwable {", "public fun Throwable.initCause("),
            section(throwable, "@KsSymbolName(\"__kk_throwable_message\")", "@KsSymbolName(\"__kk_throwable_stackTrace\")"),
            section(throwable, "@KsSymbolName(\"__kk_throwable_toString\")", "@KsSymbolName(\"__kk_printStderr\")"),
            section(exceptions, "public open class Exception :", "public open class IllegalAccessException :"),
            section(exceptions, "public open class IllegalArgumentException :", "public open class ConcurrentModificationException :"),
        ].joined(separator: "\n"))
        _ = manager.addFile(path: "__bundled_kotlin/TestStringExceptionSupport.kt", contents: Data(support.utf8), origin: .bundledStdlib)
        for name in ["__bundled_kotlin/internal/Annotations.kt", "__bundled_kotlin/RuntimeException/Stdlib.kt"] {
            let source = try #require(bundled.first { $0.path == name })
            _ = manager.addFile(path: name, contents: source.contents, origin: .bundledStdlib)
        }
        let context = CompilationContext(
            options: CompilerOptions(moduleName: "StringOrdinaryLookup", inputs: [path],
                outputPath: "unused.kir", emit: .kirDump, target: .hostDefault(),
                includeStdlib: false, allowDefaultStdlibLibrary: false),
            sourceManager: manager, diagnostics: DiagnosticEngine(), interner: StringInterner()
        )
        try runFrontendSyntaxPhases(context)
        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        var counts = [0, 0, 0]
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            let (callee, args, range, safe): (InternedString, [CallArgument], SourceRange, Bool)
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, arguments, site)?:
                (callee, args, range, safe) = (name, arguments, site, false)
            case let .safeMemberCall(_, name, _, arguments, site)?:
                (callee, args, range, safe) = (name, arguments, site, true)
            default: continue
            }
            guard range.start.file == user, ["parseStrict", "forEachIndexed"].contains(context.interner.resolve(callee)) else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            if context.interner.resolve(callee) == "parseStrict", args.isEmpty {
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "toBooleanStrictOrNull"])
                #expect(symbol.declSite?.start.file == sourceIDs[names[1]])
                #expect(signature.receiverType == sema.types.stringType)
                #expect(binding.parameterMapping.isEmpty)
                #expect(sema.bindings.exprType(for: id) == sema.types.makeNullable(sema.types.booleanType))
                counts[0] += 1
            } else if context.interner.resolve(callee) == "parseStrict" {
                #expect(symbol.declSite?.start.file == user)
                #expect(signature.receiverType == sema.types.stringType)
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                counts[1] += 1
            } else {
                #expect(symbol.fqName.map(context.interner.resolve) == ["kotlin", "text", "forEachIndexed"])
                #expect(symbol.declSite?.start.file == sourceIDs[names[2]])
                let receiver = try #require(signature.receiverType)
                guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected nominal CharSequence receiver")
                    continue
                }
                #expect(owner.classSymbol == sema.types.charSequenceInterfaceSymbol)
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == (safe ? sema.types.makeNullable(sema.types.unitType) : sema.types.unitType))
                counts[2] += 1
            }
        }
        #expect(counts == [2, 1, 3])
    }

    @Test
    func missingTextDeclarationsRemainUnresolved() throws {
        let ctx = try semaContext(from: """
        fun probe(s: String, action: (Int, Char) -> Unit) {
            s.toBooleanStrictOrNull()
            s.forEachIndexed(action)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var missing = 0
        for offset in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(offset))
            guard case let .memberCall(_, callee, _, _, _)? = ast.arena.expr(id),
                  ["toBooleanStrictOrNull", "forEachIndexed"].contains(ctx.interner.resolve(callee)) else { continue }
            #expect(sema.bindings.callBinding(for: id) == nil)
            missing += 1
        }
        #expect(missing == 2)
    }
}
