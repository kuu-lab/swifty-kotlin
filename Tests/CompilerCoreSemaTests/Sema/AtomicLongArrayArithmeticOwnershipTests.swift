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
    func primitiveArrayIncrementOwnersAndCompatibilityImportsRemainOrdinary(mode: NativeStdlibOwnershipMode, package: String) throws {
        let legacyImports = package == "kotlin.concurrent" ? "import kotlin.concurrent.*" : ""
        let higherOrderImports = package == "kotlin.concurrent.atomics" ? """
            import kotlin.concurrent.atomics.fetchAndUpdateAt
            import kotlin.concurrent.atomics.updateAt
            import kotlin.concurrent.atomics.updateAndFetchAt as aliasNew
            """ : ""
        let higherOrderCalls = package == "kotlin.concurrent.atomics" ? """
            fun intUpdates(a: AtomicIntArray) {
                a.fetchAndUpdateAt(0) { it + 1 }
                a.updateAt(0) { it + 1 }
                a.aliasNew(0) { it + 1 }
            }
            fun longUpdates(a: AtomicLongArray) {
                a.fetchAndUpdateAt(0) { it + 1L }
                a.updateAt(0) { it + 1L }
                a.aliasNew(0) { it + 1L }
            }
            """ : ""
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class, kotlin.ExperimentalStdlibApi::class)
            import \(package).AtomicIntArray
            import \(package).AtomicLongArray
            \(legacyImports)
            \(higherOrderImports)
            import \(package).fetchAndIncrementAt as aliasFI
            import \(package).fetchAndDecrementAt as aliasFD
            import \(package).incrementAndFetchAt as aliasIF
            import \(package).decrementAndFetchAt as aliasDF
            fun intOps(a: AtomicIntArray): Int =
                a.fetchAndIncrementAt(0) + a.fetchAndDecrementAt(0) +
                a.incrementAndFetchAt(0) + a.decrementAndFetchAt(0)
            fun longOps(a: AtomicLongArray): Long =
                a.fetchAndIncrementAt(0) + a.fetchAndDecrementAt(0) +
                a.incrementAndFetchAt(0) + a.decrementAndFetchAt(0)
            fun intAliases(a: AtomicIntArray): Int =
                a.aliasFI(0) + a.aliasFD(0) + a.aliasIF(0) + a.aliasDF(0)
            fun longAliases(a: AtomicLongArray): Long =
                a.aliasFI(0) + a.aliasFD(0) + a.aliasIF(0) + a.aliasDF(0)
            \(higherOrderCalls)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let packageFQName = package.split(separator: ".").map { ctx.interner.intern(String($0)) }
        for (name, alias) in [("fetchAndIncrementAt", "aliasFI"), ("fetchAndDecrementAt", "aliasFD"),
                              ("incrementAndFetchAt", "aliasIF"), ("decrementAndFetchAt", "aliasDF")] {
            let interned = ctx.interner.intern(name)
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let aliasCalls = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(aliasCalls.count == 2)
            var results: Set<TypeID> = []
            for call in calls {
                let id = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let signature = try #require(sema.symbols.functionSignature(for: id))
                let ownerName = signature.returnType == sema.types.intType ? "AtomicIntArray" : "AtomicLongArray"
                let nominalFQName = packageFQName + [ctx.interner.intern(ownerName)]
                let members = sema.symbols.lookupAll(fqName: nominalFQName + [interned])
                    .filter { mode.matchesOrigin(of: $0, in: ctx) }
                if package == "kotlin.concurrent.atomics" {
                    #expect(members == [id])
                    #expect(sema.symbols.externalLinkName(for: id) == nil)
                } else if let member = members.first {
                    // Legacy array members are being migrated independently.
                    #expect(members == [member])
                    #expect(id == member)
                } else {
                    #expect(sema.symbols.symbol(id)?.fqName == packageFQName + [interned])
                }
                #expect(mode.matchesOrigin(of: id, in: ctx))
                results.insert(signature.returnType)

                let extensionOwners = sema.symbols.lookupAll(fqName: packageFQName + [interned]).filter {
                    guard let candidate = sema.symbols.functionSignature(for: $0),
                          let receiver = candidate.receiverType,
                          case let .classType(receiverClass) = sema.types.kind(of: receiver)
                    else { return false }
                    return sema.symbols.symbol(receiverClass.classSymbol)?.fqName == nominalFQName
                        && candidate.returnType == signature.returnType && mode.matchesOrigin(of: $0, in: ctx)
                }
                let extensionOwner = try #require(extensionOwners.count == 1 ? extensionOwners.first : nil)
                let matchingAliases = aliasCalls.compactMap { aliasCall in
                    sema.bindings.callBinding(for: aliasCall)?.chosenCallee
                }.filter { sema.symbols.functionSignature(for: $0)?.returnType == signature.returnType }
                #expect(matchingAliases.count == 1)
                #expect(matchingAliases == [extensionOwner])
            }
            #expect(results == [sema.types.intType, sema.types.longType])
        }
        if package == "kotlin.concurrent.atomics" {
            let intOwner = try #require(sema.symbols.lookupNominal(
                fqName: packageFQName + [ctx.interner.intern("AtomicIntArray")]
            ))
            let longOwner = try #require(sema.symbols.lookupNominal(
                fqName: packageFQName + [ctx.interner.intern("AtomicLongArray")]
            ))
            for (visibleName, declarationName) in [
                ("fetchAndUpdateAt", "fetchAndUpdateAt"), ("updateAt", "updateAt"),
                ("aliasNew", "updateAndFetchAt"),
            ] {
                let calls = memberCallExprIDs(named: visibleName, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(calls.count == 2)
                var owners: Set<SymbolID> = []
                for call in calls {
                    let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                    #expect(mode.matchesOrigin(of: chosen, in: ctx))
                    #expect(sema.symbols.symbol(chosen)?.fqName == packageFQName + [ctx.interner.intern(declarationName)])
                    let receiver = try #require(sema.symbols.functionSignature(for: chosen)?.receiverType)
                    guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                        Issue.record("Expected primitive atomic array extension")
                        continue
                    }
                    owners.insert(receiverClass.classSymbol)
                }
                #expect(owners == [intOwner, longOwner])
            }
        }
    }

    @Test
    func typeOnlyPrimitiveArrayImportsDoNotAdmitHigherOrderExtensions() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.AtomicLongArray
            fun missingInts(a: AtomicIntArray, transform: (Int) -> Int) {
                a.fetchAndUpdateAt(0, transform)
                a.updateAt(0, transform)
                a.updateAndFetchAt(0, transform)
            }
            fun missingLongs(a: AtomicLongArray, transform: (Long) -> Long) {
                a.fetchAndUpdateAt(0, transform)
                a.updateAt(0, transform)
                a.updateAndFetchAt(0, transform)
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.count == 6)
        #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["fetchAndUpdateAt", "updateAt", "updateAndFetchAt"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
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
