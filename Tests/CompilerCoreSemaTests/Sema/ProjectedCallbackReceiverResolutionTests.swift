@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ProjectedCallbackReceiverResolutionTests {
    private static let declarations = """
    class Box<T>(val value: T)
    class Cell<T>(var value: T) {
        fun consume(op: (T) -> Int): Int = op(value)
        fun produce(op: () -> T): T = op()
        fun transform(op: (T) -> T): T = op(value)
        fun consumeBox(op: (Box<T>) -> Int): Int = op(Box(value))
        fun consumeNested(op: ((T) -> Int) -> Int): Int = op { 1 }
        fun consumeReceiver(op: T.() -> Int): Int = value.op()
        fun setDirect(arg: T) { value = arg }
    }
    """

    private static let positives = """
    fun covariant(c: Cell<out String>): Int = c.consume { it.length }
    fun covariantValue(c: Cell<out String>, f: (String) -> Int): Int = c.consume(f)
    fun covariantWider(c: Cell<out String>, f: (Any?) -> Int): Int = c.consume(f)
    fun star(c: Cell<*>): Int = c.consume { 3 }
    fun starValue(c: Cell<*>, f: (Any?) -> Int): Int = c.consume(f)
    fun invariant(c: Cell<String>, f: (String) -> Int): Int = c.consume(f)
    fun contravariant(c: Cell<in String>): Int = c.consume { 2 }
    fun extensionCovariant(c: Cell<out String>): Int = c.consumeReceiver { length }
    fun extensionStar(c: Cell<*>): Int = c.consumeReceiver { 1 }
    """

    private static let negatives: [(source: String, member: String, diagnostic: String)] = [
        (#"fun rejected(c: Cell<out String>): String = c.transform { "x" }"#, "transform", "KSWIFTK-SEMA-VAR-OUT"),
        (#"fun rejected(c: Cell<*>): Any? = c.transform { "x" }"#, "transform", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<*>): Any? = c.transform { null }", "transform", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<*>, b: Boolean) = c.transform { if (b) it else null }", "transform", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<out String>) = c.transform { val copy = it; copy }", "transform", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<out String>, d: Cell<out String>) = c.transform { d.value }", "transform", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<out String>, f: (String) -> String) = c.transform(f)", "transform", "KSWIFTK-SEMA-VAR-OUT"),
        (#"fun rejected(c: Cell<out String>): String = c.produce { "x" }"#, "produce", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<*>, f: (String) -> Int): Int = c.consume(f)", "consume", "KSWIFTK-TYPE-0001"),
        ("fun rejected(c: Cell<out String>, f: (Int) -> Int): Int = c.consume(f)", "consume", "KSWIFTK-TYPE-0001"),
        ("fun rejected(c: Cell<out String>, f: (Box<String>) -> Int): Int = c.consumeBox(f)", "consumeBox", "KSWIFTK-SEMA-VAR-OUT"),
        ("fun rejected(c: Cell<out String>, f: ((String) -> Int) -> Int): Int = c.consumeNested(f)", "consumeNested", "KSWIFTK-SEMA-VAR-OUT"),
        (#"fun rejected(c: Cell<out String>) { c.setDirect("x") }"#, "setDirect", "KSWIFTK-SEMA-VAR-OUT"),
    ]

    private func context(_ source: String, libraries: [String] = []) throws -> CompilationContext {
        let path = "/virtual/projected-callback.kt"
        let ctx = makeCompilationContext(inputs: [path], searchPaths: libraries, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        return ctx
    }

    private func withProvider(_ imported: Bool, body: ([String]) throws -> Void) throws {
        guard imported else { try body([]); return }
        let producer = try context(Self.declarations)
        #expect(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "ProjectedCallbackProvider",
            interner: producer.interner, functionLinkNames: [:], includeNonPublic: true
        )
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"ProjectedCallbackProvider","metadata":"metadata.bin"}"#
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try encoder.serializeCompactIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"))
        try body([directory.path])
    }

    private func calls(named names: Set<String>, in ctx: CompilationContext) throws -> [(ExprID, String, SourceRange)] {
        let ast = try #require(ctx.ast)
        return ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  names.contains(ctx.interner.resolve(name))
            else { return nil }
            return (id, ctx.interner.resolve(name), range)
        }.sorted { $0.2.start.offset < $1.2.start.offset }
    }

    @Test(arguments: [false, true])
    func readOnlyCallbacksBindProjectedReceiverMembers(imported: Bool) throws {
        try withProvider(imported) { libraries in
            let source = imported ? Self.positives : Self.declarations + "\n" + Self.positives
            let ctx = try context(source, libraries: libraries)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Cell")]))
            let selected = try calls(named: ["consume", "consumeReceiver"], in: ctx)
            #expect(selected.map { $0.1 } == Array(repeating: "consume", count: 7) + ["consumeReceiver", "consumeReceiver"])
            for (id, name, _) in selected {
                let binding = try #require(sema.bindings.callBinding(for: id))
                #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
                #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == ["Cell", name].map(ctx.interner.intern))
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
            }
        }
    }

    @Test(arguments: [false, true])
    func projectedCallbacksPreserveTheSameCaptureThroughTheBody(imported: Bool) throws {
        try withProvider(imported) { libraries in
            let examples = """
            fun identity(c: Cell<out String>): String = c.transform { it }
            fun starIdentity(c: Cell<*>): Any? = c.transform { it }
            fun nullableIdentity(c: Cell<out String?>): String? = c.transform { value -> value }
            fun named(c: Cell<out String>): String = c.transform(op = { value -> value })
            fun readSame(c: Cell<out String>): String = c.transform { c.value }
            """
            let ctx = try context(imported ? examples : Self.declarations + "\n" + examples, libraries: libraries)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let owner = try #require(sema.symbols.lookupNominal(fqName: [ctx.interner.intern("Cell")]))
            let selected = try calls(named: ["transform"], in: ctx)
            let string = sema.types.stringType
            let expected = [string, sema.types.nullableAnyType, sema.types.makeNullable(string), string, string]
            #expect(selected.count == expected.count)
            var identities = Set<Int>()
            for ((id, name, _), readable) in zip(selected, expected) {
                let binding = try #require(sema.bindings.callBinding(for: id))
                #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
                #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == ["Cell", name].map(ctx.interner.intern))
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == readable)
                guard case let .memberCall(receiver, _, _, args, _) = ast.arena.expr(id),
                      let argument = args.first,
                      let type = sema.bindings.exprType(for: argument.expr),
                      case let .functionType(callback) = sema.types.kind(of: type),
                      case let .typeParam(parameter) = sema.types.kind(of: callback.returnType),
                      let capture = parameter.capture
                else {
                    Issue.record("Expected a captured callback input and output")
                    continue
                }
                #expect(callback.params == [callback.returnType])
                #expect(capture.lower == sema.types.nothingType)
                #expect(capture.upper == readable)
                #expect(capture.writeForbidden)
                let declaration = try #require(sema.bindings.identifierSymbol(for: receiver))
                #expect(capture.origin?.receiverDeclaration == declaration)
                identities.insert(capture.identity)
            }
            #expect(identities.count == expected.count)
        }
    }

    @Test(arguments: [false, true])
    func projectedCallbackReadsRespectTheNullableUpperBound(imported: Bool) throws {
        try withProvider(imported) { libraries in
            let examples = """
            fun asserted(c: Cell<*>): Any? = c.transform { it!! }
            fun nested(c: Cell<out String>): String = c.transform { c.transform { it } }
            fun throwing(c: Cell<out String>, error: Throwable): String = c.transform { throw error }
            fun unsafe(c: Cell<out String?>): String? = c.transform { it.length; it }
            fun assign(c: Cell<*>): Any? = c.transform { val invalid: Any = it; it }
            """
            let ctx = try context(imported ? examples : Self.declarations + "\n" + examples, libraries: libraries)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.map(\.code).sorted() == ["KSWIFTK-SEMA-0026", "KSWIFTK-SEMA-0468"])
            let sema = try #require(ctx.sema)
            let selected = try calls(named: ["transform"], in: ctx)
            #expect(selected.count == 6)
            for (id, _, _) in selected {
                #expect(sema.bindings.callBinding(for: id)?.parameterMapping == [0: 0])
            }
        }
    }

    @Test(arguments: [false, true])
    func projectedCallbacksStillRejectIncompatibleInputsAndWrites(imported: Bool) throws {
        try withProvider(imported) { libraries in
            for row in Self.negatives {
                let source = imported ? row.source : Self.declarations + "\n" + row.source
                let ctx = try context(source, libraries: libraries)
                let sema = try #require(ctx.sema)
                let selected = try calls(named: [row.member], in: ctx)
                let call = try #require(selected.first)
                #expect(selected.count == 1)
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.count == 1, "\(row.source): \(errors)")
                let diagnostic = try #require(errors.first)
                #expect(diagnostic.code == row.diagnostic)
                let range = try #require(diagnostic.primaryRange)
                #expect(range.start.file == call.2.start.file)
                #expect(range.start.offset >= call.2.start.offset && range.end.offset <= call.2.end.offset)
                #expect(sema.bindings.callBinding(for: call.0) == nil)
                #expect(sema.bindings.exprType(for: call.0) == sema.types.errorType)
            }
        }
    }
}

@Suite
struct ProjectedReceiverVariancePolicyTests {
    private struct Fixture {
        let interner: StringInterner
        let sema: SemaModule
        let driver: TypeCheckDriver

        init() {
            let (sema, _, _, interner) = makeSemaModule()
            self.interner = interner
            self.sema = sema
            driver = TypeCheckDriver(
                ast: ASTModule(files: [], arena: ASTArena(), declarationCount: 0, tokenCount: 0),
                sema: sema,
                solver: ConstraintSolver(),
                resolver: OverloadResolver(),
                dataFlow: DataFlowAnalyzer(),
                interner: interner,
                diagnostics: sema.diagnostics
            )
        }

        func function(_ qualifiedName: String) -> SymbolID {
            let name = interner.internQualifiedName(qualifiedName)
            return sema.symbols.define(
                kind: .function, name: name.last!, fqName: name, declSite: nil, visibility: .public
            )
        }

        func allows(_ symbol: SymbolID) -> Bool {
            driver.callChecker.allowsProjectedReceiverUnsafeVariance(symbol, sema: sema, interner: interner)
        }
    }

    @Test
    func usesTheLinkNameBeforeMatchingAnExactOwnerAndMember() {
        let fixture = Fixture()
        let sequenceContains = fixture.function("kotlin.sequences.Sequence.contains")
        fixture.sema.symbols.setExternalLinkName("kk_unknown", for: sequenceContains)
        #expect(fixture.allows(sequenceContains))
        #expect(fixture.allows(fixture.function("kotlin.collections.Map.containsKey")))
        #expect(!fixture.allows(fixture.function("kotlin.collections.Map.containsKey")))
        #expect(!fixture.allows(fixture.function("kotlin.collections.MutableList.contains")))
        #expect(!fixture.allows(fixture.function("user.collections.List.contains")))

        let candidate = fixture.function("user.collections.Set.contains")
        #expect(!fixture.allows(candidate))
        fixture.sema.symbols.setExternalLinkName("__kk_set_contains", for: candidate)
        #expect(fixture.allows(candidate))
    }

    @Test(arguments: ["maxBy", "maxByOrNull", "minBy", "minByOrNull"])
    func retiredListSelectorLinksDoNotGrantUnsafeVariance(member: String) {
        let fixture = Fixture()
        let lookalike = fixture.function("user.collections.List.\(member)")
        fixture.sema.symbols.setExternalLinkName("kk_list_\(member)", for: lookalike)
        #expect(!fixture.allows(lookalike))
        // Keep existing declaration-owner rules, not spellings inferred from ABI.
        #expect(fixture.allows(fixture.function("kotlin.collections.List.\(member)")) == (member != "maxBy"))
    }

    @Test
    func retiredListMaxByOrNullLinkDoesNotGrantUnsafeVariance() {
        let fixture = Fixture()
        let lookalike = fixture.function("user.collections.List.maxByOrNull")
        fixture.sema.symbols.setExternalLinkName("kk_list_maxByOrNull", for: lookalike)
        #expect(!fixture.allows(lookalike))
        #expect(fixture.allows(fixture.function("kotlin.collections.List.maxByOrNull")))
    }

    @Test(arguments: [
        "maxOf", "maxOfOrNull", "minOf", "minOfOrNull", "maxWithOrNull", "minWithOrNull", "maxWith", "minWith",
        "maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull",
    ])
    func retiredListValueAndComparatorLinksDoNotGrantUnsafeVariance(member: String) {
        let fixture = Fixture()
        let lookalike = fixture.function("user.collections.List.\(member)")
        fixture.sema.symbols.setExternalLinkName("kk_list_\(member)", for: lookalike)
        #expect(!fixture.allows(lookalike))
        #expect(fixture.allows(fixture.function("kotlin.collections.List.\(member)")))
    }

    @Test
    func mutableMapRemoveRequiresTheMatchingSignatureAndAnnotation() {
        let fixture = Fixture()
        let remove = fixture.function("kotlin.collections.MutableMap.remove")
        let symbols = fixture.sema.symbols
        let type = fixture.sema.types.anyType
        #expect(!fixture.allows(remove))

        for arity in 0...3 {
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: Array(repeating: type, count: arity), returnType: type),
                for: remove
            )
            symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "user.InlineOnly")], for: remove)
            #expect(fixture.allows(remove) == (arity == 2))

            symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.internal.InlineOnly")], for: remove)
            #expect(fixture.allows(remove) == (arity == 1))
        }
    }
}

#if canImport(Testing)
@Suite struct ProjectedIndexedSetterResolutionTests {
    @Test func projectedSetterUsesLexicalOperatorButWritableMembersStillWin() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            operator fun set(index: Int, value: T) {}
        }
        operator fun Holder<out String>.set(index: Int, value: String) {}
        operator fun Holder<*>.set(index: Int, value: Int) {}
        fun projected(h: Holder<out String>) { h[0] = "extension" }
        fun starred(h: Holder<*>) { h[0] = 42 }
        fun invariant(h: Holder<String>) { h[0] = "member" }
        fun contravariant(h: Holder<in String>) { h[0] = "member" }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let setters = sema.bindings.callBindings.values.compactMap { binding in
            sema.symbols.symbol(binding.chosenCallee)
        }.filter { ctx.interner.resolve($0.name) == "set" }
        #expect(setters.count == 4)
        #expect(setters.filter { $0.fqName.count == 1 }.count == 2)
        #expect(setters.filter { $0.fqName.count == 2 }.count == 2)
    }

    @Test func projectedSetterStillRejectsAnUnrelatedExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            operator fun set(index: Int, value: T) {}
        }
        operator fun Holder<out String>.set(index: Int, value: String) {}
        fun rejected(h: Holder<out Int>) { h[0] = 42 }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif

#if canImport(Testing)
@Suite struct ProjectedMemberExtensionResolutionTests {
    @Test func projectionBlockedMemberDoesNotHideLexicalExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            fun put(value: T): Int = 1
        }
        fun Holder<out String>.put(value: String): Boolean = true
        fun Holder<*>.put(value: Int): Char = 'x'
        fun projected(holder: Holder<out String>): Boolean = holder.put("extension")
        fun starred(holder: Holder<*>): Char = holder.put(42)
        fun invariant(holder: Holder<String>): Int = holder.put("member")
        fun contravariant(holder: Holder<in String>): Int = holder.put("member")
        fun safe(holder: Holder<out String>?): Boolean? = holder?.put("extension")
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func projectedInputStillRequiresAnApplicableExtension() throws {
        let ctx = try semaContext(from: """
        class Holder<T> {
            fun put(value: T): Int = 1
        }
        fun Holder<out String>.put(value: String): Boolean = true
        fun rejected(holder: Holder<out Int>): Int = holder.put(42)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-VAR-OUT", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif
