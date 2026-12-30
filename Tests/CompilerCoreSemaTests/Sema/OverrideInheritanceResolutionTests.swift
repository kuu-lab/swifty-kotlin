@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct OverrideModifierInheritanceTests {
    @Test
    func kindRecordSnapshotPreservesValueOrderAndUnobservedReads() throws {
        let symbols = SymbolTable()
        let interner = StringInterner()
        let types = TypeSystem()
        func define(_ name: String, kind: SymbolKind, flags: SymbolFlags = []) -> SymbolID {
            let id = interner.intern(name)
            return symbols.define(kind: kind, name: id, fqName: [id], declSite: nil,
                                  visibility: .public, flags: flags)
        }
        let first = define("first", kind: .function, flags: [.overrideMember])
        _ = define("decoy", kind: .property, flags: [.overrideMember])
        let imported = define("imported", kind: .function, flags: [.importedLibrary])
        let last = define("last", kind: .function)
        // Worker creation is allowed only before installing the module-owned loader.
        let worker = symbols.makeSemaWorkerSymbols()
        var loaded: [SymbolID] = []
        var late: SymbolID?
        symbols.setLazyImportedMetadataLoader { id in
            loaded.append(id)
            if id == imported {
                symbols.insertFlags(.infixFunction, for: first)
                symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: types.unitType), for: id)
                late = define("late", kind: .function)
            }
        }
        defer { symbols.setLazyImportedMetadataLoader(nil) }
        let (snapshot, reads) = symbols.collectOverloadReads { symbols.symbolRecords(ofKind: .function) }
        let expected = symbols.allSymbols().filter { $0.kind == .function }
        #expect(snapshot.map(\.id) == [first, imported, last])
        #expect(snapshot.map(\.id) == expected.map(\.id))
        #expect(snapshot.map(\.flags) == expected.map(\.flags))
        #expect(snapshot.map(\.name) == expected.map(\.name))
        #expect(snapshot.map(\.fqName) == expected.map(\.fqName))
        #expect(snapshot.map(\.visibility) == expected.map(\.visibility))
        #expect(reads.symbolVersions.isEmpty)
        #expect(loaded.isEmpty)
        #expect(symbols.symbolRecords(ofKind: .enumClass).isEmpty)
        #expect(worker.symbolRecords(ofKind: .function).map(\.id) == snapshot.map(\.id))
        // Match in declaration order. A callback may mutate later records or
        // append symbols, but the current matched snapshot still observes the
        // old values and never visits non-function decoys or new IDs.
        var visited: [SymbolID] = []
        let (filtered, matchingReads) = symbols.collectOverloadReads {
            symbols.symbolRecords(ofKind: .function, matching: { record in
                visited.append(record.id)
                return !record.flags.contains(.importedLibrary)
            })
        }
        #expect(visited == [first, imported, last])
        #expect(filtered.map(\.id) == [first, last])
        #expect(matchingReads.symbolVersions.isEmpty)
        visited.removeAll()
        let matching = symbols.symbolRecords(ofKind: .function, matching: { record in
            visited.append(record.id)
            if record.id == first {
                _ = symbols.functionSignature(for: imported)
                symbols.insertFlags(.infixFunction, for: last)
            }
            return !record.flags.contains(.infixFunction)
        })
        #expect(visited == [first, imported, last])
        #expect(matching.map(\.id) == [first, imported, last])
        #expect(matching.map(\.flags) == snapshot.map(\.flags))
        let lateID = try #require(late)
        #expect(loaded == [imported])
        #expect(snapshot.map(\.id) == [first, imported, last])
        #expect(snapshot.first?.flags == [.overrideMember])
        let updated = symbols.symbolRecords(ofKind: .function)
        #expect(updated.map(\.id) == [first, imported, last, lateID])
        #expect(updated.first?.flags.contains(.infixFunction) == true)
        #expect(worker.symbolRecords(ofKind: .function).map(\.id) == snapshot.map(\.id))
    }

    @Test(arguments: [false, true], [false, true])
    func diamondInheritsBothModifiers(reverseDeclarations: Bool, reverseSupertypes: Bool) throws {
        let supertypes = reverseSupertypes ? "Right, Left" : "Left, Right"
        var declarations = [
            "class Leaf : \(supertypes) { override fun plus(n: Int): Int = n }",
            "interface Left : Base { override fun plus(n: Int): Int }",
            "interface Right : Base { override fun plus(n: Int): Int }",
            "interface Base { infix operator fun plus(n: Int): Int }",
        ]
        if reverseDeclarations { declarations.reverse() }
        declarations.append("fun probe(x: Leaf): Int = (x plus 1) + (x + 2)")
        let ctx = try semaContext(from: declarations.joined(separator: "\n"), includeStdlib: false)
        let symbols = try #require(ctx.sema?.symbols)
        for owner in ["Left", "Right", "Leaf"] {
            let name = [owner, "plus"].map { ctx.interner.intern($0) }
            let member = try #require(symbols.lookupAll(fqName: name).first)
            #expect(symbols.symbol(member)?.flags.contains(Self.modifiers) == true)
        }
    }

    @Test
    func onlyTheCycleWithASeedInherits() {
        let graph = MemberGraph()
        let downstream = graph.add("Downstream")
        let first = graph.add("First")
        let second = graph.add("Second")
        let unrelated = graph.add("Unrelated")
        let unrelatedBase = graph.add("UnrelatedBase")
        let seed = graph.add("Seed", flags: Self.modifiers)
        graph.setBases([first], of: downstream)
        graph.setBases([second], of: first)
        graph.setBases([first, seed], of: second)
        graph.setBases([unrelatedBase], of: unrelated)
        graph.setBases([unrelated], of: unrelatedBase)

        graph.inheritModifiers()

        for member in [first, second, downstream] {
            #expect(graph.modifiers(of: member) == Self.modifiers)
        }
        for member in [unrelated, unrelatedBase] {
            #expect(graph.modifiers(of: member).isEmpty)
        }
    }

    @Test
    func preservesImportedAndBundledPropagationBoundaries() {
        let graph = MemberGraph()
        let seed = graph.add("Seed", origin: nil, flags: [.importedLibrary, Self.modifiers])
        let direct = graph.add("Direct")
        let imported = graph.add("Imported", origin: nil, flags: [.importedLibrary, .overrideMember])
        let belowImported = graph.add("BelowImported")
        graph.setBases([seed], of: direct)
        graph.setBases([seed], of: imported)
        graph.setBases([imported], of: belowImported)

        let bundled = graph.add("Bundled", origin: .bundledStdlib)
        let residual = graph.add("Residual", origin: .residualStdlib)
        let withoutSite = graph.add("WithoutSite", origin: nil)
        let belowBundled = graph.add("BelowBundled")
        for member in [bundled, residual, withoutSite] {
            graph.setBases([seed], of: member)
        }
        graph.setBases([bundled], of: belowBundled)

        graph.inheritModifiers()

        #expect(graph.modifiers(of: direct) == Self.modifiers)
        #expect(graph.modifiers(of: imported).isEmpty)
        #expect(graph.modifiers(of: belowImported).isEmpty)
        for member in [bundled, residual, withoutSite, belowBundled] {
            #expect(graph.modifiers(of: member) == .infixFunction)
        }
    }

    private static let modifiers: SymbolFlags = [.infixFunction, .operatorFunction]

    private struct MemberGraph {
        struct Member {
            let owner: SymbolID
            let function: SymbolID
        }

        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let sources = SourceManager()

        func add(_ owner: String, origin: SourceOrigin? = .user, flags: SymbolFlags = .overrideMember) -> Member {
            let ownerName = interner.intern(owner)
            let functionName = interner.intern("plus")
            let site = origin.map {
                let file = sources.addFile(path: owner + ".kt", contents: Data(), origin: $0)
                let location = SourceLocation(file: file, offset: 0)
                return SourceRange(start: location, end: location)
            }
            let ownerID = symbols.define(kind: .interface, name: ownerName, fqName: [ownerName],
                                         declSite: site, visibility: .public)
            let functionID = symbols.define(kind: .function, name: functionName, fqName: [ownerName, functionName],
                                            declSite: site, visibility: .public, flags: flags)
            symbols.setParentSymbol(ownerID, for: functionID)
            symbols.setFunctionSignature(FunctionSignature(parameterTypes: [types.intType], returnType: types.intType),
                                         for: functionID)
            return Member(owner: ownerID, function: functionID)
        }

        func setBases(_ bases: [Member], of member: Member) {
            symbols.setDirectSupertypes(bases.map(\.owner), for: member.owner)
        }

        func inheritModifiers() {
            let phase = DataFlowSemaPhase()
            phase.inheritOperatorModifierForOverrides(symbols: symbols, types: types, sourceManager: sources)
            phase.inheritInfixModifierForOverrides(symbols: symbols, types: types)
        }

        func modifiers(of member: Member) -> SymbolFlags {
            (symbols.symbol(member.function)?.flags ?? []).intersection(OverrideModifierInheritanceTests.modifiers)
        }
    }
}

#if canImport(Testing)
@Suite
struct NearestOverrideCandidatesLeanTests {
    @Test
    func officialOverrideDefaultSuppressionDoesNotSuppressUnrelatedOverrideErrors() throws {
        let ctx = try semaContext(from: """
        interface I { fun f(x: Int = 1): Int }
        class Normal : I { override fun f(x: Int = 2): Int = x }
        class Quiet : I {
            @Suppress("DEFAULT_VALUE_NOT_ALLOWED_IN_OVERRIDE")
            override fun f(x: Int = 2): Int = x
        }
        open class Base { open fun f(x: Int = 1): Int = x }
        @Suppress("DEFAULT_VALUE_NOT_ALLOWED_IN_OVERRIDE")
        class QuietClass : Base() { override fun f(x: Int = 2): Int = x }
        class Ordinary : Base() { override fun f(x: Int): Int = x }
        class Wrong : I {
            @Suppress("DEFAULT_VALUE_NOT_ALLOWED_IN_OVERRIDE")
            override fun f(x: String): Int = 1
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-OVERRIDE-DEFAULT-ARGS", severity: .error).count == 1)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-OVERRIDE-NOTHING", severity: .error).count == 1)
    }


    @Test
    func diamondCallFindsTheSharedProviderThroughAnIntermediateOverride() throws {
        try expectDefaultCall("""
        interface DefaultRoot { fun select(value: Int = 3): Int }
        interface Left : DefaultRoot { override fun select(value: Int): Int }
        interface Right : DefaultRoot
        class Impl : Left, Right { override fun select(value: Int): Int = value }
        fun probe(input: Impl): Int = input.select()
        """, provider: "DefaultRoot", defaultFlags: [true])
    }

    @Test
    func sameArityOverloadDoesNotHideTheDefaultProvider() throws {
        try expectDefaultCall("""
        interface Root { fun select(value: Int = 3): Int }
        interface Branch : Root { fun select(value: String): String }
        class Impl : Branch {
            override fun select(value: String): String = value
            override fun select(value: Int): Int = value
        }
        fun probe(input: Impl): Int = input.select()
        """, provider: "Root", defaultFlags: [true])
    }

    @Test
    func suspendCallInheritsDefaultFromSuspendOverride() throws {
        try expectDefaultCall("""
        interface Root { suspend fun select(value: Int = 3): Int }
        class Impl : Root { override suspend fun select(value: Int): Int = value }
        suspend fun probe(input: Impl): Int = input.select()
        """, provider: "Root", defaultFlags: [true])
    }

    @Test
    func genericOwnerSubstitutionPreservesDefault() throws {
        try expectDefaultCall("""
        interface Root<T> { fun select(value: T, marker: Int = 3): T }
        interface Branch<U> : Root<U>
        class Impl : Branch<String> {
            override fun select(value: String, marker: Int): String = value
        }
        fun probe(input: Impl): String = input.select("value")
        """, provider: "Root", defaultFlags: [false, true], providedArguments: [0: 0])
    }

    private func expectDefaultCall(
        _ source: String,
        provider: String,
        defaultFlags: [Bool],
        providedArguments: [Int: Int] = [:]
    ) throws {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let member = "select"
        let call = try #require(memberCallExprIDs(named: member, in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        let base = try #require(sema.symbols.overrideDefaultsBaseSymbol(for: callee.id))

        #expect(callee.fqName == ["Impl", member].map(ctx.interner.intern))
        #expect(sema.symbols.symbol(base)?.fqName == [provider, member].map(ctx.interner.intern))
        #expect(sema.symbols.functionSignature(for: callee.id)?.valueParameterHasDefaultValues == defaultFlags)
        #expect(binding.parameterMapping == providedArguments)
    }
}
#endif

#if canImport(Testing)
@Suite
struct OverrideOperatorModifierInheritanceTests {
    @Test
    func overrideWithoutKeywordIsUsableAsOperator() throws {
        let source = """
        open class A { open operator fun plus(n: Int) = n }
        class B : A() { override fun plus(n: Int) = n * 2 }
        fun probe(): Int = B() + 1
        """
        let ctx = try operatorContext(source)
        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let bPlus = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("plus")]).first)
        #expect(sema.symbols.symbol(bPlus)?.flags.contains(.operatorFunction) == true)
    }

    @Test
    func modifierPropagatesThroughKeywordlessIntermediateOverrides() throws {
        let source = """
        interface I { operator fun contains(x: Int): Boolean }
        open class A : I { override fun contains(x: Int) = false }
        open class B : A() { override fun contains(x: Int) = x > 0 }
        class C : B() { override fun contains(x: Int) = x % 2 == 0 }
        fun probe(): Boolean = 4 in C() && 1 in B()
        """
        let ctx = try operatorContext(source)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        for owner in ["A", "B", "C"] {
            let member = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern(owner), ctx.interner.intern("contains")]).first)
            #expect(sema.symbols.symbol(member)?.flags.contains(.operatorFunction) == true, "\(owner).contains should inherit operator")
        }
    }

    @Test
    func modifierPropagatesThroughGenericMethodParameters() throws {
        let source = """
        interface Element
        interface Token<T : Element>
        class Item : Element {
            companion object Key : Token<Item>
        }
        interface Context {
            operator fun <T : Element> get(key: Token<T>): T?
        }
        class Empty : Context {
            override fun <T : Element> get(key: Token<T>): T? = null
        }
        fun lookup(): Item? = Empty()[Item]
        """
        let ctx = try operatorContext(source)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let get = try #require(sema.symbols.lookupAll(
            fqName: [ctx.interner.intern("Empty"), ctx.interner.intern("get")]
        ).first)
        #expect(sema.symbols.symbol(get)?.flags.contains(.operatorFunction) == true)
    }

    @Test
    func nonOperatorOverrideStaysNonOperator() throws {
        let source = """
        open class A { open fun plus(n: Int) = n }
        class B : A() { override fun plus(n: Int) = n * 2 }
        """
        let ctx = try operatorContext(source)

        let sema = try #require(ctx.sema)
        let bPlus = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("B"), ctx.interner.intern("plus")]).first)
        #expect(sema.symbols.symbol(bPlus)?.flags.contains(.operatorFunction) == false)
    }

    private func operatorContext(_ source: String) throws -> CompilationContext {
        // These are user-defined operator declarations and builtin arithmetic;
        // no ordinary stdlib surface is required for modifier inheritance.
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(ctx.stdlibSemaSnapshot == nil)
        let file = try #require(ctx.sourceManager.fileID(forPath: ctx.options.inputs[0]))
        #expect(ctx.sourceManager.fileIDs() == [file])
        #expect(ctx.sourceManager.origin(of: file) == .user)
        return ctx
    }
}
#endif
