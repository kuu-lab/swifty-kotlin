@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ClassMemberScopeDeferredCandidatesTests {
    private struct Fixture {
        let interner: StringInterner
        let symbols: SymbolTable
        let owner: SymbolID
        let base: SymbolID
        let scope: ClassMemberScope
    }

    private func makeFixture() -> Fixture {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let baseName = interner.intern("Base")
        let subName = interner.intern("Sub")
        let base = symbols.define(
            kind: .class, name: baseName, fqName: [baseName], declSite: nil, visibility: .public
        )
        let sub = symbols.define(
            kind: .class, name: subName, fqName: [subName], declSite: nil, visibility: .public
        )
        symbols.setDirectSupertypes([base], for: sub)
        for decoy in ["decoyFunction", "decoyProperty"] {
            let name = interner.intern(decoy)
            let kind: SymbolKind = decoy.hasSuffix("Function") ? .function : .property
            let member = symbols.define(
                kind: kind, name: name, fqName: [baseName, name], declSite: nil, visibility: .public
            )
            symbols.setParentSymbol(base, for: member)
        }
        let scope = ClassMemberScope(parent: nil, symbols: symbols, ownerSymbol: sub, thisType: nil)
        return Fixture(interner: interner, symbols: symbols, owner: sub, base: base, scope: scope)
    }

    private func addNestedClassifier(
        _ fixture: Fixture, name: String, kind: SymbolKind = .class, visibility: Visibility = .public,
        parent: SymbolID? = nil
    ) -> SymbolID {
        let parentSymbol = parent ?? fixture.base
        let nameID = fixture.interner.intern(name)
        guard let parentInfo = fixture.symbols.symbol(parentSymbol) else {
            preconditionFailure("fixture parent missing")
        }
        let symbol = fixture.symbols.define(
            kind: kind, name: nameID,
            fqName: parentInfo.fqName + [nameID],
            declSite: nil, visibility: visibility
        )
        fixture.symbols.setParentSymbol(parentSymbol, for: symbol)
        return symbol
    }

    @Test
    func repeatedLookupReusesMemoWithoutRescanning() {
        let fixture = makeFixture()
        let nested = addNestedClassifier(fixture, name: "Nested")
        fixture.symbols.attribution = TypeCheckAttribution()
        let name = fixture.interner.intern("Nested")

        let first = fixture.scope.deferredCandidates(for: name)
        #expect(first == [nested])
        let scannedAfterFirst = fixture.symbols.attribution?.value(.memberScopeCandidatesScanned) ?? -1
        #expect(scannedAfterFirst > 0)
        let queriesAfterFirst = fixture.symbols.attribution?.value(.memberScopeQueries) ?? -1

        let second = fixture.scope.deferredCandidates(for: name)
        #expect(second == [nested])
        #expect(fixture.symbols.attribution?.value(.memberScopeQueries) == queriesAfterFirst + 1)
        #expect(
            fixture.symbols.attribution?.value(.memberScopeCandidatesScanned) == scannedAfterFirst
        )
    }

    @Test
    func sharedTransitiveBaseKeepsBreadthFirstOrderAndMemoDependencies() {
        let fixture = makeFixture()
        let siblingName = fixture.interner.intern("Sibling")
        let rootName = fixture.interner.intern("Root")
        let sibling = fixture.symbols.define(
            kind: .class, name: siblingName, fqName: [siblingName], declSite: nil, visibility: .public
        )
        let root = fixture.symbols.define(
            kind: .class, name: rootName, fqName: [rootName], declSite: nil, visibility: .public
        )
        // A synthetic diamond at the symbol-table level tests visit-once and
        // ordering independently of Kotlin's single superclass restriction.
        fixture.symbols.setDirectSupertypes([fixture.base, sibling], for: fixture.owner)
        fixture.symbols.setDirectSupertypes([root], for: fixture.base)
        fixture.symbols.setDirectSupertypes([root], for: sibling)
        let own = addNestedClassifier(fixture, name: "Target", parent: fixture.owner)
        let base = addNestedClassifier(fixture, name: "Target")
        let siblingTarget = addNestedClassifier(fixture, name: "Target", parent: sibling)
        let rootTarget = addNestedClassifier(fixture, name: "Target", parent: root)
        let name = fixture.interner.intern("Target")
        fixture.symbols.attribution = TypeCheckAttribution()

        #expect(fixture.scope.deferredCandidates(for: name) == [own, base, siblingTarget, rootTarget])
        let scanned = fixture.symbols.attribution?.value(.memberScopeCandidatesScanned) ?? -1
        #expect(scanned > 0)
        #expect(fixture.scope.deferredCandidates(for: name) == [own, base, siblingTarget, rootTarget])
        #expect(fixture.symbols.attribution?.value(.memberScopeCandidatesScanned) == scanned)

        fixture.symbols.setVisibility(.private, for: rootTarget)
        #expect(fixture.scope.deferredCandidates(for: name) == [own, base, siblingTarget])
        fixture.symbols.setVisibility(.public, for: rootTarget)
        #expect(fixture.scope.deferredCandidates(for: name) == [own, base, siblingTarget, rootTarget])
    }

    @Test
    func newNestedClassifierOnVisitedSupertypeInvalidatesMemo() {
        let fixture = makeFixture()
        fixture.symbols.attribution = TypeCheckAttribution()
        let name = fixture.interner.intern("Target")

        #expect(fixture.scope.deferredCandidates(for: name).isEmpty)

        let added = addNestedClassifier(fixture, name: "Target")
        #expect(fixture.scope.deferredCandidates(for: name) == [added])
    }

    @Test
    func visibilityChangeOnInheritedCandidateInvalidatesMemo() {
        let fixture = makeFixture()
        let nested = addNestedClassifier(fixture, name: "Target")
        fixture.symbols.attribution = TypeCheckAttribution()
        let name = fixture.interner.intern("Target")

        #expect(fixture.scope.deferredCandidates(for: name) == [nested])

        fixture.symbols.setVisibility(.private, for: nested)
        #expect(fixture.scope.deferredCandidates(for: name).isEmpty)

        fixture.symbols.setVisibility(.public, for: nested)
        #expect(fixture.scope.deferredCandidates(for: name) == [nested])
    }

    @Test
    func ownPrivateNestedClassifierRemainsVisibleAcrossMemo() {
        let fixture = makeFixture()
        let nested = addNestedClassifier(
            fixture, name: "PrivateNested", visibility: .private, parent: fixture.owner
        )
        let name = fixture.interner.intern("PrivateNested")

        #expect(fixture.scope.deferredCandidates(for: name) == [nested])
        #expect(fixture.scope.deferredCandidates(for: name) == [nested])
    }

    @Test
    func supertypeEdgeChangeInvalidatesMemo() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let ownerName = interner.intern("Root")
        let owner = symbols.define(
            kind: .class, name: ownerName, fqName: [ownerName], declSite: nil, visibility: .public
        )
        let baseName = interner.intern("AddedBase")
        let base = symbols.define(
            kind: .class, name: baseName, fqName: [baseName], declSite: nil, visibility: .public
        )
        let name = interner.intern("Target")
        let target = symbols.define(
            kind: .class, name: name, fqName: [baseName, name], declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(base, for: target)
        let scope = ClassMemberScope(parent: nil, symbols: symbols, ownerSymbol: owner, thisType: nil)

        #expect(scope.deferredCandidates(for: name).isEmpty)

        symbols.setDirectSupertypes([base], for: owner)
        #expect(scope.deferredCandidates(for: name) == [target])
        #expect(scope.deferredCandidates(for: name) == [target])
    }

    @Test
    func interfaceSupertypeEndsTheWalkAcrossMemo() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let contractName = interner.intern("Contract")
        let contract = symbols.define(
            kind: .interface, name: contractName, fqName: [contractName], declSite: nil, visibility: .public
        )
        let entryName = interner.intern("Entry")
        let entry = symbols.define(
            kind: .class, name: entryName, fqName: [contractName, entryName], declSite: nil, visibility: .public
        )
        symbols.setParentSymbol(contract, for: entry)
        let childName = interner.intern("Child")
        let child = symbols.define(
            kind: .class, name: childName, fqName: [childName], declSite: nil, visibility: .public
        )
        symbols.setDirectSupertypes([contract], for: child)
        let scope = ClassMemberScope(parent: nil, symbols: symbols, ownerSymbol: child, thisType: nil)

        #expect(scope.deferredCandidates(for: entryName).isEmpty)
        #expect(scope.deferredCandidates(for: entryName).isEmpty)
    }

    @Test
    func childrenNamedMatchesChildrenOfFilter() {
        let fixture = makeFixture()
        let target = addNestedClassifier(fixture, name: "Target")
        addNestedClassifier(fixture, name: "Other")

        let all = fixture.symbols.children(of: fixture.base)
        let named = fixture.symbols.children(of: fixture.base, named: fixture.interner.intern("Target"))
        #expect(named == [target])
        #expect(named == all.filter { fixture.symbols.symbol($0)?.name == fixture.interner.intern("Target") })
    }

    @Test
    func reparentedCandidateInvalidatesMemo() {
        let fixture = makeFixture()
        let name = fixture.interner.intern("Target")
        let target = addNestedClassifier(fixture, name: "Target")

        #expect(fixture.scope.deferredCandidates(for: name) == [target])

        let outsideName = fixture.interner.intern("Outside")
        let outside = fixture.symbols.define(
            kind: .class, name: outsideName, fqName: [outsideName], declSite: nil, visibility: .public
        )
        fixture.symbols.setParentSymbol(outside, for: target)
        #expect(fixture.scope.deferredCandidates(for: name).isEmpty)
    }
}

@Suite
struct ClassNameCompanionResultTests {
    @Test
    func tryFinallyResultResolvesCompanionMember() throws {
        let ctx = try semaContext(from: """
        fun box(): String {
            val r = try { ULong } finally { Unit }.MAX_VALUE
            return if (r == ULong.MAX_VALUE) "OK" else "FAIL"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func tryFinallyLocalAliasResolvesCompanionMember() throws {
        let ctx = try semaContext(from: """
        fun box(): String {
            val c = try { ULong } finally { Unit }
            return if (c.MAX_VALUE == ULong.MAX_VALUE) "OK" else "FAIL"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func kt47716PublicShapeResolvesCompanionMember() throws {
        let ctx = try semaContext(from: """
        fun box(): String {
            val r =
                try {
                    ULong
                } finally {
                    UInt.MAX_VALUE
                }.MAX_VALUE
            return if (r == ULong.MAX_VALUE) "OK" else "FAIL"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func compoundExpressionResultsResolveCompanionMember() throws {
        let ctx = try semaContext(from: """
        fun box(): String {
            val fromIf = if (true) ULong else ULong
            val fromWhen = when (true) { true -> ULong; else -> ULong }
            val fromRun = run { ULong }
            val fromLambda = { ULong }()
            val fromElvis = null ?: ULong
            val fromTryCatch = try { ULong } catch (e: Exception) { ULong }
            val fromLabeledReturn = run { return@run ULong }
            val results = listOf(
                fromIf.MAX_VALUE,
                fromWhen.MAX_VALUE,
                fromRun.MAX_VALUE,
                fromLambda.MAX_VALUE,
                fromElvis.MAX_VALUE,
                fromTryCatch.MAX_VALUE,
                fromLabeledReturn.MAX_VALUE
            )
            return if (results.all { it == ULong.MAX_VALUE }) "OK" else "FAIL"
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func missingCompanionMemberStillRejected() throws {
        let ctx = try semaContext(from: """
        fun box(): String {
            val c = try { ULong } finally { Unit }
            return c.NOT_A_MEMBER
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
    }
}

@Suite
struct ClassDeprecationTests {
    @Test
    func deprecatedClassIsReportedAtConstructorCalls() throws {
        let source = """
        @Deprecated("gone", level = DeprecationLevel.ERROR)
        class Old(val x: Int)

        @Deprecated("gone", level = DeprecationLevel.HIDDEN)
        class Hidden(val y: Int)

        fun main() {
            println(Old(1).x)
            println(Hidden(2).y)
        }
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-DEPRECATED", atLeast: true)], includeStdlib: true)

        let deprecated = ctx.diagnosticsWithCode("KSWIFTK-SEMA-DEPRECATED")
        #expect(deprecated.count == 2, "Expected both constructor calls to be deprecated, got: \(deprecated)")
        #expect(deprecated.allSatisfy { $0.severity == .error })
        #expect(deprecated.allSatisfy { $0.message.contains("gone") })
    }

    @Test
    func bundledLegacyAtomicConstructorIsDeprecated() throws {
        let source = """
        fun main() {
            kotlin.native.concurrent.AtomicReference("hi")
        }
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-DEPRECATED", atLeast: true)], includeStdlib: true)

        let deprecated = ctx.diagnosticsWithCode("KSWIFTK-SEMA-DEPRECATED")
        #expect(deprecated.count == 1, "Expected the bundled legacy atomic constructor to be deprecated, got: \(deprecated)")
        #expect(deprecated.first?.severity == .error)
        #expect(deprecated.first?.message.contains("Use kotlin.concurrent.atomics.AtomicReference instead.") == true)
    }

    @Test
    func deprecatedClassIsReportedInTypeReferencesAndSupertypes() throws {
        let source = """
        @Deprecated("error class", level = DeprecationLevel.ERROR)
        open class Old

        @Deprecated("hidden class", level = DeprecationLevel.HIDDEN)
        open class Hidden

        fun acceptsBoth(old: Old, hidden: Hidden) {
            val local: Old? = null
        }

        class OldChild : Old()
        class HiddenChild : Hidden()
        """
        let ctx = try semaContext(from: [source], expecting: [.anySeverity("KSWIFTK-SEMA-DEPRECATED", atLeast: true)], includeStdlib: true)

        let deprecated = ctx.diagnosticsWithCode("KSWIFTK-SEMA-DEPRECATED")
        #expect(deprecated.count == 5, "Expected diagnostics for three type references and two supertypes, got: \(deprecated)")
        #expect(deprecated.allSatisfy { $0.severity == .error })
        #expect(deprecated.contains { $0.message.contains("error class") })
        #expect(deprecated.contains { $0.message.contains("hidden class") })
    }
}
