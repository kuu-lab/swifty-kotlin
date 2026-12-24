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
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.isSourceBackedSymbol(owner) == hasBundledSource)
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
        let property = try #require(sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern("value")]).first {
            sema.symbols.symbol($0)?.kind == .property
        })
        #expect(sema.symbols.symbol(property)?.flags.contains(.synthetic) == true)
        #expect(sema.symbols.propertyType(for: property) == long)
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
    @Test
    func testCanonicalAtomicReferenceLoadUsesClassGenericMember() throws {
        let ctx = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicReference

            fun nullableValue(ref: AtomicReference<Int?>): Int? = ref.load()
            fun <T> erasedValue(ref: AtomicReference<T>): T = ref.load()
            """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: ["kotlin", "concurrent", "atomics", "AtomicReference"].map(ctx.interner.intern)
        ).first { sema.symbols.symbol($0)?.kind == .class })
        let loadName = ctx.interner.intern("load")
        let loadCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  name == loadName, ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return id
        }
        #expect(loadCalls.count == 2)
        for call in loadCalls {
            let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let signature = try #require(sema.symbols.functionSignature(for: callee))
            #expect(sema.symbols.parentSymbol(for: callee) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(signature.classTypeParameterCount == 1)
            #expect(signature.typeParameterSymbols == sema.types.allTypeParameterSymbols(for: owner))
            guard case let .typeParam(result) = sema.types.kind(of: signature.returnType) else {
                Issue.record("AtomicReference.load must return the class type parameter")
                continue
            }
            #expect(result.symbol == signature.typeParameterSymbols.first)
        }
    }

    @Test
    func testAtomicReferenceConstructorIsSourceBackedAtCanonicalPackage() throws {
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)

        import kotlin.concurrent.atomics.AtomicReference

        fun makeBoxed(): AtomicReference<String> = AtomicReference("value")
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
