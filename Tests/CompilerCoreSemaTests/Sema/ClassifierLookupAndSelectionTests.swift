@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache

@Suite
struct ClassifierLookupLeanTests {
    private final class DeferredScope: BaseScope {
        var query: () -> [SymbolID] = { [] }

        override func deferredCandidates(for name: InternedString) -> [SymbolID] {
            query()
        }
    }

    @Test(arguments: [true, false])
    func firstLocalOrExplicitMatchStopsFurtherQueries(hasLocal: Bool) {
        let name = StringInterner().intern("Candidate")
        let symbols = SymbolTable()
        let ids = (0..<10).map { SymbolID(rawValue: Int32($0)) }
        var deferredQueries: [String] = []
        var filtered: [SymbolID] = []

        let defaults = DefaultImportScope(parent: nil, symbols: symbols) { _ in
            deferredQueries.append("default")
            return [ids[7]]
        }
        let star = WildcardImportScope(parent: defaults, symbols: symbols) { _ in
            deferredQueries.append("star")
            return [ids[8]]
        }
        let imports = ExplicitImportScope(parent: star, symbols: symbols)
        imports.insertWithAlias(ids[5], asName: name)
        imports.insertWithAlias(ids[6], asName: name)
        let file = FileScope(parent: imports, symbols: symbols)
        file.insertWithAlias(ids[4], asName: name)
        let local = DeferredScope(parent: file, symbols: symbols)
        local.insertWithAlias(ids[0], asName: name)
        local.query = {
            deferredQueries.append("local")
            return [ids[0], ids[2], ids[1]]
        }

        let result = local.lookupClassifier(name) { symbol in
            filtered.append(symbol)
            return symbol != ids[0] && (hasLocal || (symbol != ids[1] && symbol != ids[2]))
        }

        #expect(deferredQueries == ["local"])
        if hasLocal {
            #expect(filtered == [ids[0], ids[2], ids[1]])
            #expect(result == [ids[2], ids[1]])
        } else {
            #expect(filtered == [ids[0], ids[2], ids[1], ids[4], ids[5], ids[6]])
            #expect(result == [ids[5], ids[6]])
        }
    }

    enum WinningTier: CaseIterable {
        case file, builtin, star, defaultImport
    }

    @Test(arguments: WinningTier.allCases)
    func fallbackVisitsEveryScopeAndKeepsFirstMatchingTier(winningTier: WinningTier) {
        let name = StringInterner().intern("Candidate")
        let symbols = SymbolTable()
        let ids = (0..<12).map { SymbolID(rawValue: Int32($0)) }
        var queries: [String] = []
        var filtered: [SymbolID] = []

        let outerDefaults = DefaultImportScope(parent: nil, symbols: symbols) { _ in
            queries.append("outer default")
            return [ids[11]]
        }
        outerDefaults.isKotlinBuiltinClassifier = { _ in
            Issue.record("Only the first matching default scope should classify its candidates")
            return true
        }
        let defaults = DefaultImportScope(parent: outerDefaults, symbols: symbols) { _ in
            queries.append("default")
            return [ids[8], ids[7], ids[9], ids[6]]
        }
        defaults.isKotlinBuiltinClassifier = { symbol in
            queries.append("classify \(symbol.rawValue)")
            return (winningTier == .file || winningTier == .builtin) && (symbol == ids[8] || symbol == ids[9])
        }
        let emptyDefaults = DefaultImportScope(parent: defaults, symbols: symbols) { _ in
            queries.append("empty default")
            return [ids[0]]
        }
        let outerStar = WildcardImportScope(parent: emptyDefaults, symbols: symbols) { _ in
            queries.append("outer star")
            return [ids[5]]
        }
        let star = WildcardImportScope(parent: outerStar, symbols: symbols) { _ in
            queries.append("star")
            return [ids[4], ids[3]]
        }
        star.insertWithAlias(ids[3], asName: name)
        let imports = ExplicitImportScope(parent: star, symbols: symbols)
        imports.insertWithAlias(ids[0], asName: name)
        let package = PackageScope(parent: imports, symbols: symbols)
        package.insertWithAlias(ids[2], asName: name)
        let file = FileScope(parent: package, symbols: symbols)
        file.insertWithAlias(ids[1], asName: name)

        let result = file.lookupClassifier(name) { symbol in
            filtered.append(symbol)
            switch symbol.rawValue {
            case 0: return false
            case 1, 2: return winningTier == .file
            case 3, 4, 5: return winningTier != .defaultImport
            default: return true
            }
        }

        #expect(queries == [
            "star", "outer star", "empty default", "default",
            "classify 8", "classify 7", "classify 9", "classify 6", "outer default",
        ])
        #expect(filtered == [ids[1], ids[2], ids[0], ids[3], ids[4], ids[5], ids[0], ids[8], ids[7], ids[9], ids[6], ids[11]])
        switch winningTier {
        case .file: #expect(result == [ids[1]])
        case .builtin: #expect(result == [ids[8], ids[9]])
        case .star: #expect(result == [ids[3], ids[4]])
        case .defaultImport: #expect(result == [ids[8], ids[7], ids[9], ids[6]])
        }
    }

    @Test
    func lookupWithoutFileBoundaryTreatsImportsAsLocal() {
        let name = StringInterner().intern("Candidate")
        let symbols = SymbolTable()
        let id = SymbolID(rawValue: 0)
        let parent = DeferredScope(parent: nil, symbols: symbols)
        parent.query = {
            Issue.record("A match before the file boundary should stop further queries")
            return []
        }
        let defaults = DefaultImportScope(parent: parent, symbols: symbols) { _ in [id] }
        defaults.isKotlinBuiltinClassifier = { _ in
            Issue.record("A default import before the file boundary should be treated as a local")
            return false
        }

        #expect(defaults.lookupClassifier(name, matching: { _ in true }) == [id])
        #expect(FileScope(parent: nil, symbols: symbols).lookupClassifier(name, matching: { _ in true }).isEmpty)
    }
}

#if canImport(Testing)
import Foundation
@testable import CompilerTestSupport

@Suite
struct NestedClassifierSelectionTests {
    @Test
    func firstTierInheritedNestedConstructorResolves() throws {
        let ctx = try semaContext(from: """
        open class Base { class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func grandparentTierIsReachedWhenParentDeclaresNoNestedClassifier() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val inner: Int) }
        open class Base : GrandBase()
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nearerTierShadowsDeeperTierForSameNestedName() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val deep: String) }
        open class Base : GrandBase() { class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func privateOnlyTierContinuesIntoGrandparent() throws {
        let ctx = try semaContext(from: """
        open class GrandBase { class Entry(val inner: Int) }
        open class Base : GrandBase() { private class Entry(val secret: String) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func protectedNestedClassifierIsAccessibleFromSubclass() throws {
        let ctx = try semaContext(from: """
        open class Base { protected class Entry(val inner: Int) }
        class Child : Base() {
            fun construct(): Int = Entry(1).inner
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
    }

    private func invokeOwnerNames(in source: String) throws -> [String] {
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = ast.arena.exprs.indices.compactMap { index -> String? in
            let id = ExprID(rawValue: Int32(index))
            guard sema.bindings.isInvokeOperatorCall(id),
                  let binding = sema.bindings.callBinding(for: id),
                  let ownerID = sema.symbols.parentSymbol(for: binding.chosenCallee),
                  let owner = sema.symbols.symbol(ownerID)
            else {
                return nil
            }
            return ctx.interner.resolve(owner.name)
        }
        return names
    }

    @Test
    func nestedObjectSelfInvokeIsSelected() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            object Entry { operator fun invoke(text: String): String = "obj:" + text }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["Entry"])
    }

    @Test
    func companionBlockInvokeWinsBeforeSourceCompanionObject() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            class Entry {
                companion { operator fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["$CompanionBlocks"])
    }

    @Test
    func nonOperatorCompanionBlockInvokeDoesNotStopCompanionObjectLookup() throws {
        let names = try invokeOwnerNames(in: """
        interface Contract {
            class Entry {
                companion { fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """)
        #expect(names == ["Companion"])
    }

    @Test
    func invisibleOnlyFirstOperatorSetStopsBeforeSourceCompanionObject() throws {
        let ctx = makeContextFromSource("""
        interface Contract {
            class Entry {
                companion { private operator fun invoke(text: String): String = "block:" + text }
                companion object { operator fun invoke(text: String): String = "object:" + text }
            }
        }
        fun value(): String = Contract.Entry("inner")
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0040"], "\(ctx.diagnostics.diagnostics)")
    }
}
#endif

/// Regression coverage for a supertype-resolution gap: `bindInheritanceEdges`
/// (Sources/CompilerCore/Sema/DataFlow/Inheritance.swift) resolved an
/// unqualified supertype name against the file's own `imports` list using
/// logic that only matched an *explicit* import (`import pkg.Name` or
/// `import pkg.Name as Alias`) by its last path component. A wildcard import
/// (`import pkg.*`) carries no such name component, so a supertype visible
/// only through a wildcard import silently dropped out of `directSupertypes`
/// -- the implementing class ended up with only `kotlin.Any` recorded, even
/// though ordinary expression-level member-call resolution (built via
/// `ScopeBuilder`, a separate code path) saw the wildcard-imported type fine.
/// This produced several symptoms depending on where the missing supertype
/// edge was consulted: unresolved member-function calls through the
/// interface, "no viable overload" at expected-type constructor call sites,
/// and (unverified here) runtime failures for `as`-casts relying on the
/// vtable/itable built from `directSupertypes`.
@Suite
struct WildcardImportSupertypeResolutionTests {
    private let probeSource = """
    package probe

    interface Foo
    """

    @Test
    func testWildcardImportedInterfaceRecordedAsDirectSupertype() throws {
        let mainSource = """
        import probe.*

        class F : Foo
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        let sema = try #require(ctx.sema)
        let fooSym = try #require(ctx.symbol("probe.Foo"))
        let fSym = try #require(ctx.symbol("F"))

        let directSupertypes = sema.symbols.directSupertypes(for: fSym)
        #expect(
            directSupertypes.contains(fooSym),
            "F should list probe.Foo as a direct supertype via the wildcard import, got: \(directSupertypes)"
        )
    }

    @Test
    func testWildcardImportedInterfaceExpectedTypeAssignmentResolves() throws {
        let mainSource = """
        import probe.*

        fun act(f: Foo): String = "handled"

        class F : Foo

        fun useIt(): String {
            val f: Foo = F()
            return act(f)
        }
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        #expect(
            ctx.diagnostics.diagnostics.isEmpty,
            "Expected F() to satisfy the Foo-typed val/parameter via the wildcard import, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    /// The literal task repro: a same-named extension function declared on the
    /// wildcard-imported interface, called on an implementing class instance.
    /// This is the call shape that motivated the original (incorrect) "adjacent
    /// same-name extension functions" hypothesis -- the real defect had nothing
    /// to do with extensions or having two of them; it reproduces with exactly
    /// one, because `F`'s recorded supertypes never included `Foo` at all.
    @Test
    func testWildcardImportedInterfaceExtensionFunctionCallResolves() throws {
        let mainSource = """
        import probe.*

        fun Foo.act(): String = "handled"

        class F : Foo

        fun useIt(): String = F().act()
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        #expect(
            ctx.diagnostics.diagnostics.isEmpty,
            "Expected F().act() to resolve the Foo extension through the wildcard import, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func testWildcardImportedInterfaceAsTypeArgumentResolves() throws {
        let mainSource = """
        import probe.*

        class Box : Comparable<Foo> {
            override fun compareTo(other: Foo): Int = 0
        }
        """

        let ctx = try semaContext(from: [probeSource, mainSource], includeStdlib: true)

        let sema = try #require(ctx.sema)
        let comparableSym = try #require(ctx.symbol("kotlin.Comparable"))
        let boxSym = try #require(ctx.symbol("Box"))

        #expect(
            sema.symbols.directSupertypes(for: boxSym).contains(comparableSym),
            "Box should list kotlin.Comparable as a direct supertype"
        )
        let typeArgs = sema.symbols.supertypeTypeArgs(for: boxSym, supertype: comparableSym)
        #expect(
            !typeArgs.isEmpty,
            "Comparable<Foo>'s type argument should resolve through the wildcard import instead of being dropped"
        )
        #expect(
            ctx.diagnostics.diagnostics.isEmpty,
            "Expected compareTo(other: Foo) to be recognized as an override of Comparable<Foo>.compareTo, got: \(ctx.diagnostics.diagnostics)"
        )
    }

    @Test
    func testExplicitImportTakesPrecedenceOverWildcardImportForSameName() throws {
        let otherProbeSource = """
        package otherprobe

        interface Foo
        """
        let mainSource = """
        import probe.*
        import otherprobe.Foo

        class F : Foo
        """

        let ctx = try semaContext(from: [probeSource, otherProbeSource, mainSource], includeStdlib: true)

        let sema = try #require(ctx.sema)
        let otherFooSym = try #require(ctx.symbol("otherprobe.Foo"))
        let probeFooSym = try #require(ctx.symbol("probe.Foo"))
        let fSym = try #require(ctx.symbol("F"))

        let directSupertypes = sema.symbols.directSupertypes(for: fSym)
        #expect(
            directSupertypes.contains(otherFooSym),
            "F should resolve Foo against the explicit import (otherprobe.Foo), got: \(directSupertypes)"
        )
        #expect(
            !directSupertypes.contains(probeFooSym),
            "F should not also pick up probe.Foo from the wildcard import once the explicit import matches, got: \(directSupertypes)"
        )
    }
}
