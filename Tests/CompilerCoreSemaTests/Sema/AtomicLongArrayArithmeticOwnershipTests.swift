@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct AtomicLongArrayArithmeticOwnershipTests {
    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func canonicalMembersAndCompatibilityAliasesUseOrdinaryDeclarations(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class, kotlin.ExperimentalStdlibApi::class)
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.fetchAndAddAt as explicitFetch
            import kotlin.concurrent.atomics.addAndFetchAt as explicitAdd
            import kotlin.concurrent.AtomicLongArray as LegacyLongArray
            import kotlin.concurrent.addAndFetchAt as legacyAdd
            import java.util.concurrent.atomic.AtomicLongArray as JavaLongArray
            import java.util.concurrent.atomic.addAndFetchAt as javaAdd

            fun fetch(a: AtomicLongArray): Long = a.fetchAndAddAt(delta = 4294967297L, index = 0)
            fun add(a: AtomicLongArray): Long = a.addAndFetchAt(delta = -4294967297L, index = 0)
            fun aliasFetch(a: AtomicLongArray): Long = a.explicitFetch(0, 2L)
            fun aliasAdd(a: AtomicLongArray): Long = a.explicitAdd(0, 2L)
            fun legacy(a: LegacyLongArray): Long = a.legacyAdd(0, 3L)
            fun java(a: JavaLongArray): Long = a.javaAdd(0, 4L)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let ownerFQName = ["kotlin", "concurrent", "atomics", "AtomicLongArray"].map(ctx.interner.intern)
        let owner = try #require(symbols.lookupNominal(fqName: ownerFQName))
        func chosen(_ name: String) throws -> SymbolID {
            let call = try #require(memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            return try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        }
        for name in ["fetchAndAddAt", "addAndFetchAt"] {
            let member = try chosen(name)
            #expect(symbols.parentSymbol(for: member) == owner)
            #expect(mode.matchesOrigin(of: member, in: ctx))
            #expect(symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern(name)])
                .filter { symbols.symbol($0)?.kind == .function } == [member])
            #expect(symbols.functionSignature(for: member)?.returnType == sema.types.longType)
        }
        for (name, path) in [
            ("explicitFetch", ["kotlin", "concurrent", "atomics", "fetchAndAddAt"]),
            ("explicitAdd", ["kotlin", "concurrent", "atomics", "addAndFetchAt"]),
            ("legacyAdd", ["kotlin", "concurrent", "addAndFetchAt"]),
            ("javaAdd", ["java", "util", "concurrent", "atomic", "addAndFetchAt"]),
        ] {
            let id = try chosen(name)
            #expect(symbols.symbol(id)?.fqName == path.map(ctx.interner.intern))
            #expect(mode.matchesOrigin(of: id, in: ctx))
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact], ["kotlin.concurrent", "kotlin.concurrent.atomics"])
    func primitiveArrayIncrementExtensionsHaveOrdinaryOwners(mode: NativeStdlibOwnershipMode, package: String) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class, kotlin.ExperimentalStdlibApi::class)
            import \(package).*
            fun intOps(a: AtomicIntArray): Int =
                a.fetchAndIncrementAt(0) + a.fetchAndDecrementAt(0) +
                a.incrementAndFetchAt(0) + a.decrementAndFetchAt(0)
            fun longOps(a: AtomicLongArray): Long =
                a.fetchAndIncrementAt(0) + a.fetchAndDecrementAt(0) +
                a.incrementAndFetchAt(0) + a.decrementAndFetchAt(0)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let packageFQName = package.split(separator: ".").map { ctx.interner.intern(String($0)) }
        for name in ["fetchAndIncrementAt", "fetchAndDecrementAt", "incrementAndFetchAt", "decrementAndFetchAt"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            var results: Set<TypeID> = []
            for call in calls {
                let id = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(sema.symbols.symbol(id)?.fqName == packageFQName + [ctx.interner.intern(name)])
                #expect(mode.matchesOrigin(of: id, in: ctx))
                results.insert(try #require(sema.symbols.functionSignature(for: id)?.returnType))
            }
            #expect(results == [sema.types.intType, sema.types.longType])
        }
    }

    @Test(arguments: ["kotlin.concurrent", "kotlin.concurrent.atomics"], ["AtomicIntArray", "AtomicLongArray"])
    func nativeNoStdlibDoesNotFabricateUnexportedArithmetic(package: String, name: String) throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class, kotlin.ExperimentalStdlibApi::class)
            import \(package).\(name)
            fun retainType(a: \(name)) {}
            fun unavailable(a: \(name)) {
                a.fetchAndAddAt(0, \(name == "AtomicLongArray" ? "1L" : "1"))
                a.addAndFetchAt(0, \(name == "AtomicLongArray" ? "1L" : "1"))
                a.fetchAndIncrementAt(0)
                a.fetchAndDecrementAt(0)
                a.incrementAndFetchAt(0)
                a.decrementAndFetchAt(0)
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.lookupNominal(fqName: (package.split(separator: ".").map(String.init) + [name]).map(ctx.interner.intern)) != nil)
        for member in ["fetchAndAddAt", "addAndFetchAt", "fetchAndIncrementAt", "fetchAndDecrementAt", "incrementAndFetchAt", "decrementAndFetchAt"] {
            let fqName = (package.split(separator: ".").map(String.init) + [name, member]).map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
    }
}
