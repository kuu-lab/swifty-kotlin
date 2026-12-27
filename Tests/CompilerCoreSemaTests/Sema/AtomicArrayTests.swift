@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

private func expectLegacyPrimitiveArrayMembers(
    _ ctx: CompilationContext,
    ownerFQName: [InternedString],
    valueType: TypeID,
    mode: NativeStdlibOwnershipMode = .source
) throws {
    let sema = try #require(ctx.sema)
    let ast = try #require(ctx.ast)
    let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
    let indexType = sema.types.intType
    let names = KnownCompilerNames(interner: ctx.interner)
    #expect(names.atomicScalarFactoryFQNames.contains(ownerFQName))
    #expect(!names.atomicMigrationReceiverFQNames.contains(ownerFQName))
    for (name, alias, labels) in [
        ("loadAt", "aliasLoad", ["index"]),
        ("storeAt", "aliasStore", ["index", "value"]),
        ("get", "aliasGet", ["index"]),
        ("set", "aliasSet", ["index", "value"]),
        ("exchangeAt", "aliasExchange", ["index", "newValue"]),
        ("compareAndSetAt", "aliasCAS", ["index", "expectedValue", "update"]),
        ("compareAndExchangeAt", "aliasCAX", ["index", "expectedValue", "update"]),
        ("fetchAndAddAt", "aliasOldAdd", ["index", "delta"]),
        ("addAndFetchAt", "aliasNewAdd", ["index", "delta"]),
        ("fetchAndIncrementAt", "aliasOldInc", ["index"]),
        ("incrementAndFetchAt", "aliasNewInc", ["index"]),
        ("fetchAndDecrementAt", "aliasOldDec", ["index"]),
        ("decrementAndFetchAt", "aliasNewDec", ["index"]),
    ] {
        let interned = ctx.interner.intern(name)
        let members = sema.symbols.lookupAll(fqName: ownerFQName + [interned])
            .filter { sema.symbols.symbol($0)?.kind == .function }
        let member = try #require(members.count == 1 ? members.first : nil)
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(mode.matchesOrigin(of: member, in: ctx))
        #expect(!sema.symbols.isSyntheticStubSymbol(member))
        let signature = try #require(sema.symbols.functionSignature(for: member))
        #expect(signature.parameterTypes == [indexType] + Array(repeating: valueType, count: labels.count - 1))
        let result = name == "compareAndSetAt" ? sema.types.booleanType
            : (name == "set" || name == "storeAt" ? sema.types.unitType : valueType)
        #expect(signature.returnType == result)
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
        let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let call = try #require(calls.count == 1 ? calls.first : nil)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == member)
        let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let aliasCall = try #require(aliases.count == 1 ? aliases.first : nil)
        let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
        #expect(chosen != member)
        #expect(sema.symbols.symbol(chosen)?.fqName == Array(ownerFQName.dropLast()) + [interned])
        #expect(mode.matchesOrigin(of: chosen, in: ctx))
    }
}

@Suite
struct AtomicLongArrayCompareAndExchangeSourceTests {

    @Test(arguments: ["Int", "Long"])
    func legacyArrayArtifactUsesOrdinaryMembersAndExplicitAliases(kind: String) throws {
        let literal = kind == "Long" ? "1L" : "1"
        let ctx = try NativeStdlibOwnershipMode.artifact.context(for: """
            @file:OptIn(kotlin.ExperimentalStdlibApi::class)
            import kotlin.concurrent.Atomic\(kind)Array
            import kotlin.concurrent.loadAt as aliasLoad
            import kotlin.concurrent.storeAt as aliasStore
            import kotlin.concurrent.get as aliasGet
            import kotlin.concurrent.set as aliasSet
            import kotlin.concurrent.exchangeAt as aliasExchange
            import kotlin.concurrent.compareAndSetAt as aliasCAS
            import kotlin.concurrent.compareAndExchangeAt as aliasCAX
            import kotlin.concurrent.fetchAndAddAt as aliasOldAdd
            import kotlin.concurrent.addAndFetchAt as aliasNewAdd
            import kotlin.concurrent.fetchAndIncrementAt as aliasOldInc
            import kotlin.concurrent.incrementAndFetchAt as aliasNewInc
            import kotlin.concurrent.fetchAndDecrementAt as aliasOldDec
            import kotlin.concurrent.decrementAndFetchAt as aliasNewDec
            fun probe(a: Atomic\(kind)Array) {
                a.loadAt(index = 0)
                a.storeAt(index = 0, value = \(literal))
                a.get(index = 0)
                a.set(index = 0, value = \(literal))
                a.exchangeAt(index = 0, newValue = \(literal))
                a.compareAndSetAt(index = 0, expectedValue = \(literal), update = \(literal))
                a.compareAndExchangeAt(index = 0, expectedValue = \(literal), update = \(literal))
                a.fetchAndAddAt(index = 0, delta = \(literal))
                a.addAndFetchAt(index = 0, delta = \(literal))
                a.fetchAndIncrementAt(index = 0)
                a.incrementAndFetchAt(index = 0)
                a.fetchAndDecrementAt(index = 0)
                a.decrementAndFetchAt(index = 0)
                a.aliasLoad(0)
                a.aliasStore(0, \(literal))
                a.aliasGet(0)
                a.aliasSet(0, \(literal))
                a.aliasExchange(0, \(literal))
                a.aliasCAS(0, \(literal), \(literal))
                a.aliasCAX(0, \(literal), \(literal))
                a.aliasOldAdd(0, \(literal))
                a.aliasNewAdd(0, \(literal))
                a.aliasOldInc(0)
                a.aliasNewInc(0)
                a.aliasOldDec(0)
                a.aliasNewDec(0)
            }
            """)
        let sema = try #require(ctx.sema)
        try expectLegacyPrimitiveArrayMembers(
            ctx, ownerFQName: ["kotlin", "concurrent", "Atomic\(kind)Array"].map(ctx.interner.intern),
            valueType: kind == "Long" ? sema.types.longType : sema.types.intType,
            mode: .artifact
        )
    }

    @Test
    func canonicalLongArrayCompareAndExchangeUsesMemberAndKeepsOldImports() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import java.util.concurrent.atomic.AtomicIntegerArray as JavaAtomicIntegerArray
            import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
            import java.util.concurrent.atomic.compareAndExchangeAt as javaCAX
            import java.util.concurrent.atomic.compareAndSetAt as javaCAS
            import java.util.concurrent.atomic.exchangeAt as javaExchange
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.compareAndExchangeAt
            import kotlin.concurrent.atomics.compareAndExchangeAt as legacyCAX

            fun canonical(array: AtomicLongArray): Long =
                array.compareAndExchangeAt(newValue = 4294967297L, expectedValue = 0L, index = 0)
            fun previouslyImported(array: AtomicLongArray): Long =
                array.compareAndExchangeAt(update = 4294967297L, expectedValue = 0L, index = 0)
            fun aliased(array: AtomicLongArray): Long =
                array.legacyCAX(update = 4294967297L, expectedValue = 0L, index = 0)
            fun java(array: JavaAtomicLongArray): Long =
                array.javaCAX(update = 4294967297L, expectedValue = 0L, index = 0)
            fun javaIntDirect(array: JavaAtomicIntegerArray): Boolean {
                array.exchangeAt(index = 0, newValue = 7)
                array.compareAndExchangeAt(index = 0, expectedValue = 7, update = 8)
                return array.compareAndSetAt(index = 0, expectedValue = 8, update = 9)
            }
            fun javaLongDirect(array: JavaAtomicLongArray): Boolean {
                array.exchangeAt(index = 0, newValue = 7L)
                array.compareAndExchangeAt(index = 0, expectedValue = 7L, update = 8L)
                return array.compareAndSetAt(index = 0, expectedValue = 8L, update = 9L)
            }
            fun javaIntAliases(array: JavaAtomicIntegerArray): Boolean {
                array.javaExchange(index = 0, newValue = 7)
                array.javaCAX(index = 0, expectedValue = 7, update = 8)
                return array.javaCAS(index = 0, expectedValue = 8, update = 9)
            }
            fun javaLongAliases(array: JavaAtomicLongArray): Boolean {
                array.javaExchange(index = 0, newValue = 7L)
                return array.javaCAS(index = 0, expectedValue = 8L, update = 9L)
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = package + [ctx.interner.intern("AtomicLongArray")]
        let memberName = ctx.interner.intern("compareAndExchangeAt")

        func callees(named name: String) throws -> [SymbolID] {
            let internedName = ctx.interner.intern(name)
            let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, Int)? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == internedName,
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return (id, range.start.offset)
            }
            return try calls.sorted { $0.1 < $1.1 }.map {
                try #require(sema.bindings.callBinding(for: $0.0)?.chosenCallee)
            }
        }

        let members = try callees(named: "compareAndExchangeAt").filter {
            symbols.symbol($0)?.fqName.starts(with: package) == true
        }
        try #require(members.count == 2)
        let member = members[0]
        #expect(symbols.lookupAll(fqName: owner + [memberName])
            .filter { symbols.symbol($0)?.kind == .function } == [member])
        #expect(symbols.isSourceBackedSymbol(member))
        #expect(!symbols.isSyntheticStubSymbol(member))
        #expect(symbols.functionSignature(for: member)?.returnType == sema.types.longType)

        let legacy = try #require(callees(named: "legacyCAX").first)
        #expect(legacy == members[1])
        #expect(legacy != member)
        #expect(symbols.symbol(legacy)?.fqName == package + [memberName])

        let javaPackage = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let indexType = sema.types.intType
        for (name, alias, labels) in [
            ("exchangeAt", "javaExchange", ["index", "newValue"]),
            ("compareAndExchangeAt", "javaCAX", ["index", "expectedValue", "update"]),
            ("compareAndSetAt", "javaCAS", ["index", "expectedValue", "update"]),
        ] {
            let interned = ctx.interner.intern(name)
            var expectedMembers: Set<SymbolID> = []
            let aliases = try callees(named: alias)
            #expect(aliases.count == 2)
            for (className, valueType) in [
                ("AtomicIntegerArray", sema.types.intType),
                ("AtomicLongArray", sema.types.longType),
            ] {
                let fqName = javaPackage + [ctx.interner.intern(className)]
                let owner = try #require(symbols.lookupNominal(fqName: fqName))
                let candidates = symbols.lookupAll(fqName: fqName + [interned])
                    .filter { symbols.symbol($0)?.kind == .function }
                let member = try #require(candidates.count == 1 ? candidates.first : nil)
                #expect(symbols.parentSymbol(for: member) == owner)
                #expect(symbols.isSourceBackedSymbol(member))
                #expect(!symbols.isSyntheticStubSymbol(member))
                let signature = try #require(symbols.functionSignature(for: member))
                let parameterTypes = [indexType] + Array(repeating: valueType, count: labels.count - 1)
                #expect(signature.parameterTypes == parameterTypes)
                let result = name == "compareAndSetAt" ? sema.types.booleanType : valueType
                #expect(signature.returnType == result)
                #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
                expectedMembers.insert(member)
                let aliasesOfType = aliases.filter { symbols.functionSignature(for: $0)?.parameterTypes == parameterTypes }
                let aliasMember = try #require(aliasesOfType.count == 1 ? aliasesOfType.first : nil)
                #expect(aliasMember != member)
                #expect(symbols.symbol(aliasMember)?.fqName == javaPackage + [interned])
                #expect(symbols.isSourceBackedSymbol(aliasMember))
            }
            let direct = try callees(named: name).filter {
                symbols.symbol($0)?.fqName.starts(with: javaPackage) == true
            }
            #expect(direct.count == 2)
            #expect(Set(direct) == expectedMembers)
        }

        let java = try #require(callees(named: "javaCAX").first)
        #expect(symbols.symbol(java)?.fqName ==
            ["java", "util", "concurrent", "atomic", "compareAndExchangeAt"].map(ctx.interner.intern))
        #expect(symbols.functionSignature(for: java)?.returnType == sema.types.longType)

    }
}

private func expectJavaPrimitiveArrayLoadStoreMembers(
    _ ctx: CompilationContext,
    ownerFQName: [InternedString],
    valueType: TypeID
) throws {
    let sema = try #require(ctx.sema)
    let ast = try #require(ctx.ast)
    let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
    let index = sema.types.intType
    for (name, alias, labels, parameters, result) in [
        ("loadAt", "aliasLoad", ["index"], [index], valueType),
        ("storeAt", "aliasStore", ["index", "value"], [index, valueType], sema.types.unitType),
    ] {
        let interned = ctx.interner.intern(name)
        let members = sema.symbols.lookupAll(fqName: ownerFQName + [interned])
            .filter { sema.symbols.symbol($0)?.kind == .function }
        let member = try #require(members.count == 1 ? members.first : nil)
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(!sema.symbols.isSyntheticStubSymbol(member))
        let signature = try #require(sema.symbols.functionSignature(for: member))
        #expect(signature.parameterTypes == parameters)
        #expect(signature.returnType == result)
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
        let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let call = try #require(calls.count == 1 ? calls.first : nil)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == member)
        let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let aliasCall = try #require(aliases.count == 1 ? aliases.first : nil)
        let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
        #expect(chosen != member)
        #expect(sema.symbols.symbol(chosen)?.fqName == Array(ownerFQName.dropLast()) + [interned])
        #expect(sema.symbols.isSourceBackedSymbol(chosen))
    }
}

@Suite(.serialized)
struct AtomicIntArraySourceMigrationTests {
    @Test
    func javaAtomicIntegerArrayAliasesUseSourceConstructorWithoutChangingKotlinFactory() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import java.util.concurrent.atomic.AtomicIntegerArray as JavaInts
            import java.util.concurrent.atomic.loadAt as aliasLoad
            import java.util.concurrent.atomic.storeAt as aliasStore
            import kotlin.concurrent.atomics.AtomicIntArray as KotlinInts

            fun javaPositional(n: Int): JavaInts = JavaInts(n)
            fun javaNamed(n: Int): JavaInts = JavaInts(size = n)
            fun direct(array: JavaInts): Int {
                array.storeAt(index = 0, value = 7)
                return array.loadAt(index = 0)
            }
            fun explicitAliases(array: JavaInts): Int {
                array.aliasStore(index = 0, value = 7)
                return array.aliasLoad(index = 0)
            }
            fun kotlinFactory(n: Int): KotlinInts = KotlinInts(n)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let javaOwner = ["java", "util", "concurrent", "atomic", "AtomicIntegerArray"].map(ctx.interner.intern)
        let kotlinOwner = ["kotlin", "concurrent", "atomics", "AtomicIntArray"].map(ctx.interner.intern)
        let constructors = sema.symbols.lookupAll(fqName: javaOwner + [ctx.interner.intern("<init>")])
            .filter { sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.intType] }
        try #require(constructors.count == 1)
        let constructor = constructors[0]
        let kind = sema.symbols.symbol(constructor)?.kind
        let sourceBacked = sema.symbols.isSourceBackedSymbol(constructor)
        let synthetic = sema.symbols.isSyntheticStubSymbol(constructor)
        let linkName = sema.symbols.externalLinkName(for: constructor)
        #expect(kind == .constructor)
        #expect(sourceBacked)
        #expect(!synthetic)
        #expect(linkName == "kk_atomic_int_array_create")

        func chosenCalls(named name: String) throws -> [SymbolID] {
            let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .call(callee, _, _, range) = ast.arena.expr(id),
                      case let .nameRef(ref, _) = ast.arena.expr(callee), ctx.interner.resolve(ref) == name,
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }
            return try calls.map { try #require(sema.bindings.callBinding(for: $0)?.chosenCallee) }
        }

        #expect(try chosenCalls(named: "JavaInts") == [constructor, constructor])
        try expectJavaPrimitiveArrayLoadStoreMembers(ctx, ownerFQName: javaOwner, valueType: sema.types.intType)
        let kotlinCalls = try chosenCalls(named: "KotlinInts")
        try #require(kotlinCalls.count == 1)
        let factory = kotlinCalls[0]
        let factoryKind = sema.symbols.symbol(factory)?.kind
        let factoryPath = sema.symbols.symbol(factory)?.fqName
        let factorySourceBacked = sema.symbols.isSourceBackedSymbol(factory)
        #expect(factoryPath == kotlinOwner)
        #expect(factoryKind == .function)
        #expect(factorySourceBacked)
    }

    @Test
    func testCanonicalStoreAtUsesMemberAndKeepsExplicitAlias() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.storeAt as legacyStoreAt

            fun write(array: AtomicIntArray) { array.storeAt(newValue = 7, index = 0) }
            fun legacyWrite(array: AtomicIntArray) { array.legacyStoreAt(value = 7, index = 0) }
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicIntArray")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == ctx.interner.intern(name),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        let member = try chosenCallee("storeAt")
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.unitType)
        let alias = try chosenCallee("legacyStoreAt")
        #expect(alias != member)
        #expect(sema.symbols.symbol(alias)?.fqName == package + [ctx.interner.intern("storeAt")])
    }

    @Test
    func canonicalIntArrayAdditionsUseMembersAndKeepCompatibilityAliases() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class, kotlin.ExperimentalStdlibApi::class)
            import java.util.concurrent.atomic.AtomicIntegerArray as JavaAtomicIntegerArray
            import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
            import java.util.concurrent.atomic.addAndFetchAt as javaAdd
            import java.util.concurrent.atomic.fetchAndAddAt as javaFetch
            import java.util.concurrent.atomic.fetchAndIncrementAt as javaOldInc
            import java.util.concurrent.atomic.incrementAndFetchAt as javaNewInc
            import java.util.concurrent.atomic.fetchAndDecrementAt as javaOldDec
            import java.util.concurrent.atomic.decrementAndFetchAt as javaNewDec
            import kotlin.concurrent.AtomicIntArray as CompatAtomicIntArray
            import kotlin.concurrent.addAndFetchAt as compatAdd
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.addAndFetchAt as explicitAdd
            import kotlin.concurrent.atomics.fetchAndAddAt as explicitFetch

            fun memberFetch(a: AtomicIntArray): Int = a.fetchAndAddAt(delta = 3, index = 0)
            fun memberAdd(a: AtomicIntArray): Int = a.addAndFetchAt(delta = -4, index = 0)
            fun imported(a: AtomicIntArray): Int = a.explicitFetch(0, 3) + a.explicitAdd(0, -4)
            fun compat(a: CompatAtomicIntArray): Int = a.compatAdd(0, 3)
            fun java(a: JavaAtomicIntegerArray): Int = a.javaAdd(0, -4)
            fun directInt(a: JavaAtomicIntegerArray): Int {
                a.fetchAndAddAt(index = 0, delta = 3)
                a.addAndFetchAt(index = 0, delta = -4)
                a.fetchAndIncrementAt(index = 0)
                a.incrementAndFetchAt(index = 0)
                a.fetchAndDecrementAt(index = 0)
                return a.decrementAndFetchAt(index = 0)
            }
            fun directLong(a: JavaAtomicLongArray): Long {
                a.fetchAndAddAt(index = 0, delta = 4294967296L)
                a.addAndFetchAt(index = 0, delta = -4L)
                a.fetchAndIncrementAt(index = 0)
                a.incrementAndFetchAt(index = 0)
                a.fetchAndDecrementAt(index = 0)
                return a.decrementAndFetchAt(index = 0)
            }
            fun aliasesInt(a: JavaAtomicIntegerArray): Int {
                a.javaFetch(0, 3)
                a.javaOldInc(0)
                a.javaNewInc(0)
                a.javaOldDec(0)
                return a.javaNewDec(0)
            }
            fun aliasesLong(a: JavaAtomicLongArray): Long {
                a.javaFetch(0, 4294967296L)
                a.javaAdd(0, -4L)
                a.javaOldInc(0)
                a.javaNewInc(0)
                a.javaOldDec(0)
                return a.javaNewDec(0)
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols

        func chosenCalls(_ name: String) throws -> [SymbolID] {
            let names = ctx.interner.intern(name)
            let matches = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == names, ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }
            return try matches.map { try #require(sema.bindings.callBinding(for: $0)?.chosenCallee) }
        }

        let owner = ["kotlin", "concurrent", "atomics", "AtomicIntArray"].map(ctx.interner.intern)
        for name in ["fetchAndAddAt", "addAndFetchAt"] {
            let canonical = try chosenCalls(name).filter {
                symbols.symbol($0)?.fqName.starts(with: Array(owner.dropLast())) == true
            }
            let id = try #require(canonical.count == 1 ? canonical.first : nil)
            let members = symbols.lookupAll(fqName: owner + [ctx.interner.intern(name)])
                .filter { symbols.symbol($0)?.kind == .function }
            let sourceBacked = symbols.isSourceBackedSymbol(id)
            let synthetic = symbols.isSyntheticStubSymbol(id)
            #expect(members == [id], "\(name)")
            #expect(sourceBacked, "\(name)")
            #expect(!synthetic, "\(name)")
            #expect(symbols.functionSignature(for: id)?.returnType == sema.types.intType)
        }

        let paths = [
            ("explicitFetch", ["kotlin", "concurrent", "atomics", "fetchAndAddAt"]),
            ("explicitAdd", ["kotlin", "concurrent", "atomics", "addAndFetchAt"]),
            ("compatAdd", ["kotlin", "concurrent", "addAndFetchAt"]),
            ("javaAdd", ["java", "util", "concurrent", "atomic", "addAndFetchAt"]),
        ]
        for (spelling, expected) in paths {
            let ids = try chosenCalls(spelling)
            #expect(ids.count == (spelling == "javaAdd" ? 2 : 1))
            #expect(ids.allSatisfy { symbols.symbol($0)?.fqName.map(ctx.interner.resolve) == expected })
        }

        let javaPackage = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        for (name, alias, labels) in [
            ("fetchAndAddAt", "javaFetch", ["index", "delta"]),
            ("addAndFetchAt", "javaAdd", ["index", "delta"]),
            ("fetchAndIncrementAt", "javaOldInc", ["index"]),
            ("incrementAndFetchAt", "javaNewInc", ["index"]),
            ("fetchAndDecrementAt", "javaOldDec", ["index"]),
            ("decrementAndFetchAt", "javaNewDec", ["index"]),
        ] {
            let interned = ctx.interner.intern(name)
            var expectedMembers: Set<SymbolID> = []
            let aliases = try chosenCalls(alias)
            #expect(aliases.count == 2)
            for (className, valueType) in [
                ("AtomicIntegerArray", sema.types.intType),
                ("AtomicLongArray", sema.types.longType),
            ] {
                let fqName = javaPackage + [ctx.interner.intern(className)]
                let javaOwner = try #require(symbols.lookupNominal(fqName: fqName))
                let candidates = symbols.lookupAll(fqName: fqName + [interned])
                    .filter { symbols.symbol($0)?.kind == .function }
                let member = try #require(candidates.count == 1 ? candidates.first : nil)
                #expect(symbols.parentSymbol(for: member) == javaOwner)
                #expect(symbols.isSourceBackedSymbol(member))
                #expect(!symbols.isSyntheticStubSymbol(member))
                let signature = try #require(symbols.functionSignature(for: member))
                let parameterTypes = [sema.types.intType] + Array(repeating: valueType, count: labels.count - 1)
                #expect(signature.parameterTypes == parameterTypes)
                #expect(signature.returnType == valueType)
                #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
                expectedMembers.insert(member)
                let aliasesOfType = aliases.filter { symbols.functionSignature(for: $0)?.returnType == valueType }
                let aliasMember = try #require(aliasesOfType.count == 1 ? aliasesOfType.first : nil)
                #expect(aliasMember != member)
                #expect(symbols.symbol(aliasMember)?.fqName == javaPackage + [interned])
                #expect(symbols.isSourceBackedSymbol(aliasMember))
            }
            let direct = try chosenCalls(name).filter {
                symbols.symbol($0)?.fqName.starts(with: javaPackage) == true
            }
            #expect(direct.count == 2)
            #expect(Set(direct) == expectedMembers)
        }
    }

    @Test
    func testConstructorsAreSourceBackedAndUseTheExpectedVisibility() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.ExperimentalStdlibApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        import kotlin.concurrent.AtomicIntArray
        import kotlin.concurrent.loadAt as aliasLoad
        import kotlin.concurrent.storeAt as aliasStore
        import kotlin.concurrent.get as aliasGet
        import kotlin.concurrent.set as aliasSet
        import kotlin.concurrent.exchangeAt as aliasExchange
        import kotlin.concurrent.compareAndSetAt as aliasCAS
        import kotlin.concurrent.compareAndExchangeAt as aliasCAX
        import kotlin.concurrent.fetchAndAddAt as aliasOldAdd
        import kotlin.concurrent.addAndFetchAt as aliasNewAdd
        import kotlin.concurrent.fetchAndIncrementAt as aliasOldInc
        import kotlin.concurrent.incrementAndFetchAt as aliasNewInc
        import kotlin.concurrent.fetchAndDecrementAt as aliasOldDec
        import kotlin.concurrent.decrementAndFetchAt as aliasNewDec

        fun direct(a: AtomicIntArray) {
            a.loadAt(index = 0)
            a.storeAt(index = 0, value = 7)
            a.get(index = 0)
            a.set(index = 0, value = 7)
            a.exchangeAt(index = 0, newValue = 7)
            a.compareAndSetAt(index = 0, expectedValue = 7, update = 8)
            a.compareAndExchangeAt(index = 0, expectedValue = 8, update = 9)
            a.fetchAndAddAt(index = 0, delta = 1)
            a.addAndFetchAt(index = 0, delta = 1)
            a.fetchAndIncrementAt(index = 0)
            a.incrementAndFetchAt(index = 0)
            a.fetchAndDecrementAt(index = 0)
            a.decrementAndFetchAt(index = 0)
        }
        fun aliases(a: AtomicIntArray) {
            a.aliasLoad(index = 0)
            a.aliasStore(index = 0, value = 7)
            a.aliasGet(index = 0)
            a.aliasSet(index = 0, value = 7)
            a.aliasExchange(index = 0, newValue = 7)
            a.aliasCAS(index = 0, expectedValue = 7, update = 8)
            a.aliasCAX(index = 0, expectedValue = 8, update = 9)
            a.aliasOldAdd(index = 0, delta = 1)
            a.aliasNewAdd(index = 0, delta = 1)
            a.aliasOldInc(index = 0)
            a.aliasNewInc(index = 0)
            a.aliasOldDec(index = 0)
            a.aliasNewDec(index = 0)
        }
        fun fromSize(size: Int): AtomicIntArray = AtomicIntArray(size)
        fun fromArray(values: IntArray): AtomicIntArray = AtomicIntArray(values)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected AtomicIntArray constructor source to type-check, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "AtomicIntArray"].map(interner.intern)
        let arraySymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))
        let arrayType = sema.types.make(.classType(ClassType(
            classSymbol: arraySymbol,
            args: [],
            nullability: .nonNull
        )))
        let intArraySymbol = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "IntArray"].map(interner.intern))
        )
        let intArrayType = sema.types.make(.classType(ClassType(
            classSymbol: intArraySymbol,
            args: [],
            nullability: .nonNull
        )))

        let sizeConstructor = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.parameterTypes == [sema.types.intType]
                && signature.returnType == arrayType
        })
        let sizeInfo = try #require(sema.symbols.symbol(sizeConstructor))
        #expect(sizeInfo.visibility == .public)
        #expect(!sizeInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(sizeConstructor))

        let storageConstructor = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.parameterTypes == [intArrayType]
                && signature.returnType == arrayType
        })
        let storageInfo = try #require(sema.symbols.symbol(storageConstructor))
        #expect(storageInfo.visibility == .internal)
        #expect(!storageInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(storageConstructor))
        #expect(sema.symbols.externalLinkName(for: storageConstructor) == nil)

        let sourceFileID = try #require(sema.symbols.sourceFileID(for: sizeConstructor))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/AtomicIntArray/Stdlib.kt")
        #expect(sema.symbols.sourceFileID(for: storageConstructor) == sourceFileID)

        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicIntArray"
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 2)

        let chosenCallees = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        }
        #expect(chosenCallees.contains(sizeConstructor))
        #expect(chosenCallees.contains(storageConstructor))
        #expect(chosenCallees.allSatisfy { sema.symbols.isSourceBackedSymbol($0) })
        #expect(calls.allSatisfy { sema.bindings.stdlibSpecialCallKind(for: $0) == nil })
        try expectLegacyPrimitiveArrayMembers(ctx, ownerFQName: constructorFQName, valueType: sema.types.intType)
    }
}

@Suite(.serialized)
struct AtomicLongArrayCanonicalSourceMigrationTests {
    @Test
    func javaAtomicLongArrayAliasesUseSourceConstructorWithoutChangingKotlinFactory() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import java.util.concurrent.atomic.AtomicLongArray as JavaLongs
            import java.util.concurrent.atomic.loadAt as aliasLoad
            import java.util.concurrent.atomic.storeAt as aliasStore
            import kotlin.concurrent.atomics.AtomicLongArray as KotlinLongs

            fun javaPositional(n: Int): JavaLongs = JavaLongs(n)
            fun javaNamed(n: Int): JavaLongs = JavaLongs(size = n)
            fun direct(array: JavaLongs): Long {
                array.storeAt(index = 0, value = 7L)
                return array.loadAt(index = 0)
            }
            fun explicitAliases(array: JavaLongs): Long {
                array.aliasStore(index = 0, value = 7L)
                return array.aliasLoad(index = 0)
            }
            fun kotlinFactory(n: Int): KotlinLongs = KotlinLongs(n)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let javaOwner = ["java", "util", "concurrent", "atomic", "AtomicLongArray"].map(ctx.interner.intern)
        let kotlinOwner = ["kotlin", "concurrent", "atomics", "AtomicLongArray"].map(ctx.interner.intern)
        let constructors = sema.symbols.lookupAll(fqName: javaOwner + [ctx.interner.intern("<init>")])
            .filter { sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.intType] }
        try #require(constructors.count == 1)
        let constructor = constructors[0]
        let kind = sema.symbols.symbol(constructor)?.kind
        let sourceBacked = sema.symbols.isSourceBackedSymbol(constructor)
        let synthetic = sema.symbols.isSyntheticStubSymbol(constructor)
        let linkName = sema.symbols.externalLinkName(for: constructor)
        #expect(kind == .constructor)
        #expect(sourceBacked)
        #expect(!synthetic)
        #expect(linkName == "kk_atomic_long_array_create")

        func chosenCalls(named name: String) throws -> [SymbolID] {
            let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .call(callee, _, _, range) = ast.arena.expr(id),
                      case let .nameRef(ref, _) = ast.arena.expr(callee), ctx.interner.resolve(ref) == name,
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }
            return try calls.map { try #require(sema.bindings.callBinding(for: $0)?.chosenCallee) }
        }

        #expect(try chosenCalls(named: "JavaLongs") == [constructor, constructor])
        try expectJavaPrimitiveArrayLoadStoreMembers(ctx, ownerFQName: javaOwner, valueType: sema.types.longType)
        let kotlinCalls = try chosenCalls(named: "KotlinLongs")
        try #require(kotlinCalls.count == 1)
        let factory = kotlinCalls[0]
        #expect(sema.symbols.symbol(factory)?.fqName == kotlinOwner)
        #expect(sema.symbols.symbol(factory)?.kind == .function)
        #expect(sema.symbols.isSourceBackedSymbol(factory))
    }

    @Test
    func testConstructorsArePublicSourceBackedAtCanonicalPackage() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

        import kotlin.concurrent.atomics.AtomicLongArray

        fun fromSize(size: Int): AtomicLongArray = AtomicLongArray(size)
        fun fromArray(values: LongArray): AtomicLongArray = AtomicLongArray(values)
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Expected canonical AtomicLongArray constructors to type-check, got: \(errors.map { $0.code + ": " + $0.message })"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "atomics", "AtomicLongArray"].map(interner.intern)
        let arraySymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))
        let arrayType = sema.types.make(.classType(ClassType(
            classSymbol: arraySymbol,
            args: [],
            nullability: .nonNull
        )))
        let longArraySymbol = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "LongArray"].map(interner.intern))
        )
        let longArrayType = sema.types.make(.classType(ClassType(
            classSymbol: longArraySymbol,
            args: [],
            nullability: .nonNull
        )))

        let constructors = sema.symbols.lookupAll(fqName: constructorFQName).filter { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.receiverType == nil && signature.returnType == arrayType
        }
        let sizeConstructor = try #require(constructors.first { candidate in
            sema.symbols.functionSignature(for: candidate)?.parameterTypes == [sema.types.intType]
        })
        let arrayConstructor = try #require(constructors.first { candidate in
            sema.symbols.functionSignature(for: candidate)?.parameterTypes == [longArrayType]
        })

        let sizeInfo = try #require(sema.symbols.symbol(sizeConstructor))
        #expect(sizeInfo.visibility == .public)
        #expect(!sizeInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(sizeConstructor))

        let arrayInfo = try #require(sema.symbols.symbol(arrayConstructor))
        #expect(arrayInfo.visibility == .public)
        #expect(!arrayInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(arrayConstructor))
        #expect(sema.symbols.externalLinkName(for: arrayConstructor) == nil)

        let sourceFileID = try #require(sema.symbols.sourceFileID(for: sizeConstructor))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/atomics/AtomicLongArray/Stdlib.kt")
        #expect(sema.symbols.sourceFileID(for: arrayConstructor) == sourceFileID)

        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .call(callee, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicLongArray"
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 2)

        let chosenCallees = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        }
        #expect(chosenCallees.contains(sizeConstructor))
        #expect(chosenCallees.contains(arrayConstructor))
        #expect(chosenCallees.allSatisfy { sema.symbols.isSourceBackedSymbol($0) })
        #expect(calls.allSatisfy { sema.bindings.stdlibSpecialCallKind(for: $0) == nil })
    }
}

@Suite(.serialized)
struct AtomicLongArraySourceMigrationTests {
    @Test
    func canonicalLongArrayStoreAtUsesMemberAndKeepsOldImports() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
            import java.util.concurrent.atomic.storeAt as javaStore
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.storeAt
            import kotlin.concurrent.atomics.storeAt as legacyStore

            fun canonical(array: AtomicLongArray) = array.storeAt(newValue = 4294967297L, index = 0)
            fun oldImport(array: AtomicLongArray) = array.storeAt(value = 4294967297L, index = 0)
            fun alias(array: AtomicLongArray) = array.legacyStore(value = 4294967297L, index = 0)
            fun java(array: JavaAtomicLongArray) = array.javaStore(value = 4294967297L, index = 0)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let pkg = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let store = ctx.interner.intern("storeAt")
        let memberPath = pkg + [ctx.interner.intern("AtomicLongArray"), store]

        func callees(named name: InternedString) throws -> [SymbolID] {
            let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, Int)? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == name, ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return (id, range.start.offset)
            }
            return try calls.sorted { $0.1 < $1.1 }.map {
                try #require(sema.bindings.callBinding(for: $0.0)?.chosenCallee)
            }
        }

        let unaliased = try callees(named: store)
        try #require(unaliased.count == 2)
        let member = unaliased[0]
        #expect(sema.symbols.lookupAll(fqName: memberPath).filter {
            sema.symbols.symbol($0)?.kind == .function
        } == [member])
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(!sema.symbols.isSyntheticStubSymbol(member))
        #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.unitType)

        let alias = try #require(callees(named: ctx.interner.intern("legacyStore")).first)
        #expect(alias != member)
        #expect(alias == unaliased[1])
        #expect(sema.symbols.symbol(alias)?.fqName == pkg + [store])
        let java = try #require(callees(named: ctx.interner.intern("javaStore")).first)
        #expect(sema.symbols.symbol(java)?.fqName == ["java", "util", "concurrent", "atomic", "storeAt"].map(ctx.interner.intern))
    }

    @Test
    func testCanonicalLoadAtUsesMemberAndKeepsExplicitAlias() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.loadAt as legacyLoadAt

            fun read(array: AtomicLongArray): Long = array.loadAt(index = 0)
            fun legacyRead(array: AtomicLongArray): Long = array.legacyLoadAt(index = 0)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicLongArray")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == ctx.interner.intern(name),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        let member = try chosenCallee("loadAt")
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.longType)

        let alias = try chosenCallee("legacyLoadAt")
        #expect(alias != member)
        #expect(sema.symbols.symbol(alias)?.fqName == package + [ctx.interner.intern("loadAt")])
    }

    @Test
    func testConstructorsAreSourceBackedAndUseTheExpectedVisibility() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.ExperimentalStdlibApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        import kotlin.concurrent.AtomicLongArray
        import kotlin.concurrent.loadAt as aliasLoad
        import kotlin.concurrent.storeAt as aliasStore
        import kotlin.concurrent.get as aliasGet
        import kotlin.concurrent.set as aliasSet
        import kotlin.concurrent.exchangeAt as aliasExchange
        import kotlin.concurrent.compareAndSetAt as aliasCAS
        import kotlin.concurrent.compareAndExchangeAt as aliasCAX
        import kotlin.concurrent.fetchAndAddAt as aliasOldAdd
        import kotlin.concurrent.addAndFetchAt as aliasNewAdd
        import kotlin.concurrent.fetchAndIncrementAt as aliasOldInc
        import kotlin.concurrent.incrementAndFetchAt as aliasNewInc
        import kotlin.concurrent.fetchAndDecrementAt as aliasOldDec
        import kotlin.concurrent.decrementAndFetchAt as aliasNewDec

        fun direct(a: AtomicLongArray) {
            a.loadAt(index = 0)
            a.storeAt(index = 0, value = 7L)
            a.get(index = 0)
            a.set(index = 0, value = 7L)
            a.exchangeAt(index = 0, newValue = 7L)
            a.compareAndSetAt(index = 0, expectedValue = 7L, update = 8L)
            a.compareAndExchangeAt(index = 0, expectedValue = 8L, update = 9L)
            a.fetchAndAddAt(index = 0, delta = 1L)
            a.addAndFetchAt(index = 0, delta = 1L)
            a.fetchAndIncrementAt(index = 0)
            a.incrementAndFetchAt(index = 0)
            a.fetchAndDecrementAt(index = 0)
            a.decrementAndFetchAt(index = 0)
        }
        fun aliases(a: AtomicLongArray) {
            a.aliasLoad(index = 0)
            a.aliasStore(index = 0, value = 7L)
            a.aliasGet(index = 0)
            a.aliasSet(index = 0, value = 7L)
            a.aliasExchange(index = 0, newValue = 7L)
            a.aliasCAS(index = 0, expectedValue = 7L, update = 8L)
            a.aliasCAX(index = 0, expectedValue = 8L, update = 9L)
            a.aliasOldAdd(index = 0, delta = 1L)
            a.aliasNewAdd(index = 0, delta = 1L)
            a.aliasOldInc(index = 0)
            a.aliasNewInc(index = 0)
            a.aliasOldDec(index = 0)
            a.aliasNewDec(index = 0)
        }
        fun fromSize(size: Int): AtomicLongArray = AtomicLongArray(size)
        fun fromArray(values: LongArray): AtomicLongArray = AtomicLongArray(values)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected AtomicLongArray constructor source to type-check, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "AtomicLongArray"].map(interner.intern)
        let arraySymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))
        let arrayType = sema.types.make(.classType(ClassType(
            classSymbol: arraySymbol,
            args: [],
            nullability: .nonNull
        )))
        let longArraySymbol = try #require(
            sema.symbols.lookup(fqName: ["kotlin", "LongArray"].map(interner.intern))
        )
        let longArrayType = sema.types.make(.classType(ClassType(
            classSymbol: longArraySymbol,
            args: [],
            nullability: .nonNull
        )))

        let sizeConstructor = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.parameterTypes == [sema.types.intType]
                && signature.returnType == arrayType
        })
        let sizeInfo = try #require(sema.symbols.symbol(sizeConstructor))
        #expect(sizeInfo.visibility == .public)
        #expect(!sizeInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(sizeConstructor))

        let storageConstructor = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.parameterTypes == [longArrayType]
                && signature.returnType == arrayType
        })
        let storageInfo = try #require(sema.symbols.symbol(storageConstructor))
        #expect(storageInfo.visibility == .internal)
        #expect(!storageInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(storageConstructor))
        #expect(sema.symbols.externalLinkName(for: storageConstructor) == nil)

        let sourceFileID = try #require(sema.symbols.sourceFileID(for: sizeConstructor))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/AtomicLongArray/Stdlib.kt")
        #expect(sema.symbols.sourceFileID(for: storageConstructor) == sourceFileID)

        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicLongArray"
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 2)

        let chosenCallees = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        }
        #expect(chosenCallees.contains(sizeConstructor))
        #expect(chosenCallees.contains(storageConstructor))
        #expect(chosenCallees.allSatisfy { sema.symbols.isSourceBackedSymbol($0) })
        #expect(calls.allSatisfy { sema.bindings.stdlibSpecialCallKind(for: $0) == nil })
        try expectLegacyPrimitiveArrayMembers(ctx, ownerFQName: constructorFQName, valueType: sema.types.longType)
    }
}

@Suite
struct AtomicNativePtrAtomicsConstructorSourceTests {
    @Test
    func constructorAndStorageAreSourceBacked() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(
            kotlin.concurrent.atomics.ExperimentalAtomicApi::class,
            kotlinx.cinterop.ExperimentalForeignApi::class
        )
        import kotlin.concurrent.atomics.AtomicNativePtr
        import kotlinx.cinterop.NativePtr

        fun construct(value: NativePtr): AtomicNativePtr = AtomicNativePtr(value)
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let fqName = ["kotlin", "concurrent", "atomics", "AtomicNativePtr"].map(interner.intern)
        let classSymbol = try #require(sema.symbols.lookup(fqName: fqName))
        let classInfo = try #require(sema.symbols.symbol(classSymbol))
        #expect(classInfo.kind == .class)
        #expect(sema.symbols.isSourceBackedSymbol(classSymbol))

        let constructor = try #require(
            sema.symbols.lookupAll(fqName: fqName + [interner.intern("<init>")]).first {
                sema.symbols.symbol($0)?.kind == .constructor
            }
        )
        let constructorInfo = try #require(sema.symbols.symbol(constructor))
        #expect(!constructorInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(constructor))
        #expect(sema.symbols.externalLinkName(for: constructor) == nil)
        let fileID = try #require(constructorInfo.declSite?.start.file)
        #expect(ctx.sourceManager.path(of: fileID) == "__bundled_kotlin/concurrent/atomics/AtomicNativePtr/Stdlib.kt")

        let field = try #require(sema.symbols.lookup(fqName: fqName + [interner.intern("value")]))
        #expect(sema.symbols.isSourceBackedSymbol(field))
        #expect(sema.symbols.symbol(field)?.flags.contains(.mutable) == true)
    }

    @Test
    func noStdlibDoesNotInventAtomicNativePtrNominal() throws {
        let ctx = makeContextFromSource("""
        import kotlin.concurrent.atomics.AtomicNativePtr
        fun probe(value: AtomicNativePtr): AtomicNativePtr = value
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let name = ["kotlin", "concurrent", "atomics", "AtomicNativePtr"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: name).isEmpty)
    }
}

@Suite
struct AtomicScalarApiSurfaceTests {
    @Test(arguments: [false, true])
    func javaNumericAtomicUpdatesUseOrdinarySourceMembers(hasBundledSource: Bool) throws {
        let path = "java-numeric-atomic-updates.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliases = hasBundledSource ? """
            import kotlin.concurrent.getAndUpdate as intAliasGet
            import kotlin.concurrent.updateAndGet as intAliasNew
            import kotlin.concurrent.fetchAndUpdate as intAliasFetch
            import java.util.concurrent.atomic.getAndUpdate as longAliasGet
            import java.util.concurrent.atomic.updateAndGet as longAliasNew
            fun intAliases(a: AtomicInteger): Int {
                a.intAliasGet { it + 1 }
                a.intAliasNew { it + 1 }
                return a.intAliasFetch { it + 1 }
            }
            fun longAliases(a: AtomicLong): Long {
                a.longAliasGet { it + 1L }
                return a.longAliasNew { it + 1L }
            }
            """ : ""
        let source = """
            import java.util.concurrent.atomic.AtomicInteger
            import java.util.concurrent.atomic.AtomicLong
            \(aliases)
            fun intOps(a: AtomicInteger): Int {
                a.getAndUpdate { it + 1 }
                return a.updateAndGet { it + 1 }
            }
            fun longOps(a: AtomicLong): Long {
                a.getAndUpdate { it + 1L }
                return a.updateAndGet { it + 1L }
            }
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in [
                "java/util/concurrent/atomic/AtomicInteger.kt",
                "java/util/concurrent/atomic/AtomicLong.kt",
                "java/util/concurrent/atomic/Atomics.kt",
                "kotlin/concurrent/AtomicMigration.kt",
            ] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let javaPackage = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let kotlinPackage = ["kotlin", "concurrent"].map(ctx.interner.intern)
        if !hasBundledSource {
            #expect(ctx.errorDiagnostics.count == 4)
            #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
            for className in ["AtomicInteger", "AtomicLong"] {
                for name in ["getAndUpdate", "updateAndGet"] {
                    #expect(sema.symbols.lookupAll(
                        fqName: javaPackage + [className, name].map(ctx.interner.intern)
                    ).isEmpty)
                }
            }
            return
        }

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        for (name, intAlias, longAlias) in [
            ("getAndUpdate", "intAliasGet", "longAliasGet"),
            ("updateAndGet", "intAliasNew", "longAliasNew"),
        ] {
            var expectedMembers: Set<SymbolID> = []
            for (className, type, alias, aliasPackage) in [
                ("AtomicInteger", sema.types.intType, intAlias, kotlinPackage),
                ("AtomicLong", sema.types.longType, longAlias, javaPackage),
            ] {
                let fqName = javaPackage + [ctx.interner.intern(className)]
                let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                    .filter { sema.symbols.symbol($0)?.kind == .function }
                let member = try #require(members.count == 1 ? members.first : nil)
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member))
                #expect(!sema.symbols.isSyntheticStubSymbol(member))
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.returnType == type)
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["transform"])
                let parameter = try #require(signature.parameterTypes.count == 1 ? signature.parameterTypes.first : nil)
                guard case let .functionType(transform) = sema.types.kind(of: parameter) else {
                    Issue.record("Expected an ordinary typed update callback")
                    continue
                }
                #expect(transform.params == [type])
                #expect(transform.returnType == type)
                expectedMembers.insert(member)

                let calls = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                let call = try #require(calls.count == 1 ? calls.first : nil)
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(chosen != member)
                #expect(sema.symbols.symbol(chosen)?.fqName == aliasPackage + [ctx.interner.intern(name)])
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == expectedMembers)
        }
        let fetch = memberCallExprIDs(named: "intAliasFetch", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        let call = try #require(fetch.count == 1 ? fetch.first : nil)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.fqName == kotlinPackage + [ctx.interner.intern("fetchAndUpdate")])
        #expect(sema.symbols.isSourceBackedSymbol(chosen))
    }

    @Test
    func canonicalScalarsRejectJavaMethodNames() throws {
        let arithmeticCalls = [
            "getAndAdd(3)", "addAndGet(3)", "incrementAndGet()", "decrementAndGet()",
            "getAndIncrement()", "getAndDecrement()",
        ]
        let coreCalls = ["get()", "set(VALUE)", "getAndSet(VALUE)"]
        let updateCalls = ["getAndUpdate { it }", "updateAndGet { it }"]
        let calls = [
            ("ai", arithmeticCalls + coreCalls.map { $0.replacingOccurrences(of: "VALUE", with: "3") } + updateCalls),
            ("al", arithmeticCalls.map { $0.replacingOccurrences(of: "(3)", with: "(3L)") }
                + coreCalls.map { $0.replacingOccurrences(of: "VALUE", with: "3L") } + updateCalls),
            ("ar", coreCalls.map { $0.replacingOccurrences(of: "VALUE", with: "\"z\"") } + updateCalls),
            ("ab", coreCalls.map { $0.replacingOccurrences(of: "VALUE", with: "false") } + updateCalls),
        ].flatMap { receiver, methods in methods.map { "\(receiver).\($0)" } }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.*
        import kotlin.concurrent.getAndUpdate
        import kotlin.concurrent.updateAndGet
        fun main() {
            val ai = AtomicInt(0)
            val al = AtomicLong(0L)
            val ar = AtomicReference("x")
            val ab = AtomicBoolean(true)
            \(calls.joined(separator: "\n    "))
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == calls.count, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" }, "\(errors)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let memberCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, _, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return id
        }
        #expect(memberCalls.count == calls.count)
        for call in memberCalls {
            #expect(sema.bindings.callBinding(for: call) == nil)
        }
    }

    @Test
    func canonicalAtomicsRejectNonCanonicalMembers() throws {
        let scalarCalls = [
            ("ai", ["get()", "set(3)", "getAndSet(3)", "lazySet(3)", "getAndUpdate { it }", "updateAndGet { it }"]),
            ("al", ["get()", "set(3L)", "getAndSet(3L)", "lazySet(3L)", "getAndUpdate { it }", "updateAndGet { it }"]),
            ("ar", ["get()", "set(\"z\")", "getAndSet(\"z\")", "lazySet(\"z\")", "getAndUpdate { it }", "updateAndGet { it }"]),
            ("ab", ["get()", "set(false)", "getAndSet(false)", "fetchAndUpdate { it }", "updateAndFetch { it }", "update { it }"]),
        ].flatMap { receiver, methods in methods.map { "\(receiver).\($0)" } }
        let scalarReads = ["ai.value", "al.value", "ar.value", "ab.value"]
        let arrayCalls = [
            ("ia", ["getAndSet(0, 1)", "compareAndSet(0, 1, 2)", "compareAndExchange(0, 1, 2)",
                    "getAndAdd(0, 1)", "addAndGet(0, 1)", "getAndIncrement(0)", "incrementAndGet(0)",
                    "getAndDecrement(0)", "decrementAndGet(0)"]),
            ("la", ["getAndSet(0, 1L)", "compareAndSet(0, 1L, 2L)", "compareAndExchange(0, 1L, 2L)",
                    "getAndAdd(0, 1L)", "addAndGet(0, 1L)", "getAndIncrement(0)", "incrementAndGet(0)",
                    "getAndDecrement(0)", "decrementAndGet(0)"]),
            ("ra", ["getAndSet(0, \"y\")", "compareAndSet(0, \"y\", \"z\")", "compareAndExchange(0, \"z\", \"w\")"]),
        ].flatMap { receiver, methods in methods.map { "\(receiver).\($0)" } }
        let arrayReads = ["ia[0]", "la[0]", "ra[0]", "ia.length", "la.length", "ra.length"]
        let arrayWrites = ["ia[0] = 1", "la[0] = 1L", "ra[0] = \"x\""]
        let factories = ["atomicArrayOf(\"x\")", "AtomicArray<Int>(3)"]
        let bad = scalarCalls + scalarReads + arrayCalls + arrayReads + arrayWrites + factories
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.*
        fun main() {
            val ai = AtomicInt(0)
            val al = AtomicLong(0L)
            val ar = AtomicReference("x")
            val ab = AtomicBoolean(true)
            val ia = AtomicIntArray(2)
            val la = AtomicLongArray(2)
            val ra = atomicArrayOfNulls<String>(1)
            \(bad.joined(separator: "\n    "))
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(ctx)
            let errors = ctx.errorDiagnostics
            #expect(errors.count == bad.count, "\(errors)")
        }
    }

    @Test(arguments: [false, true])
    func javaNumericAtomicFinalWrappersUseOrdinarySource(hasBundledSource: Bool) throws {
        let path = "java-numeric-atomic-wrappers.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliases = hasBundledSource ? """
            import java.util.concurrent.atomic.lazySet as aliasLazy
            import java.util.concurrent.atomic.weakCompareAndSet as aliasWeak
            import kotlin.concurrent.fetchAndUpdate as aliasFetch
            fun intAliases(a: AtomicInteger): Int {
                a.aliasLazy(4)
                a.aliasWeak(4, 5)
                return a.aliasFetch { it + 1 }
            }
            fun longAliases(a: AtomicLong): Boolean {
                a.aliasLazy(4L)
                return a.aliasWeak(4L, 5L)
            }
            """ : ""
        let source = """
            import java.util.concurrent.atomic.AtomicInteger
            import java.util.concurrent.atomic.AtomicLong
            \(aliases)
            fun intOps(a: AtomicInteger): Int {
                a.lazySet(newValue = 1)
                a.weakCompareAndSet(expect = 1, update = 2)
                return a.fetchAndUpdate(transform = { it + 1 })
            }
            fun longOps(a: AtomicLong): Boolean {
                a.lazySet(newValue = 4294967297L)
                return a.weakCompareAndSet(expect = 4294967297L, update = -1L)
            }
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in [
                "java/util/concurrent/atomic/AtomicInteger.kt",
                "java/util/concurrent/atomic/AtomicLong.kt",
                "java/util/concurrent/atomic/Atomics.kt",
                "kotlin/concurrent/AtomicMigration.kt",
            ] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let javaPackage = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let kotlinPackage = ["kotlin", "concurrent"].map(ctx.interner.intern)
        if hasBundledSource {
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
        let ast = try #require(ctx.ast)
        for (name, alias, labels) in [
            ("lazySet", "aliasLazy", ["newValue"]),
            ("weakCompareAndSet", "aliasWeak", ["expect", "update"]),
            ("fetchAndUpdate", "aliasFetch", ["transform"]),
        ] {
            var expectedMembers: Set<SymbolID> = []
            for (className, type) in [("AtomicInteger", sema.types.intType), ("AtomicLong", sema.types.longType)] {
                if name == "fetchAndUpdate" && className == "AtomicLong" { continue }
                let fqName = javaPackage + [ctx.interner.intern(className)]
                let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                    .filter { sema.symbols.symbol($0)?.kind == .function }
                if !hasBundledSource {
                    #expect(members.isEmpty)
                    continue
                }
                let member = try #require(members.count == 1 ? members.first : nil)
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member))
                #expect(!sema.symbols.isSyntheticStubSymbol(member))
                #expect(sema.symbols.externalLinkName(for: member) == nil)
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
                if name == "fetchAndUpdate" {
                    #expect(signature.returnType == type)
                    let callback = try #require(signature.parameterTypes.first)
                    guard case let .functionType(transform) = sema.types.kind(of: callback) else {
                        Issue.record("Expected numeric update callback")
                        continue
                    }
                    #expect(transform.params == [type])
                    #expect(transform.returnType == type)
                } else {
                    #expect(signature.parameterTypes == Array(repeating: type, count: labels.count))
                    #expect(signature.returnType == (name == "lazySet" ? sema.types.unitType : sema.types.booleanType))
                }
                expectedMembers.insert(member)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == (name == "fetchAndUpdate" ? 1 : 2))
            if hasBundledSource {
                #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == expectedMembers)
                let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(aliases.count == calls.count)
                for call in aliases {
                    let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                    #expect(sema.symbols.isSourceBackedSymbol(chosen))
                    let package = name == "fetchAndUpdate" ? kotlinPackage : javaPackage
                    if name == "fetchAndUpdate" {
                        let extensions = sema.symbols.lookupAll(fqName: package + [ctx.interner.intern(name)]).filter {
                            guard let receiver = sema.symbols.functionSignature(for: $0)?.receiverType,
                                  case let .classType(receiverClass) = sema.types.kind(of: receiver)
                            else { return false }
                            return sema.symbols.symbol(receiverClass.classSymbol)?.fqName == javaPackage + [ctx.interner.intern("AtomicInteger")]
                                && sema.symbols.isSourceBackedSymbol($0)
                        }
                        let extensionOwner = try #require(extensions.count == 1 ? extensions.first : nil)
                        #expect(chosen == extensionOwner || expectedMembers.contains(chosen))
                    } else {
                        #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
                    }
                }
            } else {
                #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
            }
        }
        if !hasBundledSource {
            #expect(ctx.errorDiagnostics.count == 5)
            #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
        }
    }

    @Test
    func canonicalIntArrayExchangeAtUsesMemberAndKeepsExplicitAlias() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.exchangeAt as legacyExchangeAt

            fun exchange(array: AtomicIntArray): Int = array.exchangeAt(newValue = 7, index = 0)
            fun legacyExchange(array: AtomicIntArray): Int = array.legacyExchangeAt(newValue = 7, index = 0)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicIntArray")]
        ).first { sema.symbols.symbol($0)?.kind == .class })
        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == ctx.interner.intern(name),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }
        let member = try chosenCallee("exchangeAt")
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.intType)
        let alias = try chosenCallee("legacyExchangeAt")
        #expect(alias != member)
        #expect(sema.symbols.symbol(alias)?.fqName == package + [ctx.interner.intern("exchangeAt")])
    }

    @Test
    func canonicalLongArrayExchangeAtUsesMemberAndKeepsExplicitAlias() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.exchangeAt as legacyExchangeAt

            fun exchange(array: AtomicLongArray): Long = array.exchangeAt(newValue = 4294967297L, index = 0)
            fun legacyExchange(array: AtomicLongArray): Long = array.legacyExchangeAt(newValue = 4294967297L, index = 0)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let ownerName = package + [ctx.interner.intern("AtomicLongArray")]
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerName))

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == ctx.interner.intern(name),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        let member = try chosenCallee("exchangeAt")
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(sema.symbols.isSourceBackedSymbol(member))
        let sameOwnerFunctions = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("exchangeAt")])
            .filter { sema.symbols.symbol($0)?.kind == .function }
        #expect(sameOwnerFunctions == [member], "The source member must replace the synthetic overload")
        #expect(!sema.symbols.isSyntheticStubSymbol(member))
        #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.longType)
        let alias = try chosenCallee("legacyExchangeAt")
        #expect(alias != member)
        #expect(sema.symbols.symbol(alias)?.fqName == package + [ctx.interner.intern("exchangeAt")])
        #expect(sema.symbols.functionSignature(for: alias)?.returnType == sema.types.longType)
    }

    @Test
    func canonicalAtomicsApiSurfaceResolves() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.*
        fun main() {
            val ai = AtomicInt(0)
            println(ai.load()); ai.store(1); println(ai.exchange(2))
            println(ai.compareAndSet(2, 3)); println(ai.compareAndExchange(3, 4))
            println(ai.fetchAndAdd(1)); println(ai.addAndFetch(1))
            println(ai.fetchAndIncrement()); println(ai.incrementAndFetch())
            println(ai.fetchAndDecrement()); println(ai.decrementAndFetch())
            ai.update { it }; println(ai.updateAndFetch { it }); println(ai.fetchAndUpdate { it })
            ai += 1; ai -= 1; println(ai.toString())
            val al = AtomicLong(0L); al.update { it }; println(al.fetchAndUpdate { it } + al.updateAndFetch { it })
            val ab = AtomicBoolean(true)
            println(ab.load()); ab.store(false); println(ab.exchange(true))
            println(ab.compareAndSet(true, false)); println(ab.compareAndExchange(false, true)); println(ab.toString())
            val ar = AtomicReference("x")
            println(ar.load()); ar.store("y"); println(ar.exchange("z"))
            println(ar.compareAndSet("z", "w")); println(ar.compareAndExchange("w", "v"))
            ar.update { it }; println(ar.updateAndFetch { it }); println(ar.fetchAndUpdate { it }); println(ar.toString())
            val ia = AtomicIntArray(2)
            val ia2 = AtomicIntArray(intArrayOf(1, 2))
            val ia3 = AtomicIntArray(2) { it }
            ia.storeAt(0, 1); println(ia.loadAt(0)); println(ia.exchangeAt(0, 2))
            println(ia.compareAndSetAt(0, 2, 3)); println(ia.compareAndExchangeAt(0, 3, 4))
            println(ia.fetchAndAddAt(0, 1)); println(ia.addAndFetchAt(0, 1))
            println(ia.fetchAndIncrementAt(0)); println(ia.incrementAndFetchAt(0))
            println(ia.fetchAndDecrementAt(0)); println(ia.decrementAndFetchAt(0))
            ia.updateAt(0) { it }; println(ia.updateAndFetchAt(0) { it }); println(ia.fetchAndUpdateAt(0) { it })
            println(ia.size); println(ia.toString()); println(ia2.size); println(ia3.size)
            val la = AtomicLongArray(1); la.storeAt(0, 1L); println(la.loadAt(0) + la.size)
            val ra = atomicArrayOfNulls<String>(1)
            val rb = AtomicArray(arrayOf("a"))
            val rc = AtomicArray(2) { "i$it" }
            ra.storeAt(newValue = "x", index = 0); println(ra.loadAt(0) + ra.size + rb.size + rc.size)
            println(ra.exchangeAt(0, "z")); println(ra.compareAndSetAt(0, "z", "w"))
            println(ra.compareAndExchangeAt(0, "w", "v"))
            ra.updateAt(0) { it }; println(ra.updateAndFetchAt(0) { it }); println(ra.fetchAndUpdateAt(0) { it })
            println(ra.toString())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func canonicalIntArrayCompareAtUsesMembersAndKeepsExplicitAliases() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.compareAndExchangeAt as legacyCAX
            import kotlin.concurrent.atomics.compareAndSetAt as legacyCAS

            fun cax(a: AtomicIntArray): Int = a.compareAndExchangeAt(newValue = 7, expectedValue = 0, index = 0)
            fun cas(a: AtomicIntArray): Boolean = a.compareAndSetAt(newValue = 7, expectedValue = 0, index = 0)
            fun legacyCax(a: AtomicIntArray): Int = a.legacyCAX(update = 7, expectedValue = 0, index = 0)
            fun legacyCas(a: AtomicIntArray): Boolean = a.legacyCAS(update = 7, expectedValue = 0, index = 0)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicIntArray")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == ctx.interner.intern(name),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return id
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }
        for (name, alias, result) in [
            ("compareAndExchangeAt", "legacyCAX", sema.types.intType),
            ("compareAndSetAt", "legacyCAS", sema.types.booleanType),
        ] {
            let member = try chosenCallee(name)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.functionSignature(for: member)?.returnType == result)
            let legacy = try chosenCallee(alias)
            #expect(legacy != member)
            #expect(sema.symbols.symbol(legacy)?.fqName == package + [ctx.interner.intern(name)])
        }
    }

    // KUU-4412: java.util.concurrent.atomic.AtomicReference is a Java class,
    // so its type variable is flexible — `AtomicReference<Any>(null)` and
    // `set(null)` are legal for any type argument. Kotlin-declared surfaces
    // (`kotlin.concurrent`, `kotlin.concurrent.atomics`) stay strict.
    @Test
    func javaAtomicReferenceAcceptsNullForFlexibleTypeArgument() throws {
        let source = """
        import java.util.concurrent.atomic.AtomicReference
        import kotlin.concurrent.AtomicReference as LegacyReference
        fun main() {
            val ref = AtomicReference<Any>(null)
            ref.set(null)
            println(ref.get())
            val s = AtomicReference<String>("a")
            s.set(null)
            println(s.get())
            val n = AtomicReference<Any?>(null)
            n.set(42)
            println(n.get())
            val legacy = LegacyReference("k")
            println(legacy.get())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func kotlinAtomicReferenceRejectsNullForNonNullTypeArgument() throws {
        let source = """
        import kotlin.concurrent.AtomicReference
        fun main() {
            val ref = AtomicReference<Any>(null)
            println(ref.get())
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-TYPE-0001" }, "\(errors)")
    }

    @Test(arguments: [false, true])
    func javaIntegerNativeCompatibilityUsesOrdinaryCoreMembers(hasBundledSource: Bool) throws {
        let path = "java-atomic-integer-native.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.util.concurrent.atomic.AtomicInteger
            fun probe(): Int {
                val a = AtomicInteger(size = 0)
                a.load()
                a.store(value = 1)
                a.exchange(new = 2)
                a.get()
                a.set(value = 3)
                a.getAndSet(newValue = 4)
                a.compareAndSet(expect = 4, update = 5)
                a.compareAndExchange(expect = 5, update = 6)
                a.fetchAndAdd(delta = 1)
                a.getAndAdd(delta = 2)
                a.addAndFetch(delta = 3)
                a.addAndGet(delta = 4)
                a.fetchAndIncrement()
                a.getAndIncrement()
                a.fetchAndDecrement()
                a.getAndDecrement()
                a.incrementAndFetch()
                a.incrementAndGet()
                a.decrementAndFetch()
                a.decrementAndGet()
                a.value = 14
                return a.value
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/java/util/concurrent/atomic/AtomicInteger.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "java-atomic-integer-native-bundled.kt", contents: source, origin: .bundledStdlib)
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fqName = ["java", "util", "concurrent", "atomic", "AtomicInteger"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.isSourceBackedSymbol(owner) == hasBundledSource)
        let expected: [(String, String, Int)] = [
            ("load", "__kk_atomic_int_load", 1), ("store", "__kk_atomic_int_store", 2),
            ("exchange", "__kk_atomic_int_exchange", 2), ("get", "__kk_atomic_int_load", 1),
            ("set", "__kk_atomic_int_store", 2), ("getAndSet", "__kk_atomic_int_exchange", 2),
            ("compareAndSet", "kk_atomic_int_compareAndSet", 3), ("compareAndExchange", "__kk_atomic_int_compareAndExchange", 3),
            ("fetchAndAdd", "__kk_atomic_int_fetchAndAdd", 2), ("getAndAdd", "__kk_atomic_int_fetchAndAdd", 2),
            ("addAndFetch", "__kk_atomic_int_addAndFetch", 2), ("addAndGet", "__kk_atomic_int_addAndFetch", 2),
            ("fetchAndIncrement", "__kk_atomic_int_fetchAndIncrement", 1), ("getAndIncrement", "__kk_atomic_int_fetchAndIncrement", 1),
            ("fetchAndDecrement", "__kk_atomic_int_fetchAndDecrement", 1), ("getAndDecrement", "__kk_atomic_int_fetchAndDecrement", 1),
            ("incrementAndFetch", "__kk_atomic_int_incrementAndFetch", 1), ("incrementAndGet", "__kk_atomic_int_incrementAndFetch", 1),
            ("decrementAndFetch", "__kk_atomic_int_decrementAndFetch", 1), ("decrementAndGet", "__kk_atomic_int_decrementAndFetch", 1),
        ]
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        for (name, link, arity) in expected {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                sema.symbols.symbol($0)?.kind == .function
            }
            let member = try #require(members.count == 1 ? members.first : nil, "\(name)")
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
            #expect(sema.symbols.externalLinkName(for: member) == link)
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
            #expect(body.contains { instruction in
                guard case let .call(_, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                return ctx.interner.resolve(callee) == link && args.count == arity && !canThrow
            })
        }
        let property = try #require(sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("value")]).first {
            sema.symbols.symbol($0)?.kind == .property
        })
        #expect(sema.symbols.isSourceBackedSymbol(property) == hasBundledSource)
        #expect(sema.symbols.symbol(property)?.flags.contains(.synthetic) == !hasBundledSource)
        #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
        #expect(sema.symbols.parentSymbol(for: property) == owner)
        #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
        #expect(sema.bindings.identifierSymbols.contains { expression, symbol in
            symbol == property && isUserSourceExpr(expression, in: ctx)
        })
        if hasBundledSource {
            #expect(sema.symbols.externalLinkName(for: property) == nil)
        } else {
            #expect(sema.symbols.externalLinkName(for: property) == "__kk_atomic_int_load")
        }
    }

    @Test(arguments: [false, true])
    func javaNumericAtomicAccumulatorsUseOrdinarySourceMembers(hasBundledSource: Bool) throws {
        let path = "java-numeric-atomic-accumulators.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliases = hasBundledSource ? """
            import java.util.concurrent.atomic.getAndAccumulate as aliasGet
            import java.util.concurrent.atomic.accumulateAndGet as aliasNew
            fun intAliases(a: AtomicInteger): Int {
                a.aliasGet(2) { old, x -> old + x }
                return a.aliasNew(2) { old, x -> old + x }
            }
            fun longAliases(a: AtomicLong): Long {
                a.aliasGet(2L) { old, x -> old + x }
                return a.aliasNew(2L) { old, x -> old + x }
            }
            """ : ""
        let source = """
            import java.util.concurrent.atomic.AtomicInteger
            import java.util.concurrent.atomic.AtomicLong
            \(aliases)
            fun intOps(a: AtomicInteger): Int {
                a.getAndAccumulate(2) { old, x -> old + x }
                return a.accumulateAndGet(2) { old, x -> old + x }
            }
            fun longOps(a: AtomicLong): Long {
                a.getAndAccumulate(2L) { old, x -> old + x }
                return a.accumulateAndGet(2L) { old, x -> old + x }
            }
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in ["AtomicInteger.kt", "AtomicLong.kt", "Atomics.kt"] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/java/util/concurrent/atomic/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let package = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        if !hasBundledSource {
            #expect(ctx.errorDiagnostics.count == 4)
            #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
            for className in ["AtomicInteger", "AtomicLong"] {
                for name in ["getAndAccumulate", "accumulateAndGet"] {
                    #expect(sema.symbols.lookupAll(
                        fqName: package + [className, name].map(ctx.interner.intern)
                    ).isEmpty)
                }
            }
            return
        }

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        for (name, alias) in [("getAndAccumulate", "aliasGet"), ("accumulateAndGet", "aliasNew")] {
            var expectedMembers: Set<SymbolID> = []
            for (className, type) in [("AtomicInteger", sema.types.intType), ("AtomicLong", sema.types.longType)] {
                let fqName = package + [ctx.interner.intern(className)]
                let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                    .filter { sema.symbols.symbol($0)?.kind == .function }
                let member = try #require(members.count == 1 ? members.first : nil)
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member))
                #expect(!sema.symbols.isSyntheticStubSymbol(member))
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.returnType == type)
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["x", "accumulator"])
                #expect(signature.parameterTypes.count == 2)
                #expect(signature.parameterTypes.first == type)
                let callback = try #require(signature.parameterTypes.last)
                guard case let .functionType(accumulator) = sema.types.kind(of: callback) else {
                    Issue.record("Expected an ordinary typed accumulator callback")
                    continue
                }
                #expect(accumulator.params == [type, type])
                #expect(accumulator.returnType == type)
                expectedMembers.insert(member)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == expectedMembers)

            let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(aliases.count == 2)
            var chosenAliases: Set<SymbolID> = []
            for call in aliases {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(!expectedMembers.contains(chosen))
                #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
                chosenAliases.insert(chosen)
            }
            #expect(chosenAliases.count == 2)
        }
    }

    @Test
    func javaAndLegacyAliasesAndUserExtensionsRemainCallable() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        import kotlin.concurrent.atomics.*
        import java.util.concurrent.atomic.AtomicInteger
        import kotlin.concurrent.AtomicInt as LegacyInt
        import kotlin.concurrent.AtomicReference as LegacyReference
        fun AtomicInt.getAndAdd(delta: Int): Int = fetchAndAdd(delta)
        fun main() {
            val java = AtomicInteger(0)
            java.getAndAdd(3)
            java.addAndGet(3)
            java.incrementAndGet()
            java.decrementAndGet()
            java.getAndIncrement()
            java.getAndDecrement()
            java.getAndSet(0)
            java.get()
            java.set(0)
            val legacy = LegacyInt(0)
            legacy.getAndAdd(3)
            legacy.incrementAndGet()
            val reference = LegacyReference("x")
            reference.getAndSet("z")
            val canonical = AtomicInt(0)
            canonical.getAndAdd(3)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct AtomicLongArrayCompareAndSetSourceTests {
    @Test
    func canonicalLongArrayCompareAndSetUsesMemberAndKeepsOldImports() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import java.util.concurrent.atomic.AtomicLongArray as JavaAtomicLongArray
            import java.util.concurrent.atomic.compareAndSetAt as javaCAS
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.compareAndSetAt
            import kotlin.concurrent.atomics.compareAndSetAt as legacyCAS

            fun canonical(array: AtomicLongArray): Boolean =
                array.compareAndSetAt(newValue = 4294967297L, expectedValue = 0L, index = 0)
            fun previouslyImported(array: AtomicLongArray): Boolean =
                array.compareAndSetAt(update = 4294967297L, expectedValue = 0L, index = 0)
            fun aliased(array: AtomicLongArray): Boolean =
                array.legacyCAS(update = 4294967297L, expectedValue = 0L, index = 0)
            fun java(array: JavaAtomicLongArray): Boolean =
                array.javaCAS(update = 4294967297L, expectedValue = 0L, index = 0)
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try #require(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = package + [ctx.interner.intern("AtomicLongArray")]
        let memberName = ctx.interner.intern("compareAndSetAt")

        func callees(named name: String) throws -> [SymbolID] {
            let internedName = ctx.interner.intern(name)
            let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, Int)? in
                let id = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(id),
                      callee == internedName,
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return (id, range.start.offset)
            }
            return try calls.sorted { $0.1 < $1.1 }.map {
                try #require(sema.bindings.callBinding(for: $0.0)?.chosenCallee)
            }
        }

        let members = try callees(named: "compareAndSetAt")
        try #require(members.count == 2)
        let member = members[0]
        let matchingMembers = symbols.lookupAll(fqName: owner + [memberName])
            .filter { symbols.symbol($0)?.kind == .function }
        let sourceBacked = symbols.isSourceBackedSymbol(member)
        let synthetic = symbols.isSyntheticStubSymbol(member)
        #expect(matchingMembers == [member])
        #expect(sourceBacked)
        #expect(!synthetic)
        #expect(symbols.functionSignature(for: member)?.returnType == sema.types.booleanType)

        let legacy = try #require(callees(named: "legacyCAS").first)
        #expect(legacy == members[1])
        #expect(legacy != member)
        #expect(symbols.symbol(legacy)?.fqName == package + [memberName])

        let java = try #require(callees(named: "javaCAS").first)
        #expect(symbols.symbol(java)?.fqName ==
            ["java", "util", "concurrent", "atomic", "compareAndSetAt"].map(ctx.interner.intern))
        #expect(symbols.functionSignature(for: java)?.returnType == sema.types.booleanType)
    }
}

@Suite(.serialized)
struct JavaAtomicReferenceArraySourceTests {
    @Test(arguments: [false, true])
    func nullableClassGenericMembersUseOrdinarySourceWhenBundled(hasBundledSource: Bool) throws {
        let path = "java-atomic-reference-array.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let sourceOnly = hasBundledSource ? """
            import java.util.concurrent.atomic.getAndSet as aliasSwap
            import java.util.concurrent.atomic.compareAndSet as aliasCAS
            import java.util.concurrent.atomic.weakCompareAndSet as aliasWeak
            import java.util.concurrent.atomic.lazySet as aliasLazy
            import java.util.concurrent.atomic.length as aliasLength
            import java.util.concurrent.atomic.getAndUpdate as aliasGetUpdate
            import java.util.concurrent.atomic.updateAndGet as aliasUpdateGet
            import java.util.concurrent.atomic.getAndAccumulate as aliasGetAccumulate
            import java.util.concurrent.atomic.accumulateAndGet as aliasAccumulateGet
            fun <T> higherOrder(a: AtomicReferenceArray<T>, value: T?): T? {
                a.getAndUpdate(index = 0, transform = { value })
                a.updateAndGet(index = 0, transform = { null })
                a.getAndAccumulate(index = 0, x = value, accumulator = { old, x -> x })
                a.accumulateAndGet(index = 0, x = value, accumulator = { old, x -> old })
                a.aliasGetUpdate(0) { value }
                a.aliasUpdateGet(0) { null }
                a.aliasGetAccumulate(0, value) { old, x -> x }
                return a.aliasAccumulateGet(0, value) { old, x -> old }
            }
            fun <T> wrappers(a: AtomicReferenceArray<T>, value: T?): Int {
                a.getAndSet(index = 0, newValue = value)
                a.compareAndSet(index = 0, expect = null, update = value)
                a.weakCompareAndSet(index = 0, expect = value, update = null)
                a.lazySet(index = 0, newValue = null)
                a.aliasSwap(0, value)
                a.aliasCAS(0, null, value)
                a.aliasWeak(0, value, null)
                a.aliasLazy(0, null)
                a.aliasLength()
                return a.length()
            }
            """ : ""
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.util.concurrent.atomic.AtomicReferenceArray
            \(sourceOnly)

            fun make() { val a = AtomicReferenceArray<Int>(size = 2); a.size }

            fun <T> probe(a: AtomicReferenceArray<T>, value: T?): T? {
                a.loadAt(index = 0)
                a.storeAt(index = 0, value = null)
                a.get(index = 0)
                a.set(index = 0, value = value)
                a.exchangeAt(index = 0, newValue = null)
                a.compareAndSetAt(index = 0, expect = null, update = value)
                return a.compareAndExchangeAt(index = 0, expect = value, update = null)
            }

            fun indexed(a: AtomicReferenceArray<Int>): Int? {
                a[0] = null
                return a[0]
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in ["AtomicReferenceArray.kt", "Atomics.kt"] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/java/util/concurrent/atomic/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let symbols = sema.symbols
        let fqName = ["java", "util", "concurrent", "atomic", "AtomicReferenceArray"].map(ctx.interner.intern)
        let owner = try #require(symbols.lookupNominal(fqName: fqName))
        #expect(symbols.isSourceBackedSymbol(owner) == hasBundledSource)
        let typeParameter = try #require(sema.types.allTypeParameterSymbols(for: owner).first)
        let constructors = symbols.lookupAll(fqName: fqName + [ctx.interner.intern("<init>")]).filter {
            symbols.symbol($0)?.kind == .constructor
        }
        let ctor = try #require(constructors.count == 1 ? constructors.first : nil)
        #expect(symbols.isSourceBackedSymbol(ctor) == hasBundledSource)
        let ctorSignature = try #require(symbols.functionSignature(for: ctor))
        #expect(ctorSignature.parameterTypes == [sema.types.intType])
        #expect(ctorSignature.classTypeParameterCount == 1)

        var physicalArities: [String: Int] = [:]
        var checkedMembers: [SymbolID: SymbolID] = [:]
        var delegateMembers: [SymbolID: String] = [:]
        let expected: [(String, [String])] = [
            ("loadAt", ["index"]), ("storeAt", ["index", "value"]),
            ("get", ["index"]), ("set", ["index", "value"]),
            ("exchangeAt", ["index", "newValue"]),
            ("compareAndSetAt", ["index", "expect", "update"]),
            ("compareAndExchangeAt", ["index", "expect", "update"]),
        ]
        for (name, labels) in expected {
            let members = symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                symbols.symbol($0)?.kind == .function
            }
            let member = try #require(members.count == 1 ? members.first : nil, "\(name)")
            #expect(symbols.parentSymbol(for: member) == owner)
            #expect(symbols.isSourceBackedSymbol(member) == hasBundledSource)
            let signature = try #require(symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == [typeParameter])
            #expect(signature.parameterTypes.first == sema.types.intType)
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            for parameter in signature.parameterTypes.dropFirst() {
                guard case let .typeParam(type) = sema.types.kind(of: parameter) else {
                    Issue.record("\(name) must accept the nullable class type parameter")
                    continue
                }
                #expect(type.symbol == typeParameter)
                #expect(type.nullability == .nullable)
            }
            if name == "storeAt" || name == "set" {
                #expect(signature.returnType == sema.types.unitType)
            } else if name == "compareAndSetAt" {
                #expect(signature.returnType == sema.types.booleanType)
            } else {
                guard case let .typeParam(result) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("\(name) must return the nullable class type parameter")
                    continue
                }
                #expect(result.symbol == typeParameter)
                #expect(result.nullability == .nullable)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(!calls.isEmpty)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
            if hasBundledSource {
                #expect(symbols.externalLinkName(for: member) == nil)
                if name == "get" || name == "set" {
                    delegateMembers[member] = name == "get" ? "loadAt" : "storeAt"
                    continue
                }
                let rawName = "__kkAtomicRefArray" + name.prefix(1).uppercased() + name.dropFirst()
                let raw = try #require(symbols.lookupAll(fqName: fqName + [ctx.interner.intern(rawName)]).first {
                    symbols.symbol($0)?.kind == .function
                })
                #expect(symbols.parentSymbol(for: raw) == owner)
                let rawSignature = try #require(symbols.functionSignature(for: raw))
                #expect(rawSignature.parameterTypes == signature.parameterTypes)
                #expect(rawSignature.returnType == signature.returnType)
                #expect(rawSignature.classTypeParameterCount == 1)
                let link = try #require(symbols.externalLinkName(for: raw))
                physicalArities[link] = labels.count + 1
                checkedMembers[member] = raw
            } else {
                let link = try #require(symbols.externalLinkName(for: member))
                physicalArities[link] = labels.count + 1
            }
        }
        for (name, alias, labels) in [
            ("getAndSet", "aliasSwap", ["index", "newValue"]),
            ("compareAndSet", "aliasCAS", ["index", "expect", "update"]),
            ("weakCompareAndSet", "aliasWeak", ["index", "expect", "update"]),
            ("lazySet", "aliasLazy", ["index", "newValue"]),
            ("length", "aliasLength", []),
        ] {
            let interned = ctx.interner.intern(name)
            let members = symbols.lookupAll(fqName: fqName + [interned])
                .filter { symbols.symbol($0)?.kind == .function }
            if !hasBundledSource {
                #expect(members.isEmpty)
                continue
            }
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(symbols.parentSymbol(for: member) == owner)
            #expect(symbols.isSourceBackedSymbol(member))
            #expect(!symbols.isSyntheticStubSymbol(member))
            let signature = try #require(symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == [typeParameter])
            #expect(signature.parameterTypes.count == labels.count)
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            if name == "length" {
                #expect(signature.parameterTypes.isEmpty)
                #expect(signature.returnType == sema.types.intType)
            } else {
                #expect(signature.parameterTypes.first == sema.types.intType)
                for parameter in signature.parameterTypes.dropFirst() {
                    guard case let .typeParam(type) = sema.types.kind(of: parameter) else {
                        Issue.record("Wrapper must accept the nullable class parameter")
                        continue
                    }
                    #expect(type.symbol == typeParameter)
                    #expect(type.nullability == .nullable)
                }
                if name == "lazySet" {
                    #expect(signature.returnType == sema.types.unitType)
                } else if name == "getAndSet" {
                    guard case let .typeParam(result) = sema.types.kind(of: signature.returnType) else {
                        Issue.record("Swap must return the nullable class parameter")
                        continue
                    }
                    #expect(result.symbol == typeParameter)
                    #expect(result.nullability == .nullable)
                } else {
                    #expect(signature.returnType == sema.types.booleanType)
                }
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == member)
            let aliases = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let aliasCall = try #require(aliases.count == 1 ? aliases.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
            #expect(chosen != member)
            #expect(symbols.symbol(chosen)?.fqName == Array(fqName.dropLast()) + [interned])
            #expect(symbols.isSourceBackedSymbol(chosen))
        }

        for (name, alias, labels, callbackArity) in [
            ("getAndUpdate", "aliasGetUpdate", ["index", "transform"], 1),
            ("updateAndGet", "aliasUpdateGet", ["index", "transform"], 1),
            ("getAndAccumulate", "aliasGetAccumulate", ["index", "x", "accumulator"], 2),
            ("accumulateAndGet", "aliasAccumulateGet", ["index", "x", "accumulator"], 2),
        ] {
            let interned = ctx.interner.intern(name)
            let members = symbols.lookupAll(fqName: fqName + [interned])
                .filter { symbols.symbol($0)?.kind == .function }
            if !hasBundledSource {
                #expect(members.isEmpty)
                continue
            }
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(symbols.parentSymbol(for: member) == owner)
            #expect(symbols.isSourceBackedSymbol(member))
            #expect(!symbols.isSyntheticStubSymbol(member))
            #expect(symbols.externalLinkName(for: member) == nil)
            let signature = try #require(symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == [typeParameter])
            #expect(signature.parameterTypes.count == labels.count)
            #expect(signature.parameterTypes.first == sema.types.intType)
            #expect(signature.valueParameterSymbols.compactMap { symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            let callbackType = try #require(signature.parameterTypes.last)
            guard case let .functionType(callback) = sema.types.kind(of: callbackType) else {
                Issue.record("Expected a class-generic callback")
                continue
            }
            #expect(callback.params.count == callbackArity)
            for type in callback.params + [callback.returnType, signature.returnType]
                + Array(signature.parameterTypes.dropFirst().dropLast()) {
                guard case let .typeParam(generic) = sema.types.kind(of: type) else {
                    Issue.record("Expected nullable class type parameter")
                    continue
                }
                #expect(generic.symbol == typeParameter)
                #expect(generic.nullability == .nullable)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == member)
            let aliasCalls = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let aliasCall = try #require(aliasCalls.count == 1 ? aliasCalls.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
            // The compatibility extension remains published. An imported alias
            // may be normalized to its equivalent ordinary member by lowering.
            let extensions = symbols.lookupAll(fqName: Array(fqName.dropLast()) + [interned]).filter {
                guard let receiver = symbols.functionSignature(for: $0)?.receiverType,
                      case let .classType(receiverClass) = sema.types.kind(of: receiver)
                else { return false }
                return receiverClass.classSymbol == owner && symbols.isSourceBackedSymbol($0)
            }
            let extensionOwner = try #require(extensions.count == 1 ? extensions.first : nil)
            #expect(chosen == member || chosen == extensionOwner)
            #expect(symbols.isSourceBackedSymbol(chosen))
            #expect(!symbols.isSyntheticStubSymbol(chosen))
        }

        let module = try #require(ctx.kir)
        let ctorLink = try #require(symbols.externalLinkName(for: ctor))
        let makeBody = try findKIRFunctionBody(named: "make", in: module, interner: ctx.interner)
        let constructionCalls = makeBody.filter {
            guard case let .call(symbol, callee, args, _, canThrow, thrownResult, _, _) = $0,
                  (symbol.flatMap(symbols.externalLinkName(for:)) ?? ctx.interner.resolve(callee)) == ctorLink
            else { return false }
            #expect(args.count == 1)
            #expect(!canThrow)
            #expect(thrownResult == nil)
            return true
        }
        #expect(constructionCalls.count == 1)
        let body: [KIRInstruction]
        if hasBundledSource {
            let check = try #require(symbols.lookupAll(fqName: fqName + [ctx.interner.intern("checkIndex")]).first {
                symbols.symbol($0)?.kind == .function
            })
            let functions = findAllKIRFunctions(in: module)
            var checkedBodies: [KIRInstruction] = []
            for (member, raw) in checkedMembers {
                let function = try #require(functions.first { $0.symbol == member })
                let rawLink = try #require(symbols.externalLinkName(for: raw))
                let checkPosition = try #require(function.body.firstIndex {
                    guard case let .call(callee, _, _, _, canThrow, _, _, _) = $0 else { return false }
                    return callee == check && canThrow
                })
                let rawPosition = try #require(function.body.firstIndex {
                    guard case let .call(symbol, callee, _, _, _, _, _, _) = $0 else { return false }
                    return (symbol.flatMap(symbols.externalLinkName(for:)) ?? ctx.interner.resolve(callee)) == rawLink
                })
                #expect(checkPosition < rawPosition)
                checkedBodies.append(contentsOf: function.body)
            }
            for (member, targetName) in delegateMembers {
                let target = try #require(symbols.lookupAll(fqName: fqName + [ctx.interner.intern(targetName)]).first {
                    symbols.symbol($0)?.kind == .function
                })
                let function = try #require(functions.first { $0.symbol == member })
                #expect(function.body.contains {
                    guard case let .call(callee, _, _, _, canThrow, _, _, _) = $0 else { return false }
                    return callee == target && canThrow
                })
            }
            body = checkedBodies
        } else {
            body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        }
        var seen: Set<String> = []
        for instruction in body {
            guard case let .call(symbol, callee, args, _, canThrow, thrownResult, _, _) = instruction else { continue }
            let link = symbol.flatMap(symbols.externalLinkName(for:)) ?? ctx.interner.resolve(callee)
            guard let arity = physicalArities[link] else { continue }
            seen.insert(link)
            #expect(args.count == arity)
            #expect(!canThrow)
            #expect(thrownResult == nil)
        }
        #expect(seen == Set(physicalArities.keys))
    }
}
