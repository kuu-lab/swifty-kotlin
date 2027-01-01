#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct AtomicBooleanSourceMigrationTests {
    @Test
    func testCanonicalAtomicBooleanOperationsUseMembersWithExplicitAliases() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicBoolean
        import kotlin.concurrent.atomics.load as legacyLoad
        import kotlin.concurrent.atomics.exchange as legacyExchange
        import kotlin.concurrent.atomics.compareAndExchange as legacyCompareAndExchange
        import kotlin.concurrent.atomics.compareAndSet as legacyCompareAndSet
        import kotlin.concurrent.atomics.store as legacyStore

        fun read(flag: AtomicBoolean): Boolean = flag.load()
        fun legacyRead(flag: AtomicBoolean): Boolean = flag.legacyLoad()
        fun swap(flag: AtomicBoolean): Boolean = flag.exchange(newValue = false)
        fun legacySwap(flag: AtomicBoolean): Boolean = flag.legacyExchange(newValue = false)
        fun cas(flag: AtomicBoolean): Boolean = flag.compareAndExchange(newValue = true, expectedValue = false)
        fun legacyCas(flag: AtomicBoolean): Boolean = flag.legacyCompareAndExchange(false, true)
        fun set(flag: AtomicBoolean): Boolean = flag.compareAndSet(newValue = true, expectedValue = false)
        fun legacySet(flag: AtomicBoolean): Boolean = flag.legacyCompareAndSet(false, true)
        fun save(flag: AtomicBoolean) { flag.store(newValue = true) }
        fun legacySave(flag: AtomicBoolean) { flag.legacyStore(value = true) }
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let atomicBoolean = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicBoolean")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let calleeName = ctx.interner.intern(name)
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      callee == calleeName
                else { return nil }
                return expr
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        for (memberName, aliasName) in [
            ("load", "legacyLoad"),
            ("exchange", "legacyExchange"),
            ("compareAndExchange", "legacyCompareAndExchange"),
            ("compareAndSet", "legacyCompareAndSet"),
        ] {
            let member = try chosenCallee(memberName)
            #expect(sema.symbols.parentSymbol(for: member) == atomicBoolean)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.booleanType)

            let alias = try chosenCallee(aliasName)
            #expect(alias != member)
            #expect(sema.symbols.symbol(alias)?.fqName == package + [ctx.interner.intern(memberName)])
        }

        let store = try chosenCallee("store")
        #expect(sema.symbols.parentSymbol(for: store) == atomicBoolean)
        #expect(sema.symbols.isSourceBackedSymbol(store))
        #expect(sema.symbols.functionSignature(for: store)?.returnType == sema.types.unitType)

        let legacyStore = try chosenCallee("legacyStore")
        #expect(legacyStore != store)
        #expect(sema.symbols.symbol(legacyStore)?.fqName == package + [ctx.interner.intern("store")])
    }
}

@Suite(.serialized)
struct AtomicIntSourceMigrationTests {

    @Test(arguments: [false, true])
    func legacyScalarCoreMembersUseOrdinarySourceWhenAvailable(hasBundledSource: Bool) throws {
        let path = "legacy-scalar-core.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong

            fun probeInt(flag: AtomicInt): Int {
                flag.store(value = 1)
                flag.exchange(new = 2)
                flag.set(value = 3)
                flag.getAndSet(newValue = 4)
                return flag.get() + flag.load()
            }

            fun probeLong(flag: AtomicLong): Long {
                flag.store(value = 1L)
                flag.exchange(new = 2L)
                flag.set(value = 3L)
                flag.getAndSet(newValue = 4L)
                return flag.get() + flag.load()
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for name in ["AtomicInt", "AtomicLong"] {
                let source = try Data(contentsOf: root.appendingPathComponent(
                    "Sources/CompilerCore/Stdlib/kotlin/concurrent/\(name)/\(name).kt"
                ))
                _ = ctx.sourceManager.addFile(path: "\(name)-legacy-bundled.kt", contents: source, origin: .bundledStdlib)
            }
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for (nominal, function, primitive, prefix) in [
            ("AtomicInt", "probeInt", sema.types.intType, "__kk_atomic_int"),
            ("AtomicLong", "probeLong", sema.types.longType, "__kk_atomic_long"),
        ] {
            let fqName = ["kotlin", "concurrent", nominal].map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            for name in ["load", "store", "exchange", "get", "set", "getAndSet"] {
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                    sema.symbols.symbol($0)?.kind == .function
                }
                let member = try #require(members.count == 1 ? members.first : nil, "\(nominal).\(name)")
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.returnType == (name == "store" || name == "set" ? sema.types.unitType : primitive))
                let bindings = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                    .compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
                #expect(bindings.contains(member))
            }
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(callees.contains(prefix + "_load"))
            #expect(callees.contains(prefix + "_exchange"))
            if !hasBundledSource {
                #expect(callees.contains(prefix + "_store"))
            }
        }
    }

    @Test
    func testCanonicalAtomicIntOperationsUseMembersWithoutExtensionImports() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicInt
        import kotlin.concurrent.atomics.load as legacyLoad
        import kotlin.concurrent.atomics.store as legacyStore
        import kotlin.concurrent.atomics.exchange as legacyExchange
        import kotlin.concurrent.atomics.compareAndExchange as legacyCompareAndExchange
        import kotlin.concurrent.atomics.fetchAndAdd as legacyFetchAndAdd
        import kotlin.concurrent.atomics.addAndFetch as legacyAddAndFetch
        import kotlin.concurrent.atomics.toString as legacyToString

        fun useAtomic(value: AtomicInt) {
            val read: Int = value.load()
            val stored: Unit = value.store(newValue = 24)
            val previous: Int = value.exchange(newValue = 7)
            val swapped: Boolean = value.compareAndSet(newValue = 11, expectedValue = 7)
            val observed: Int = value.compareAndExchange(newValue = 99, expectedValue = 11)
            val fetched: Int = value.fetchAndAdd(delta = 4)
            val added: Int = value.addAndFetch(delta = -3)
            value.legacyLoad()
            value.legacyStore(newValue = 1)
            value.legacyExchange(2)
            value.legacyCompareAndExchange(2, 3)
            value.legacyFetchAndAdd(4)
            value.legacyAddAndFetch(-3)
            val rendered: String = value.toString()
            val legacyRendered: String = value.legacyToString()
        }
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let atomicInt = try #require(sema.symbols.lookupAll(
            fqName: ["kotlin", "concurrent", "atomics", "AtomicInt"].map(ctx.interner.intern)
        ).first { sema.symbols.symbol($0)?.kind == .class })
        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      callee == ctx.interner.intern(name)
                else { return nil }
                return expr
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        for name in ["load", "store", "exchange", "compareAndSet", "compareAndExchange", "fetchAndAdd", "addAndFetch", "toString"] {
            let member = try chosenCallee(name)
            #expect(sema.symbols.parentSymbol(for: member) == atomicInt, "Expected nominal member for \(name)")
            #expect(sema.symbols.isSourceBackedSymbol(member))
        }
        for (alias, name) in [
            ("legacyLoad", "load"), ("legacyStore", "store"), ("legacyExchange", "exchange"),
            ("legacyCompareAndExchange", "compareAndExchange"),
            ("legacyFetchAndAdd", "fetchAndAdd"), ("legacyAddAndFetch", "addAndFetch"),
            ("legacyToString", "toString"),
        ] {
            let extensionSymbol = try chosenCallee(alias)
            let member = try chosenCallee(name)
            #expect(extensionSymbol != member)
            #expect(sema.symbols.symbol(extensionSymbol)?.fqName ==
                ["kotlin", "concurrent", "atomics", name].map(ctx.interner.intern))
        }
    }

    @Test(arguments: [false, true])
    func legacyScalarArithmeticPrimitivesUseOrdinarySourceWhenAvailable(hasBundledSource: Bool) throws {
        let path = "legacy-atomic-arithmetic.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            fun arithmeticInt(a: AtomicInt, delta: Int): Int =
                a.addAndFetch(delta = delta) + a.incrementAndFetch() + a.decrementAndFetch()
            fun arithmeticLong(a: AtomicLong, delta: Long): Long =
                a.addAndFetch(delta = delta) + a.incrementAndFetch() + a.decrementAndFetch()
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for name in ["AtomicInt", "AtomicLong"] {
                let source = try Data(contentsOf: root.appendingPathComponent(
                    "Sources/CompilerCore/Stdlib/kotlin/concurrent/\(name)/\(name).kt"
                ))
                _ = ctx.sourceManager.addFile(path: "\(name)-arithmetic-bundled.kt", contents: source, origin: .bundledStdlib)
            }
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for (nominal, function, primitive, prefix) in [
            ("AtomicInt", "arithmeticInt", sema.types.intType, "__kk_atomic_int"),
            ("AtomicLong", "arithmeticLong", sema.types.longType, "__kk_atomic_long"),
        ] {
            let fqName = ["kotlin", "concurrent", nominal].map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            for name in ["addAndFetch", "incrementAndFetch", "decrementAndFetch"] {
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                    sema.symbols.symbol($0)?.kind == .function
                }
                let member = try #require(members.count == 1 ? members.first : nil, "\(nominal).\(name)")
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
                let link = prefix + "_" + name
                #expect(sema.symbols.externalLinkName(for: member) == link)
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.returnType == primitive)
                if name == "addAndFetch" {
                    #expect(signature.parameterTypes == [primitive])
                    let parameter = try #require(signature.valueParameterSymbols.first)
                    #expect(sema.symbols.symbol(parameter)?.name == ctx.interner.intern("delta"))
                } else {
                    #expect(signature.parameterTypes.isEmpty)
                }
                let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                    .compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
                #expect(calls.contains(member))
                let wireCalls = body.filter { instruction in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(callee) == link
                        && args.count == (name == "addAndFetch" ? 2 : 1)
                        && !canThrow
                }
                #expect(wireCalls.count == 1)
            }
        }
    }

    @Test
    func testAtomicIntConstructorIsSourceBackedAtCanonicalPackage() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

        import kotlin.concurrent.atomics.AtomicInt

        fun makeCounter(): AtomicInt = AtomicInt(1)
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Expected AtomicInt constructor source to type-check, got: \(errors.map { $0.code + ": " + $0.message })"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "atomics", "AtomicInt"].map(interner.intern)
        let canonicalSymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))
        let expectedReturn = sema.types.make(.classType(ClassType(
            classSymbol: canonicalSymbol,
            args: [],
            nullability: .nonNull
        )))

        let factory = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: symbolID)
            else {
                return false
            }
            return signature.receiverType == nil
                && signature.parameterTypes == [sema.types.intType]
                && signature.returnType == expectedReturn
        })

        let symbol = try #require(sema.symbols.symbol(factory))
        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(factory))
        let sourceFileID = try #require(sema.symbols.sourceFileID(for: factory))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/atomics/AtomicInt/Stdlib.kt")

        let annotations = sema.symbols.annotations(for: factory)
        #expect(
            annotations.contains { $0.annotationFQName == "kotlin.concurrent.atomics.ExperimentalAtomicApi" },
            "Expected ExperimentalAtomicApi annotation, got: \(annotations.map(\.annotationFQName))"
        )
        #expect(annotations.contains {
            $0.annotationFQName == "kotlin.SinceKotlin"
                && $0.arguments.contains(where: { $0.contains("2.1") })
        })

        let ast = try #require(ctx.ast)
        let call = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .call(callee, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicInt"
            else {
                return nil
            }
            return exprID
        }.first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee == factory)
    }
    @Test(arguments: [false, true])
    func legacyNumericCompareAndSetUsesOrdinaryMembersWhenBundled(hasBundledSource: Bool) throws {
        let path = "legacy-numeric-atomic-cas.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let source = if hasBundledSource {
            """
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            import kotlin.concurrent.compareAndSet as aliasSet
            fun intCas(a: AtomicInt, before: Int, after: Int): Boolean =
                a.compareAndSet(expectedValue = before, newValue = after)
            fun longCas(a: AtomicLong, before: Long, after: Long): Boolean =
                a.compareAndSet(expectedValue = before, newValue = after)
            fun intAlias(a: AtomicInt, before: Int, after: Int): Boolean =
                a.aliasSet(expectedValue = before, newValue = after)
            fun longAlias(a: AtomicLong, before: Long, after: Long): Boolean =
                a.aliasSet(expectedValue = before, newValue = after)
            """
        } else {
            """
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            fun intCas(a: AtomicInt, before: Int, after: Int): Boolean =
                a.compareAndSet(expect = before, update = after)
            fun longCas(a: AtomicLong, before: Long, after: Long): Boolean =
                a.compareAndSet(expect = before, update = after)
            """
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in [
                "AtomicInt/AtomicInt.kt",
                "AtomicLong/AtomicLong.kt",
                "AtomicMigration.kt",
            ] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent"].map(ctx.interner.intern)
        var expectedMembers: Set<SymbolID> = []
        for (name, type) in [("AtomicInt", sema.types.intType), ("AtomicLong", sema.types.longType)] {
            let fqName = package + [ctx.interner.intern(name)]
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("compareAndSet")])
                .filter { sema.symbols.symbol($0)?.kind == .function }
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
            #expect(sema.symbols.isSyntheticStubSymbol(member) == !hasBundledSource)
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.parameterTypes == [type, type])
            #expect(signature.returnType == sema.types.booleanType)
            let labels = hasBundledSource ? ["expectedValue", "newValue"] : ["expect", "update"]
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            expectedMembers.insert(member)
        }
        let calls = memberCallExprIDs(named: "compareAndSet", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2)
        #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == expectedMembers)
        if hasBundledSource {
            let aliases = memberCallExprIDs(named: "aliasSet", in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(aliases.count == 2)
            var chosenAliases: Set<SymbolID> = []
            for call in aliases {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(!expectedMembers.contains(chosen))
                #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern("compareAndSet")])
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
                chosenAliases.insert(chosen)
            }
            #expect(chosenAliases.count == 2)
        }
    }

    @Test
    func testConstructorIsSourceBackedAndKeepsTheRuntimeLink() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        import kotlin.concurrent.AtomicInt

        fun fromValue(value: Int): AtomicInt = AtomicInt(value)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected AtomicInt constructor source to type-check, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "AtomicInt"].map(interner.intern)
        let classSymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))
        let atomicIntType = sema.types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [],
            nullability: .nonNull
        )))

        let factory = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.receiverType == nil
                && signature.parameterTypes == [sema.types.intType]
                && signature.returnType == atomicIntType
        })
        let factoryInfo = try #require(sema.symbols.symbol(factory))
        #expect(factoryInfo.visibility == .public)
        #expect(!factoryInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(factory))

        let sourceFileID = try #require(sema.symbols.sourceFileID(for: factory))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/AtomicInt/Stdlib.kt")

        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicInt"
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 1)

        let chosenCallee = try #require(calls.first.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        #expect(chosenCallee == factory)
        #expect(sema.symbols.isSourceBackedSymbol(chosenCallee))
        #expect(calls.allSatisfy { sema.bindings.stdlibSpecialCallKind(for: $0) == nil })
    }

    @Test(arguments: [false, true])
    func legacyNumericAtomicUpdatesUseSourceMembers(hasBundledSource: Bool) throws {
        let path = "legacy-numeric-atomic-updates.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliases = hasBundledSource ? """
            import kotlin.concurrent.getAndUpdate as aliasGet
            import kotlin.concurrent.updateAndGet as aliasUpdate
            import kotlin.concurrent.fetchAndUpdate as aliasFetch
            fun intAliases(a: AtomicInt): Int {
                a.aliasGet { it + 1 }
                a.aliasUpdate { it + 1 }
                return a.aliasFetch { it + 1 }
            }
            fun longAliases(a: AtomicLong): Long {
                a.aliasGet { it + 1L }
                a.aliasUpdate { it + 1L }
                return a.aliasFetch { it + 1L }
            }
            """ : ""
        let source = """
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            \(aliases)
            fun intOps(a: AtomicInt): Int {
                a.getAndUpdate { it + 1 }
                a.updateAndGet { it + 1 }
                return a.fetchAndUpdate { it + 1 }
            }
            fun longOps(a: AtomicLong): Long {
                a.getAndUpdate { it + 1L }
                a.updateAndGet { it + 1L }
                return a.fetchAndUpdate { it + 1L }
            }
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in [
                "AtomicInt/AtomicInt.kt",
                "AtomicLong/AtomicLong.kt",
                "AtomicMigration.kt",
            ] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let package = ["kotlin", "concurrent"].map(ctx.interner.intern)
        if !hasBundledSource {
            #expect(ctx.diagnostics.hasError)
            for className in ["AtomicInt", "AtomicLong"] {
                for name in ["getAndUpdate", "updateAndGet", "fetchAndUpdate"] {
                    #expect(sema.symbols.lookupAll(
                        fqName: package + [className, name].map(ctx.interner.intern)
                    ).isEmpty)
                }
            }
            return
        }

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        for (name, alias) in [
            ("getAndUpdate", "aliasGet"),
            ("updateAndGet", "aliasUpdate"),
            ("fetchAndUpdate", "aliasFetch"),
        ] {
            var expectedMembers: Set<SymbolID> = []
            for (className, type) in [("AtomicInt", sema.types.intType), ("AtomicLong", sema.types.longType)] {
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
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["transform"])
                let parameter = try #require(signature.parameterTypes.count == 1 ? signature.parameterTypes.first : nil)
                guard case let .functionType(transform) = sema.types.kind(of: parameter) else {
                    Issue.record("Expected an ordinary typed update callback")
                    continue
                }
                #expect(transform.params == [type])
                #expect(transform.returnType == type)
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
}

@Suite(.serialized)
struct AtomicLongSourceMigrationTests {

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func javaNumericAtomicsUseOrdinaryMembersAndExplicitAliases(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import java.util.concurrent.atomic.AtomicInteger
            import java.util.concurrent.atomic.AtomicLong
            import java.util.concurrent.atomic.lazySet as aliasLazy
            import java.util.concurrent.atomic.weakCompareAndSet as aliasWeak
            import java.util.concurrent.atomic.getAndAccumulate as aliasAccumulate
            import java.util.concurrent.atomic.updateAndGet as aliasLongUpdate
            import kotlin.concurrent.getAndUpdate as aliasIntUpdate
            import kotlin.concurrent.fetchAndUpdate as aliasFetch
            fun integer(a: AtomicInteger) {
                a.lazySet(newValue = 1)
                a.weakCompareAndSet(expect = 1, update = 2)
                a.getAndUpdate(transform = { it + 1 })
                a.updateAndGet(transform = { it + 1 })
                a.getAndAccumulate(x = 1, accumulator = { x, y -> x + y })
                a.accumulateAndGet(x = 1, accumulator = { x, y -> x + y })
                a.fetchAndUpdate(transform = { it + 1 })
                a.aliasLazy(2)
                a.aliasWeak(2, 3)
                a.aliasAccumulate(1) { x, y -> x + y }
                a.aliasIntUpdate { it + 1 }
                a.aliasFetch { it + 1 }
            }
            fun long(a: AtomicLong) {
                a.lazySet(newValue = 1L)
                a.weakCompareAndSet(expect = 1L, update = 2L)
                a.getAndUpdate(transform = { it + 1L })
                a.updateAndGet(transform = { it + 1L })
                a.getAndAccumulate(x = 1L, accumulator = { x, y -> x + y })
                a.accumulateAndGet(x = 1L, accumulator = { x, y -> x + y })
                a.aliasLazy(2L)
                a.aliasWeak(2L, 3L)
                a.aliasAccumulate(1L) { x, y -> x + y }
                a.aliasLongUpdate { it + 1L }
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let javaPackage = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let kotlinPackage = ["kotlin", "concurrent"].map(ctx.interner.intern)
        let owners = try Set(["AtomicInteger", "AtomicLong"].map {
            try #require(sema.symbols.lookupNominal(fqName: javaPackage + [ctx.interner.intern($0)]))
        })
        let names = KnownCompilerNames(interner: ctx.interner)
        for className in ["AtomicInteger", "AtomicLong"] {
            let fqName = javaPackage + [ctx.interner.intern(className)]
            #expect(names.atomicScalarFactoryFQNames.contains(fqName))
            #expect(!names.atomicMigrationReceiverFQNames.contains(fqName))
        }
        for name in ["lazySet", "weakCompareAndSet", "getAndUpdate", "updateAndGet",
                     "getAndAccumulate", "accumulateAndGet", "fetchAndUpdate"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == (name == "fetchAndUpdate" ? 1 : 2))
            for call in calls {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let owner = try #require(sema.symbols.parentSymbol(for: chosen))
                #expect(owners.contains(owner))
                #expect(mode.matchesOrigin(of: chosen, in: ctx))
            }
        }
        for (alias, name, package, count) in [
            ("aliasLazy", "lazySet", javaPackage, 2),
            ("aliasWeak", "weakCompareAndSet", javaPackage, 2),
            ("aliasAccumulate", "getAndAccumulate", javaPackage, 2),
            ("aliasLongUpdate", "updateAndGet", javaPackage, 1),
            ("aliasIntUpdate", "getAndUpdate", kotlinPackage, 1),
            ("aliasFetch", "fetchAndUpdate", kotlinPackage, 1),
        ] {
            let calls = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == count)
            for call in calls {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
                #expect(mode.matchesOrigin(of: chosen, in: ctx))
            }
        }
    }

    @Test(arguments: [false, true])
    func javaLongNativeCompatibilityUsesOrdinaryCoreMembers(hasBundledSource: Bool) throws {
        let path = "java-atomic-long-native.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import java.util.concurrent.atomic.AtomicLong
            fun probe(): Long {
                val a = AtomicLong(size = 4294967296L)
                a.load()
                a.store(value = 1L)
                a.exchange(new = 2L)
                a.get()
                a.set(value = 3L)
                a.getAndSet(newValue = 4L)
                a.compareAndSet(expect = 4L, update = 5L)
                a.compareAndExchange(expect = 5L, update = 6L)
                a.fetchAndAdd(delta = 1L)
                a.getAndAdd(delta = 2L)
                a.addAndFetch(delta = 3L)
                a.addAndGet(delta = 4L)
                a.fetchAndIncrement()
                a.getAndIncrement()
                a.fetchAndDecrement()
                a.getAndDecrement()
                a.incrementAndFetch()
                a.incrementAndGet()
                a.decrementAndFetch()
                a.decrementAndGet()
                a.value = 4294967297L
                return a.value
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            let source = try Data(contentsOf: root.appendingPathComponent(
                "Sources/CompilerCore/Stdlib/java/util/concurrent/atomic/AtomicLong.kt"
            ))
            _ = ctx.sourceManager.addFile(path: "java-atomic-long-native-bundled.kt", contents: source, origin: .bundledStdlib)
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fqName = ["java", "util", "concurrent", "atomic", "AtomicLong"].map(ctx.interner.intern)
        let owners = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .class }
        try #require(owners.count == 1)
        let owner = try #require(owners.first)
        #expect(sema.symbols.lookupNominal(fqName: fqName) == owner)
        if hasBundledSource {
            // A claimed bundled nominal shell can retain a nil declSite.
            // Require the authored declaration to own this exact selected symbol.
            let file = try #require(ast.sortedFiles.first {
                ctx.sourceManager.path(of: $0.fileID) == "java-atomic-long-native-bundled.kt"
            })
            #expect(ctx.sourceManager.origin(of: file.fileID) == .bundledStdlib)
            let declaration = try #require(file.topLevelDecls.first { id in
                guard case let .classDecl(info) = ast.arena.decl(id) else { return false }
                return ctx.interner.resolve(info.name) == "AtomicLong"
            })
            #expect(sema.bindings.declSymbols[declaration] == owner)
            #expect(sema.symbols.sourceFileID(for: owner) == file.fileID)
            #expect(sema.symbols.symbol(owner)?.flags.contains(.synthetic) == false)
        } else {
            #expect(!sema.symbols.isSourceBackedSymbol(owner))
            #expect(sema.symbols.sourceFileID(for: owner) == nil)
            #expect(sema.symbols.symbol(owner)?.flags.contains(.synthetic) == true)
        }
        let long = sema.types.longType
        let unit = sema.types.unitType
        let expected: [(String, [String], TypeID)] = [
            ("load", [], long), ("store", ["value"], unit),
            ("exchange", ["new"], long), ("get", [], long),
            ("set", ["value"], unit), ("getAndSet", ["newValue"], long),
            ("compareAndSet", ["expect", "update"], sema.types.booleanType),
            ("compareAndExchange", ["expect", "update"], long),
            ("fetchAndAdd", ["delta"], long), ("getAndAdd", ["delta"], long),
            ("addAndFetch", ["delta"], long), ("addAndGet", ["delta"], long),
            ("fetchAndIncrement", [], long), ("getAndIncrement", [], long),
            ("fetchAndDecrement", [], long), ("getAndDecrement", [], long),
            ("incrementAndFetch", [], long), ("incrementAndGet", [], long),
            ("decrementAndFetch", [], long), ("decrementAndGet", [], long),
        ]
        for (name, labels, resultType) in expected {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                sema.symbols.symbol($0)?.kind == .function
            }
            let member = try #require(members.count == 1 ? members.first : nil, "\(name)")
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.returnType == resultType)
            #expect(signature.parameterTypes == Array(repeating: long, count: labels.count))
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
        }
        let properties = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("value")]).filter {
            sema.symbols.symbol($0)?.kind == .property
        }
        let property = try #require(properties.count == 1 ? properties.first : nil)
        #expect(sema.symbols.isSourceBackedSymbol(property) == hasBundledSource)
        #expect(sema.symbols.symbol(property)?.flags.contains(.synthetic) == !hasBundledSource)
        #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
        #expect(sema.symbols.parentSymbol(for: property) == owner)
        #expect(sema.symbols.propertyType(for: property) == long)
        #expect(sema.bindings.identifierSymbols.contains { expression, symbol in
            symbol == property && isUserSourceExpr(expression, in: ctx)
        })
        if hasBundledSource {
            #expect(sema.symbols.externalLinkName(for: property) == nil)
        }
    }

    @Test
    func testCanonicalAtomicLongOperationsUseMembersWithExplicitAliases() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicLong
        import kotlin.concurrent.atomics.load as legacyLoad
        import kotlin.concurrent.atomics.exchange as legacyExchange
        import kotlin.concurrent.atomics.compareAndExchange as legacyCompareAndExchange
        import kotlin.concurrent.atomics.fetchAndAdd as legacyFetchAndAdd
        import kotlin.concurrent.atomics.addAndFetch as legacyAddAndFetch
        import kotlin.concurrent.atomics.store as legacyStore

        fun read(flag: AtomicLong): Long = flag.load()
        fun legacyRead(flag: AtomicLong): Long = flag.legacyLoad()
        fun swap(flag: AtomicLong): Long = flag.exchange(newValue = 6L)
        fun legacySwap(flag: AtomicLong): Long = flag.legacyExchange(newValue = 6L)
        fun cas(flag: AtomicLong): Long = flag.compareAndExchange(newValue = 6L, expectedValue = 0L)
        fun legacyCas(flag: AtomicLong): Long = flag.legacyCompareAndExchange(0L, 6L)
        fun fetch(flag: AtomicLong): Long = flag.fetchAndAdd(delta = 4L)
        fun legacyFetch(flag: AtomicLong): Long = flag.legacyFetchAndAdd(delta = 4L)
        fun add(flag: AtomicLong): Long = flag.addAndFetch(delta = -3L)
        fun legacyAdd(flag: AtomicLong): Long = flag.legacyAddAndFetch(delta = -3L)
        fun set(flag: AtomicLong): Boolean = flag.compareAndSet(newValue = 6L, expectedValue = 0L)
        fun save(flag: AtomicLong) { flag.store(newValue = 11L) }
        fun legacySave(flag: AtomicLong) { flag.legacyStore(value = 11L) }
        """, includeStdlib: true)

        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let atomicLong = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicLong")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let calleeName = ctx.interner.intern(name)
            let call = ast.arena.exprs.indices.lazy.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      callee == calleeName
                else { return nil }
                return expr
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        for (memberName, aliasName) in [
            ("load", "legacyLoad"), ("exchange", "legacyExchange"),
            ("compareAndExchange", "legacyCompareAndExchange"),
            ("fetchAndAdd", "legacyFetchAndAdd"), ("addAndFetch", "legacyAddAndFetch"),
        ] {
            let member = try chosenCallee(memberName)
            #expect(sema.symbols.parentSymbol(for: member) == atomicLong)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.functionSignature(for: member)?.returnType == sema.types.longType)

            let alias = try chosenCallee(aliasName)
            #expect(alias != member)
            #expect(sema.symbols.symbol(alias)?.fqName == package + [ctx.interner.intern(memberName)])
        }

        let compareAndSet = try chosenCallee("compareAndSet")
        #expect(sema.symbols.parentSymbol(for: compareAndSet) == atomicLong)
        #expect(sema.symbols.isSourceBackedSymbol(compareAndSet))
        #expect(sema.symbols.functionSignature(for: compareAndSet)?.returnType == sema.types.booleanType)

        let store = try chosenCallee("store")
        #expect(sema.symbols.parentSymbol(for: store) == atomicLong)
        #expect(sema.symbols.isSourceBackedSymbol(store))
        #expect(sema.symbols.functionSignature(for: store)?.returnType == sema.types.unitType)

        let legacyStore = try chosenCallee("legacyStore")
        #expect(store != legacyStore)
        #expect(sema.symbols.symbol(legacyStore)?.fqName == package + [ctx.interner.intern("store")])
    }

    @Test(arguments: [false, true])
    func legacyNumericNewValueOperationsUseOrdinaryMembersWhenBundled(hasBundledSource: Bool) throws {
        let path = "legacy-numeric-atomic-new-value.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliasSource = hasBundledSource ? """
            import kotlin.concurrent.addAndGet as aliasAdd
            import kotlin.concurrent.incrementAndGet as aliasIncrement
            import kotlin.concurrent.decrementAndGet as aliasDecrement
            fun intAliases(a: AtomicInt): Int {
                a.aliasAdd(delta = 1)
                a.aliasIncrement()
                return a.aliasDecrement()
            }
            fun longAliases(a: AtomicLong): Long {
                a.aliasAdd(delta = 1L)
                a.aliasIncrement()
                return a.aliasDecrement()
            }
            """ : ""
        let source = """
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            \(aliasSource)
            fun intNewValue(a: AtomicInt): Int {
                a.addAndGet(delta = 1)
                a.incrementAndGet()
                return a.decrementAndGet()
            }
            fun longNewValue(a: AtomicLong): Long {
                a.addAndGet(delta = 1L)
                a.incrementAndGet()
                return a.decrementAndGet()
            }
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in [
                "AtomicInt/AtomicInt.kt",
                "AtomicLong/AtomicLong.kt",
                "AtomicMigration.kt",
            ] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent"].map(ctx.interner.intern)
        for (name, alias, labels) in [
            ("addAndGet", "aliasAdd", ["delta"]),
            ("incrementAndGet", "aliasIncrement", []),
            ("decrementAndGet", "aliasDecrement", []),
        ] {
            var expectedMembers: Set<SymbolID> = []
            for (className, type) in [("AtomicInt", sema.types.intType), ("AtomicLong", sema.types.longType)] {
                let fqName = package + [ctx.interner.intern(className)]
                let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                    .filter { sema.symbols.symbol($0)?.kind == .function }
                let member = try #require(members.count == 1 ? members.first : nil)
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
                #expect(sema.symbols.isSyntheticStubSymbol(member) == !hasBundledSource)
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.parameterTypes == Array(repeating: type, count: labels.count))
                #expect(signature.returnType == type)
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
                expectedMembers.insert(member)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == expectedMembers)
            if hasBundledSource {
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
    }

    @Test
    func testConstructorIsSourceBackedAndKeepsTheRuntimeLink() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        import kotlin.concurrent.AtomicLong

        fun fromValue(value: Long): AtomicLong = AtomicLong(value)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected AtomicLong constructor source to type-check, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "AtomicLong"].map(interner.intern)
        let classSymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))
        let atomicLongType = sema.types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [],
            nullability: .nonNull
        )))

        let factory = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.receiverType == nil
                && signature.parameterTypes == [sema.types.longType]
                && signature.returnType == atomicLongType
        })
        let factoryInfo = try #require(sema.symbols.symbol(factory))
        #expect(factoryInfo.visibility == .public)
        #expect(!factoryInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(factory))

        let sourceFileID = try #require(sema.symbols.sourceFileID(for: factory))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/AtomicLong/Stdlib.kt")

        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicLong"
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 1)

        let chosenCallee = try #require(calls.first.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        #expect(chosenCallee == factory)
        #expect(sema.symbols.isSourceBackedSymbol(chosenCallee))
        #expect(calls.allSatisfy { sema.bindings.stdlibSpecialCallKind(for: $0) == nil })
    }

    @Test(arguments: [false, true])
    func legacyNumericFetchOperationsUseOrdinaryMembersWhenBundled(hasBundledSource: Bool) throws {
        let path = "legacy-numeric-atomic-fetch.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliasSource = hasBundledSource ? """
            import kotlin.concurrent.fetchAndAdd as aliasAdd
            import kotlin.concurrent.fetchAndIncrement as aliasIncrement
            import kotlin.concurrent.fetchAndDecrement as aliasDecrement
            fun intAliases(a: AtomicInt): Int {
                a.aliasAdd(delta = 1)
                a.aliasIncrement()
                return a.aliasDecrement()
            }
            fun longAliases(a: AtomicLong): Long {
                a.aliasAdd(delta = 1L)
                a.aliasIncrement()
                return a.aliasDecrement()
            }
            """ : ""
        let source = """
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            \(aliasSource)
            fun intFetch(a: AtomicInt): Int {
                a.fetchAndAdd(delta = 1)
                a.fetchAndIncrement()
                return a.fetchAndDecrement()
            }
            fun longFetch(a: AtomicLong): Long {
                a.fetchAndAdd(delta = 1L)
                a.fetchAndIncrement()
                return a.fetchAndDecrement()
            }
            """
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in [
                "AtomicInt/AtomicInt.kt",
                "AtomicLong/AtomicLong.kt",
                "AtomicMigration.kt",
            ] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent"].map(ctx.interner.intern)
        for (name, alias, labels) in [
            ("fetchAndAdd", "aliasAdd", ["delta"]),
            ("fetchAndIncrement", "aliasIncrement", []),
            ("fetchAndDecrement", "aliasDecrement", []),
        ] {
            var expectedMembers: Set<SymbolID> = []
            for (className, type) in [("AtomicInt", sema.types.intType), ("AtomicLong", sema.types.longType)] {
                let fqName = package + [ctx.interner.intern(className)]
                let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
                let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)])
                    .filter { sema.symbols.symbol($0)?.kind == .function }
                let member = try #require(members.count == 1 ? members.first : nil)
                #expect(sema.symbols.parentSymbol(for: member) == owner)
                #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
                #expect(sema.symbols.isSyntheticStubSymbol(member) == !hasBundledSource)
                let signature = try #require(sema.symbols.functionSignature(for: member))
                #expect(signature.parameterTypes == Array(repeating: type, count: labels.count))
                #expect(signature.returnType == type)
                #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == labels)
                expectedMembers.insert(member)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(Set(calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }) == expectedMembers)
            if hasBundledSource {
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
    }

    @Test
    func testAtomicLongConstructorIsSourceBackedAtCanonicalPackage() throws {
        let ctx = try semaContext(from: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

        import kotlin.concurrent.atomics.AtomicLong

        fun makeCounter(): AtomicLong = AtomicLong(1L)
        """, includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected AtomicLong constructor source to type-check, got: \(ctx.diagnostics.diagnostics)"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "atomics", "AtomicLong"].map(interner.intern)
        let underlyingSymbol = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            sema.symbols.symbol(candidate)?.kind == .class
        })
        let expectedReturn = sema.types.make(.classType(ClassType(
            classSymbol: underlyingSymbol,
            args: [],
            nullability: .nonNull
        )))

        let factory = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { candidate in
            guard let symbol = sema.symbols.symbol(candidate),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: candidate)
            else {
                return false
            }
            return signature.receiverType == nil
                && signature.parameterTypes == [sema.types.longType]
                && signature.returnType == expectedReturn
        })

        let factoryInfo = try #require(sema.symbols.symbol(factory))
        #expect(factoryInfo.visibility == .public)
        #expect(!factoryInfo.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(factory))
        let sourceFileID = try #require(sema.symbols.sourceFileID(for: factory))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/atomics/AtomicLong/Stdlib.kt")

        let annotations = sema.symbols.annotations(for: factory)
        #expect(
            annotations.contains { $0.annotationFQName == "kotlin.concurrent.atomics.ExperimentalAtomicApi" },
            "Expected ExperimentalAtomicApi annotation, got: \(annotations.map(\.annotationFQName))"
        )
        #expect(annotations.contains {
            $0.annotationFQName == "kotlin.SinceKotlin"
                && $0.arguments.contains(where: { $0.contains("2.1") })
        })

        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, range) = ast.arena.expr(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicLong"
            else {
                return nil
            }
            return exprID
        }
        #expect(calls.count == 1)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == factory })
    }
}

@Suite(.serialized)
struct AtomicReferenceSourceMigrationTests {

    @Test(arguments: [false, true])
    func legacyReferenceCoreUsesClassGenericMembers(hasBundledSource: Bool) throws {
        let path = "legacy-atomic-reference.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let sourceOnly = hasBundledSource ? """
            import kotlin.concurrent.compareAndSet as aliasSet
            fun <T> cas(ref: AtomicReference<T>, expected: T, replacement: T): Boolean =
                ref.compareAndSet(expectedValue = expected, newValue = replacement)
            fun nullableCAS(ref: AtomicReference<Int?>): Boolean =
                ref.compareAndSet(expectedValue = null, newValue = 7)
            fun <T> alias(ref: AtomicReference<T>, value: T): Boolean =
                ref.aliasSet(expectedValue = value, newValue = value)
            """ : ""
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import kotlin.concurrent.AtomicReference
            \(sourceOnly)

            fun <T> probe(ref: AtomicReference<T>, value: T): T {
                ref.store(value = value)
                ref.set(value = value)
                ref.load()
                return ref.exchange(new = ref.get())
            }

            fun nullable(ref: AtomicReference<Int?>): Int? {
                ref.store(value = null)
                ref.set(value = 7)
                return ref.exchange(new = ref.get())
            }
            """.utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in ["AtomicReference/AtomicReference.kt", "AtomicMigration.kt"] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runToLowering(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fqName = ["kotlin", "concurrent", "AtomicReference"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let typeParameter = try #require(sema.types.allTypeParameterSymbols(for: owner).first)
        for (name, link) in [
            ("load", "__kk_atomic_ref_load"), ("get", "__kk_atomic_ref_load"),
            ("store", "__kk_atomic_ref_store"), ("set", "__kk_atomic_ref_store"),
            ("exchange", "__kk_atomic_ref_exchange"),
        ] {
            let members = sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).filter {
                sema.symbols.symbol($0)?.kind == .function
            }
            let member = try #require(members.count == 1 ? members.first : nil, "\(name)")
            #expect(sema.symbols.isSourceBackedSymbol(member) == hasBundledSource)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.externalLinkName(for: member) == link)
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == [typeParameter])
            for parameter in signature.parameterTypes {
                guard case let .typeParam(type) = sema.types.kind(of: parameter) else {
                    Issue.record("\(name) must accept the class type parameter")
                    continue
                }
                #expect(type.symbol == typeParameter)
            }
            if name == "store" || name == "set" {
                #expect(signature.returnType == sema.types.unitType)
            } else {
                guard case let .typeParam(result) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("\(name) must return the class type parameter")
                    continue
                }
                #expect(result.symbol == typeParameter)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(!calls.isEmpty)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
        }
        let name = ctx.interner.intern("compareAndSet")
        let members = sema.symbols.lookupAll(fqName: fqName + [name])
            .filter { sema.symbols.symbol($0)?.kind == .function }
        if hasBundledSource {
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(!sema.symbols.isSyntheticStubSymbol(member))
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == [typeParameter])
            #expect(signature.parameterTypes.count == 2)
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["expectedValue", "newValue"])
            for parameter in signature.parameterTypes {
                guard case let .typeParam(type) = sema.types.kind(of: parameter) else {
                    Issue.record("CAS must accept the class type parameter")
                    continue
                }
                #expect(type.symbol == typeParameter)
            }
            #expect(signature.returnType == sema.types.booleanType)
            let calls = memberCallExprIDs(named: "compareAndSet", in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
            let aliases = memberCallExprIDs(named: "aliasSet", in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let aliasCall = try #require(aliases.count == 1 ? aliases.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
            #expect(chosen != member)
            #expect(sema.symbols.symbol(chosen)?.fqName == Array(fqName.dropLast()) + [name])
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
        } else {
            #expect(members.isEmpty)
        }

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        for link in ["__kk_atomic_ref_load", "__kk_atomic_ref_store", "__kk_atomic_ref_exchange"] {
            #expect(callees.contains(link))
        }
    }

    @Test(arguments: [false, true])
    func legacyReferenceUpdatesUseClassGenericSourceMembers(hasBundledSource: Bool) throws {
        let path = "legacy-atomic-reference-updates.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        let aliases = hasBundledSource ? """
            import kotlin.concurrent.getAndUpdate as aliasGet
            import kotlin.concurrent.updateAndGet as aliasNew
            import kotlin.concurrent.fetchAndUpdate as aliasFetch
            import kotlin.concurrent.updateAndFetch as aliasUpdateFetch
            fun <T> aliases(a: AtomicReference<T>, transform: (T) -> T): T {
                a.aliasGet(transform)
                a.aliasNew(transform)
                a.aliasFetch(transform)
                return a.aliasUpdateFetch(transform)
            }
            """ : ""
        let source = """
            import kotlin.concurrent.AtomicReference
            \(aliases)
            fun <T> probe(a: AtomicReference<T>, transform: (T) -> T): T {
                a.getAndUpdate(transform)
                a.updateAndGet(transform)
                a.fetchAndUpdate(transform)
                return a.updateAndFetch(transform)
            }
            """
        let nullable = hasBundledSource ? """
            fun nullable(a: AtomicReference<Int?>): Int? {
                a.getAndUpdate(transform = { null })
                a.updateAndGet(transform = { 7 })
                a.fetchAndUpdate(transform = { null })
                return a.updateAndFetch(transform = { 9 })
            }
            """ : ""
        _ = ctx.sourceManager.addFile(path: path, contents: Data((source + "\n" + nullable).utf8))
        if hasBundledSource {
            let root = (0..<4).reduce(URL(fileURLWithPath: #filePath)) { path, _ in
                path.deletingLastPathComponent()
            }
            for relative in ["AtomicReference/AtomicReference.kt", "AtomicMigration.kt"] {
                let file = root.appendingPathComponent("Sources/CompilerCore/Stdlib/kotlin/concurrent/" + relative)
                _ = ctx.sourceManager.addFile(path: "bundled/" + relative, contents: try Data(contentsOf: file), origin: .bundledStdlib)
            }
        }
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "concurrent", "AtomicReference"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let classParameter = try #require(sema.types.allTypeParameterSymbols(for: owner).first)
        let ast = try #require(ctx.ast)
        if !hasBundledSource {
            #expect(ctx.errorDiagnostics.count == 4)
            #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
        } else {
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }
        for (name, alias) in [
            ("getAndUpdate", "aliasGet"),
            ("updateAndGet", "aliasNew"),
            ("fetchAndUpdate", "aliasFetch"),
            ("updateAndFetch", "aliasUpdateFetch"),
        ] {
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
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == [classParameter])
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["transform"])
            let parameter = try #require(signature.parameterTypes.count == 1 ? signature.parameterTypes.first : nil)
            guard case let .functionType(transform) = sema.types.kind(of: parameter) else {
                Issue.record("The update must accept a class-generic callback")
                continue
            }
            #expect(transform.params.count == 1)
            for type in transform.params + [transform.returnType, signature.returnType] {
                guard case let .typeParam(generic) = sema.types.kind(of: type) else {
                    Issue.record("The callback and method result must use the class type parameter")
                    continue
                }
                #expect(generic.symbol == classParameter)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
            let aliasCalls = memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(aliasCalls.count == 1 ? aliasCalls.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(chosen != member)
            #expect(sema.symbols.symbol(chosen)?.fqName == Array(fqName.dropLast()) + [ctx.interner.intern(name)])
            #expect(sema.symbols.isSourceBackedSymbol(chosen))
        }
    }

    @Test
    func testCanonicalAtomicReferenceLoadUsesClassGenericMember() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicReference

            fun nullableValue(ref: AtomicReference<Int?>): Int? {
                ref.store(newValue = null)
                ref.exchange(newValue = 7)
                return ref.load()
            }
            fun <T> erasedValue(ref: AtomicReference<T>, replacement: T): T {
                ref.store(newValue = replacement)
                ref.exchange(newValue = replacement)
                return ref.load()
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: ["kotlin", "concurrent", "atomics", "AtomicReference"].map(ctx.interner.intern)
        ).first { sema.symbols.symbol($0)?.kind == .class })
        let classTypeParameters = sema.types.allTypeParameterSymbols(for: owner)
        let typeParameter = try #require(classTypeParameters.first)
        for name in ["load", "store", "exchange"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            let members = sema.symbols.lookupAll(
                fqName: ["kotlin", "concurrent", "atomics", "AtomicReference", name].map(ctx.interner.intern)
            ).filter { sema.symbols.symbol($0)?.kind == .function }
            let member = try #require(members.count == 1 ? members.first : nil)
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(sema.symbols.parentSymbol(for: member) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.externalLinkName(for: member) == "__kk_atomic_ref_\(name)")
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == classTypeParameters)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
            if name == "load" {
                #expect(signature.parameterTypes.isEmpty)
            } else {
                let parameter = try #require(signature.valueParameterSymbols.first)
                #expect(sema.symbols.symbol(parameter)?.name == ctx.interner.intern("newValue"))
                let parameterType = try #require(signature.parameterTypes.first)
                guard case let .typeParam(type) = sema.types.kind(of: parameterType) else {
                    Issue.record("\(name) must accept the class type parameter")
                    continue
                }
                #expect(type.symbol == typeParameter)
            }
            if name == "store" {
                #expect(signature.returnType == sema.types.unitType)
            } else {
                guard case let .typeParam(result) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("AtomicReference.\(name) must return the class type parameter")
                    continue
                }
                #expect(result.symbol == typeParameter)
            }
        }
    }

    @Test
    func testCanonicalReferenceBareCompatibilityLabelsAndWireRemain() throws {
        let ctx = try loweringContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicReference

            fun <T> oldNames(ref: AtomicReference<T>, value: T): T {
                ref.store(value = value)
                return ref.exchange(new = value)
            }
            fun nullable(ref: AtomicReference<Int?>): Int? {
                ref.store(value = null)
                return ref.exchange(new = 7)
            }
            """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for name in ["oldNames", "nullable"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let callees = extractCallees(from: body, interner: ctx.interner)
            #expect(callees.contains("__kk_atomic_ref_store"))
            #expect(callees.contains("__kk_atomic_ref_exchange"))
        }
    }

    @Test
    func testAtomicReferenceConstructorIsSourceBackedAtCanonicalPackage() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

        import kotlin.concurrent.atomics.AtomicReference
        import kotlin.concurrent.atomics.compareAndExchange as aliasExchange
        import kotlin.concurrent.atomics.compareAndSet as aliasSet

        fun makeBoxed(): AtomicReference<String> = AtomicReference("value")
        fun <T> cas(ref: AtomicReference<T>, expected: T, replacement: T): T {
            ref.compareAndSet(expectedValue = expected, newValue = replacement)
            return ref.compareAndExchange(expectedValue = expected, newValue = replacement)
        }
        fun nullable(ref: AtomicReference<Int?>): Int? {
            ref.compareAndSet(expectedValue = null, newValue = 7)
            return ref.compareAndExchange(expectedValue = 7, newValue = null)
        }
        fun <T> aliases(ref: AtomicReference<T>, value: T): T {
            ref.aliasSet(expectedValue = value, newValue = value)
            return ref.aliasExchange(expectedValue = value, newValue = value)
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(
            errors.isEmpty,
            "Expected AtomicReference constructor source to type-check, got: \(errors.map { $0.code + ": " + $0.message })"
        )

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let constructorFQName = ["kotlin", "concurrent", "atomics", "AtomicReference"].map(interner.intern)
        let canonicalSymbol = try #require(sema.symbols.lookup(fqName: constructorFQName))

        let factory = try #require(sema.symbols.lookupAll(fqName: constructorFQName).first { symbolID in
            guard let symbol = sema.symbols.symbol(symbolID),
                  symbol.kind == .function,
                  let signature = sema.symbols.functionSignature(for: symbolID),
                  signature.receiverType == nil,
                  signature.parameterTypes.count == 1,
                  signature.typeParameterSymbols.count == 1,
                  case let .typeParam(paramType) = sema.types.kind(of: signature.parameterTypes[0]),
                  paramType.symbol == signature.typeParameterSymbols[0],
                  case let .classType(returnType) = sema.types.kind(of: signature.returnType),
                  returnType.classSymbol == canonicalSymbol,
                  returnType.args.count == 1,
                  case let .invariant(returnArg) = returnType.args[0],
                  case let .typeParam(returnArgType) = sema.types.kind(of: returnArg),
                  returnArgType.symbol == signature.typeParameterSymbols[0]
            else {
                return false
            }
            return true
        })

        let symbol = try #require(sema.symbols.symbol(factory))
        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(sema.symbols.isSourceBackedSymbol(factory))
        let sourceFileID = try #require(sema.symbols.sourceFileID(for: factory))
        #expect(ctx.sourceManager.path(of: sourceFileID) == "__bundled_kotlin/concurrent/atomics/AtomicReference/Stdlib.kt")

        let annotations = sema.symbols.annotations(for: factory)
        #expect(
            annotations.contains { $0.annotationFQName == "kotlin.concurrent.atomics.ExperimentalAtomicApi" },
            "Expected ExperimentalAtomicApi annotation, got: \(annotations.map(\.annotationFQName))"
        )
        #expect(annotations.contains {
            $0.annotationFQName == "kotlin.SinceKotlin"
                && $0.arguments.contains(where: { $0.contains("2.1") })
        })

        let ast = try #require(ctx.ast)
        let call = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .call(callee, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  interner.resolve(name) == "AtomicReference"
            else {
                return nil
            }
            return exprID
        }.first)
        let chosenCallee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        // The canonical class shell retains a runtime-backed synthetic
        // constructor alongside the source-backed factory. Generic call
        // resolution may select either equivalent entry point; both must
        // allocate through the canonical AtomicReference runtime ABI.
        #expect(
            chosenCallee == factory
                || sema.symbols.externalLinkName(for: chosenCallee) == runtimeABIName(.atomicRefCreate)
        )

        let classParameters = sema.types.allTypeParameterSymbols(for: canonicalSymbol)
        let typeParameter = try #require(classParameters.first)
        for (name, alias) in [("compareAndExchange", "aliasExchange"), ("compareAndSet", "aliasSet")] {
            let members = sema.symbols.lookupAll(fqName: constructorFQName + [interner.intern(name)])
                .filter { sema.symbols.symbol($0)?.kind == .function }
            let member = try #require(members.count == 1 ? members.first : nil)
            #expect(sema.symbols.parentSymbol(for: member) == canonicalSymbol)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == classParameters)
            #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(interner.resolve) == ["expectedValue", "newValue"])
            #expect(signature.parameterTypes.count == 2)
            for parameter in signature.parameterTypes {
                guard case let .typeParam(type) = sema.types.kind(of: parameter) else {
                    Issue.record("\(name) must accept the class type parameter")
                    continue
                }
                #expect(type.symbol == typeParameter)
            }
            if name == "compareAndSet" {
                #expect(signature.returnType == sema.types.booleanType)
            } else {
                guard case let .typeParam(result) = sema.types.kind(of: signature.returnType) else {
                    Issue.record("\(name) must return the class type parameter")
                    continue
                }
                #expect(result.symbol == typeParameter)
            }
            let calls = memberCallExprIDs(named: name, in: ast, interner: interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0)?.chosenCallee == member })
            let aliasCall = try #require(memberCallExprIDs(named: alias, in: ast, interner: interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let aliasCallee = try #require(sema.bindings.callBinding(for: aliasCall)?.chosenCallee)
            #expect(aliasCallee != member)
            #expect(sema.symbols.symbol(aliasCallee)?.fqName == Array(constructorFQName.dropLast()) + [interner.intern(name)])
            #expect(sema.symbols.isSourceBackedSymbol(aliasCallee))
        }

        let bridges = sema.symbols.lookupAll(fqName: constructorFQName + [interner.intern("__kkAtomicRefCompareAndExchangeMember")])
            .filter { sema.symbols.symbol($0)?.kind == .function }
        let bridge = try #require(bridges.count == 1 ? bridges.first : nil)
        #expect(sema.symbols.parentSymbol(for: bridge) == canonicalSymbol)
        #expect(sema.symbols.symbol(bridge)?.visibility == .internal)
        #expect(sema.symbols.isSourceBackedSymbol(bridge))
        let bridgeSignature = try #require(sema.symbols.functionSignature(for: bridge))
        #expect(bridgeSignature.classTypeParameterCount == 1)
        #expect(bridgeSignature.typeParameterSymbols == classParameters)
    }
}

@Suite
struct AtomicfuDelegateInferenceTests {

    @Test
    func mutablePropertyByAtomicNullInfersTypeArgument() throws {
        let ctx = try semaContext(from: """
            import kotlinx.atomicfu.atomic
            class C {
                private var items: List<String>? by atomic(null)
                fun read(): List<String>? = items
                fun write(v: List<String>?) { items = v }
            }
            """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func atomicDelegateWithIncompatibleValueTypeFails() throws {
        let ctx = try semaContext(from: """
            import kotlinx.atomicfu.atomic
            class C {
                private var items: Int by atomic("x")
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(
            ctx.diagnostics.hasError,
            "atomic(\"x\") cannot back an Int-typed mutable delegate"
        )
    }
}

@Suite
struct AtomicfuImportResolutionTests {
    @Test
    func atomicfuImportFormsDoNotCaptureStandardAtomicInt() throws {
        let ctx = try semaContext(from: [
            """
            @file:Suppress("DEPRECATION_ERROR")
            package sample

            import kotlinx.atomicfu.*
            import kotlinx.atomicfu.AtomicInt as AtomicfuInt
            import kotlinx.atomicfu.atomic as atomicfuAtomic
            import kotlin.concurrent.AtomicInt as NativeAtomicInt

            fun viaWildcard(): AtomicInt = atomic(1)
            fun viaAlias(): AtomicfuInt = atomicfuAtomic(2)
            fun viaFullyQualifiedName(): kotlinx.atomicfu.AtomicInt = kotlinx.atomicfu.atomic(3)
            fun standardAtomic(value: NativeAtomicInt): NativeAtomicInt = value
            """,
        ], includeStdlib: true)

        #expect(
            !ctx.diagnostics.hasError,
            "Expected wildcard, alias, and fully-qualified atomicfu imports to bind independently of kotlin.concurrent.AtomicInt: \(ctx.diagnostics.diagnostics)"
        )
    }
}
#endif
