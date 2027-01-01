@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import TestStdlibCache

@Suite
struct InstantDurationBridgeSourceTests {
    enum Bridge: String, CaseIterable, Sendable {
        case difference = "until"
        case ordering = "compare"

        var sourceName: String { "__kk_instant_\(rawValue)" }
        var runtimeName: String { "kk_instant_\(rawValue)" }
        var resultName: String { self == .difference ? "Long" : "Int" }
        var bundledCallCount: Int { self == .difference ? 2 : 1 }

        func resultType(_ sema: SemaModule) -> TypeID {
            self == .difference ? sema.types.longType : sema.types.intType
        }
    }

    @Test(arguments: Bridge.allCases)
    func bundledOperationsUsePrivateRuntimeBridges(bridge: Bridge) throws {
        let ctx = makeContextFromSource(
            """
            import kotlin.time.*

            fun difference(end: Instant, start: Instant): Duration = end - start
            fun ordering(lhs: Instant, rhs: Instant): Int = lhs.compareTo(rhs)
            fun boundaries(value: Instant): Boolean = value.isDistantPast || value.isDistantFuture
            fun add(value: Instant, duration: Duration): Instant = value + duration
            fun subtract(value: Instant, duration: Duration): Instant = value - duration
            """,
            emit: .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let instant = try #require(ctx.symbol("kotlin.time.Instant"))
        let bridgeName = bridge.sourceName
        let owner = ["kotlin", "time", "Instant"].map(ctx.interner.intern)
        let name = ctx.interner.intern(bridgeName)
        #expect(sema.bundledIndex.contains(owner: owner, name: name, arity: 1))
        #expect(sema.symbols.lookupAll(fqName: owner + [name]).isEmpty)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains(bridgeName)
        })

        let calls = memberCallExprIDs(named: bridgeName, in: ast, interner: ctx.interner)
        try #require(calls.count == bridge.bundledCallCount)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
            #expect(declaration.visibility == .private)
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration.id))
            #expect(sema.symbols.externalLinkName(for: declaration.id) == bridge.runtimeName)
            #expect(signature.returnType == bridge.resultType(sema))
            #expect(!signature.isSuspend)
            #expect(!signature.canThrow)
            #expect(binding.parameterMapping == [0: 0])
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverType) = sema.types.kind(of: receiver) else {
                Issue.record("Expected Instant as the bridge's extension receiver")
                continue
            }
            #expect(receiverType.classSymbol == instant)
            #expect(signature.parameterTypes == [receiver])
        }
        if bridge == .difference {
            let duration = try #require(ctx.symbol("kotlin.time.Duration"))
            let sourceOnly = [
                ("is_distant_past", false), ("is_distant_future", false),
                ("plus_duration", true), ("minus_duration", true),
            ]
            for (suffix, takesDuration) in sourceOnly {
                let bridgeName = "__kk_instant_\(suffix)"
                let memberName = ctx.interner.intern(bridgeName)
                #expect(sema.symbols.lookupAll(fqName: owner + [memberName]).isEmpty)
                #expect(sema.bundledIndex.contains(owner: owner, name: memberName, arity: takesDuration ? 1 : 0))
                let calls = memberCallExprIDs(named: bridgeName, in: ast, interner: ctx.interner)
                try #require(calls.count == 1)
                let call = try #require(calls.first)
                let binding = try #require(sema.bindings.callBinding(for: call))
                let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
                let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
                #expect(declaration.visibility == .private)
                #expect(!sema.symbols.isSyntheticStubSymbol(declaration.id))
                #expect(sema.symbols.externalLinkName(for: declaration.id) == "kk_instant_\(suffix)")
                let receiver = try #require(signature.receiverType)
                guard case let .classType(receiverType) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected Instant bridge receiver")
                    continue
                }
                #expect(receiverType.classSymbol == instant)
                if takesDuration {
                    #expect(signature.returnType == receiver)
                    try #require(signature.parameterTypes.count == 1)
                    let parameter = try #require(signature.parameterTypes.first)
                    guard case let .classType(parameterType) = sema.types.kind(of: parameter) else {
                        Issue.record("Expected Duration bridge parameter")
                        continue
                    }
                    #expect(parameterType.classSymbol == duration)
                } else {
                    #expect(signature.parameterTypes.isEmpty)
                    #expect(signature.returnType == sema.types.booleanType)
                }
            }
        }
    }

    @Test(arguments: Bridge.allCases)
    func noStdlibRejectsTheRetiredPrivateRawBridge(bridge: Bridge) throws {
        let ctx = makeContextFromSource(
            """
            package kotlin.time

            class Instant
            fun rawBridge(lhs: Instant, rhs: Instant): \(bridge.resultName) = lhs.\(bridge.sourceName)(rhs)
            """,
            emit: .kirDump,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-0024"])
        #expect(errors.allSatisfy { $0.message.contains("'\(bridge.sourceName)'") })
        let sema = try #require(ctx.sema)
        let owner = ["kotlin", "time", "Instant"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern(bridge.sourceName)]).isEmpty)
        let ast = try #require(ctx.ast)
        let calls = memberCallExprIDs(named: bridge.sourceName, in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        #expect(sema.bindings.callBinding(for: call) == nil)
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
    }

    @Test func noStdlibDoesNotInventSourceOnlyInstantBridges() throws {
        let ctx = makeContextFromSource("""
        import kotlin.time.Instant
        import kotlin.time.Duration
        fun past(value: Instant): Boolean = value.__kk_instant_is_distant_past()
        fun future(value: Instant): Boolean = value.__kk_instant_is_distant_future()
        fun add(value: Instant, duration: Duration): Instant = value.__kk_instant_plus_duration(duration)
        fun subtract(value: Instant, duration: Duration): Instant = value.__kk_instant_minus_duration(duration)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        for name in ["Instant", "Instant.Companion", "asClock"] {
            #expect(ctx.symbol("kotlin.time.\(name)") == nil)
        }
        for suffix in ["is_distant_past", "is_distant_future", "plus_duration", "minus_duration"] {
            let member = ["kotlin", "time", "Instant", "__kk_instant_\(suffix)"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: member).isEmpty)
        }
    }

}

@Suite
struct InstantScalarGetterSourceTests {
    @Test(arguments: [false, true])
    func scalarGettersKeepTheirSourceTypesWithoutSyntheticBridgeRows(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import kotlin.time.Instant

            fun seconds(value: Instant): Long = value.epochSeconds
            fun nanos(value: Instant): Int = value.nanosecondsOfSecond
            fun safeSeconds(value: Instant?): Long? = value?.epochSeconds
            fun safeNanos(value: Instant?): Int? = value?.nanosecondsOfSecond
            fun secondsReference(): (Instant) -> Long = Instant::epochSeconds
            fun nanosReference(): (Instant) -> Int = Instant::nanosecondsOfSecond
            """,
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == useArtifact)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let instant = try #require(ctx.symbol("kotlin.time.Instant"))
        let cases = [
            ("epochSeconds", "__kk_instant_epoch_seconds", "kk_instant_epoch_seconds", sema.types.longType),
            ("nanosecondsOfSecond", "__kk_instant_nano_of_second", "kk_instant_nano_of_second", sema.types.intType),
        ]
        for (propertyName, bridgeName, runtimeLink, scalarType) in cases {
            let property = try #require(ctx.symbol("kotlin.time.Instant.\(propertyName)"))
            #expect(sema.symbols.symbol(property)?.kind == .property)
            #expect(sema.symbols.propertyType(for: property) == scalarType)
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.parentSymbol(for: property) == instant)
            #expect(sema.symbols.extensionPropertyReceiverType(for: property) == nil)
            if useArtifact {
                let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
                let signature = try #require(sema.symbols.functionSignature(for: getter))
                #expect(signature.parameterTypes.isEmpty)
                #expect(signature.returnType == scalarType)
                #expect(sema.symbols.externalLinkName(for: getter) == runtimeLink)
                let receiver = try #require(signature.receiverType)
                guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected Instant as the imported getter receiver")
                    continue
                }
                #expect(owner.classSymbol == instant)
            } else {
                #expect(sema.symbols.extensionPropertyGetterAccessor(for: property) == nil)
            }
            #expect(sema.symbols.externalLinkName(for: property) == runtimeLink)
            #expect(ctx.symbol("kotlin.time.\(propertyName)") == nil)
            #expect(ctx.symbol("kotlin.time.\(bridgeName)") == nil)
            #expect(ctx.symbol("kotlin.time.Instant.\(bridgeName)") == nil)
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && ($0.message.contains(bridgeName) || $0.message.contains(propertyName))
            })

            let reads = ast.arena.exprs.indices.compactMap { index -> (ExprID, Bool)? in
                let id = ExprID(rawValue: Int32(index))
                guard isUserSourceExpr(id, in: ctx) else { return nil }
                switch ast.arena.expr(id) {
                case let .memberCall(_, name, _, _, _) where ctx.interner.resolve(name) == propertyName:
                    return (id, false)
                case let .safeMemberCall(_, name, _, _, _) where ctx.interner.resolve(name) == propertyName:
                    return (id, true)
                default:
                    return nil
                }
            }
            #expect(reads.count == 2)
            for (read, safe) in reads {
                #expect(sema.bindings.identifierSymbol(for: read) == property)
                #expect(sema.bindings.extensionPropertyGetterCalls[read] == nil)
                let expected = safe ? sema.types.makeNullable(scalarType) : scalarType
                #expect(sema.bindings.exprType(for: read) == expected)
            }
            if useArtifact {
                #expect(sema.symbols.isImportedStdlibSymbol(property))
            } else {
                #expect(!sema.symbols.isSyntheticStubSymbol(property))
            }
        }
    }

    @Test(arguments: [false, true])
    func instantValueSemanticsResolveToNominalMembers(useArtifact: Bool) throws {
        if useArtifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSources([
            """
            import kotlin.time.*

            fun origin(): Instant = Instant.fromEpochMilliseconds(0L)
            fun clock(source: TimeSource, origin: Instant): Clock = source.asClock(origin)
            fun equal(a: Instant, b: Instant): Boolean = a.equals(b)
            fun hashed(a: Instant): Int = a.hashCode()
            fun rendered(a: Instant): String = a.toString()
            """,
            """
            package custom
            import kotlin.time.Instant

            fun Instant.equals(other: Any?): Boolean = false
            fun Instant.hashCode(): Int = -1
            fun Instant.toString(): String = "extension"
            fun Instant.compareTo(other: Instant): Int = 7
            """,
            """
            package client
            import kotlin.time.*
            import custom.equals
            import custom.hashCode
            import custom.toString
            import custom.compareTo as customOrder

            fun equal(a: Instant, b: Instant): Boolean = a.equals(b)
            fun hashed(a: Instant): Int = a.hashCode()
            fun rendered(a: Instant): String = a.toString()
            fun order(a: Instant, b: Instant): Int = a.compareTo(b)
            fun alternate(a: Instant, b: Instant): Int = a.customOrder(b)
            """,
        ], includeStdlib: true, allowDefaultStdlibLibrary: useArtifact)
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == useArtifact)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let instant = try #require(ctx.symbol("kotlin.time.Instant"))
        let companion = try #require(ctx.symbol("kotlin.time.Instant.Companion"))
        #expect(sema.symbols.companionObjectSymbol(for: instant) == companion)
        #expect(sema.symbols.parentSymbol(for: companion) == instant)
        let calls = memberCallExprIDs(named: "asClock", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        try #require(calls.count == 1)
        let call = try #require(calls.first)
        let asClock = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.externalLinkName(for: asClock) == "__kk_time_source_as_clock")
        for symbol in [instant, companion, asClock] {
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(sema.symbols.isImportedStdlibSymbol(symbol) == useArtifact)
        }
        let expected: [(String, Int, TypeID)] = [
            ("equals", 1, sema.types.booleanType),
            ("hashCode", 0, sema.types.intType),
            ("toString", 0, sema.types.stringType),
        ]
        func selected(_ name: String, count: Int) throws -> SemanticSymbol {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner).filter { isUserSourceExpr($0, in: ctx) }
            try #require(calls.count == count)
            let ids = try calls.map { call in
                let binding = try #require(sema.bindings.callBinding(for: call))
                return binding.chosenCallee
            }
            try #require(Set(ids).count == 1)
            let id = try #require(ids.first)
            return try #require(sema.symbols.symbol(id))
        }
        for (name, arity, resultType) in expected {
            let declaration = try selected(name, count: 2)
            let signature = try #require(sema.symbols.functionSignature(for: declaration.id))
            #expect(declaration.fqName == ["kotlin", "time", "Instant", name].map(ctx.interner.intern))
            #expect(sema.symbols.parentSymbol(for: declaration.id) == instant)
            #expect(sema.symbols.isSourceBackedSymbol(declaration.id))
            #expect(sema.symbols.isImportedStdlibSymbol(declaration.id) == useArtifact)
            #expect(signature.parameterTypes.count == arity)
            #expect(signature.returnType == resultType)
        }
        let standard = try selected("compareTo", count: 1)
        #expect(standard.fqName == ["kotlin", "time", "compareTo"].map(ctx.interner.intern))
        #expect(sema.symbols.isImportedStdlibSymbol(standard.id) == useArtifact)
        let custom = try selected("customOrder", count: 1)
        #expect(custom.fqName == ["custom", "compareTo"].map(ctx.interner.intern))
        #expect(!sema.symbols.isImportedStdlibSymbol(custom.id))
    }
}
