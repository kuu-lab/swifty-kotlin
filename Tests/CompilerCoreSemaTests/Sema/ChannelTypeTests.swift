@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ChannelSendElementTypeTests {
    @Test
    func validSendsUseElementAndProjectedTypes() throws {
        let artifact = try stdlibArtifact(useArtifact: true)
        let source = """
        import kotlinx.coroutines.channels.Channel
        suspend fun valid(
            ints: Channel<Int>, value: Int,
            nullable: Channel<String?>, maybeText: String?,
            projected: Channel<in String>, text: String
        ) {
            ints.send(value)
            nullable.send(maybeText)
            nullable.send(element = null)
            projected.send(text)
        }
        suspend fun safe(ch: Channel<Int>?, value: Int) { ch?.send(value) }
        suspend fun <T> generic(ch: Channel<T>, value: T) { ch.send(value) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func invalidElementAndProjectedSendsAreRejected() throws {
        let artifact = try stdlibArtifact(useArtifact: true)
        let source = """
        import kotlinx.coroutines.channels.Channel
        suspend fun invalidElement(ch: Channel<Int>) { ch.send("wrong") }
        suspend fun invalidNull(ch: Channel<Int>) { ch.send(null) }
        suspend fun invalidOut(ch: Channel<out String>) { ch.send("wrong") }
        suspend fun invalidStar(ch: Channel<*>) { ch.send("wrong") }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                includeStdlib: true,
                stdlibLibraryPath: artifact,
                allowDefaultStdlibLibrary: false
            )
            try runSema(ctx)
            let errors = ctx.errorDiagnostics
            let errorLines = Set(errors.compactMap { diagnostic in
                diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
            })
            #expect(errorLines == [2, 3, 4, 5], "\(errors)")
        }
    }

    @Test
    func sendRetainsSuspendAndOrdinaryOverloadBehavior() throws {
        let artifact = try stdlibArtifact(useArtifact: true)
        try withTemporaryFile(contents: """
        package channel.send.visibility
        import kotlinx.coroutines.channels.Channel
        private fun Channel<Int>.send(value: String) {}
        suspend fun extensionOverload(ch: Channel<Int>) { ch.send("extension") }
        """) { extensionPath in
            try withTemporaryFile(contents: """
            package channel.send.visibility
            import kotlinx.coroutines.channels.Channel
            fun privateExtensionIsInvisible(ch: Channel<Int>) { ch.send("extension") }
            fun sendNeedsSuspendContext(ch: Channel<Int>) { ch.send(1) }
            """) { callPath in
                let ctx = makeCompilationContext(
                    inputs: [extensionPath, callPath],
                    includeStdlib: true,
                    stdlibLibraryPath: artifact,
                    allowDefaultStdlibLibrary: false
                )
                try runSema(ctx)
                let errors = ctx.errorDiagnostics
                let errorLines = Set(errors.compactMap { diagnostic in
                    diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
                })
                let suspendErrors = errors.filter {
                    $0.code == "KSWIFTK-SEMA-0308"
                        && $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line } == 4
                }
                #expect(errorLines == [3, 4], "\(errors)")
                #expect(suspendErrors.count == 1, "\(errors)")
            }
        }
    }

    private func stdlibArtifact(useArtifact: Bool) throws -> String? {
        guard useArtifact else { return nil }
        TestStdlibCache.shared.prepare()
        return try #require(CompilerOptions.defaultStdlibLibraryPath, "Expected a fresh stdlib artifact")
    }
}

@Suite
struct ChannelUpperBoundMemberTests {
    private func compile(_ source: String, useArtifact: Bool) throws -> CompilationContext {
        if useArtifact { TestStdlibCache.shared.prepare() }
        var result: CompilationContext?
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: useArtifact
            )
            try runSema(ctx)
            result = ctx
        }
        return try #require(result)
    }

    @Test
    func channelUpperBoundMembersUseReadableElementTypesAndKeepControls() throws {
        let ctx = try compile("""
        import kotlinx.coroutines.channels.Channel

        suspend fun <C : Channel<Int>> allowed(ch: C): Int = ch.receive()
        suspend fun <C : Channel<out Int>> outProjection(ch: C): Int = ch.receive()
        suspend fun <C : Channel<*>> starProjection(ch: C): Any? = ch.receive()
        suspend fun <C : Channel<in Int>> inProjection(ch: C): Any? = ch.receive()
        fun <C : Any> nonChannel(ch: C) { ch.receive() }
        fun <C : Channel<Int>> nonSuspend(ch: C) { ch.receive() }
        """, useArtifact: true)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(
            named: "receive",
            in: ast,
            path: ctx.options.inputs[0],
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(calls.count == 6)
        guard calls.count == 6 else { return }

        #expect(calls.prefix(4).map { sema.bindings.exprType(for: $0) } == [
            sema.types.intType,
            sema.types.intType,
            sema.types.nullableAnyType,
            sema.types.nullableAnyType,
        ])
        let receiveName = ["kotlinx", "coroutines", "channels", "Channel", "receive"].map(ctx.interner.intern)
        for call in calls.prefix(4) {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == receiveName)
            #expect(sema.symbols.functionSignature(for: chosen)?.isSuspend == true)
        }

        #expect(sema.bindings.callBinding(for: calls[4]) == nil,
                "A non-Channel upper bound must not gain receive()")
        let nonSuspendCallee = try #require(sema.bindings.callBinding(for: calls[5])?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: nonSuspendCallee)?.isSuspend == true)

        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0308" },
                "A Channel-bound receive call must still require a suspend context: \(ctx.diagnostics.diagnostics)")
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0002" || $0.code == "KSWIFTK-SEMA-0024"
        }, "The non-Channel control must reject receive(): \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func channelUpperBoundVisitsIntersectionsAndCapturesInOrder() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let sema = SemaModule(symbols: symbols, types: types, bindings: BindingTable(), diagnostics: DiagnosticEngine())
        let classifier = ReceiverClassifier(sema: sema, interner: interner)

        func define(_ path: [String], kind: SymbolKind) -> SymbolID {
            let name = path.map(interner.intern)
            return symbols.define(
                kind: kind, name: name[name.count - 1], fqName: name, declSite: nil,
                visibility: .public, flags: []
            )
        }

        let channel = define(["kotlinx", "coroutines", "channels", "Channel"], kind: .interface)
        let derived = define(["example", "Derived"], kind: .interface)
        let otherChannel = define(["example", "Channel"], kind: .interface)
        let root = define(["R"], kind: .typeParameter)
        let cycle = define(["S"], kind: .typeParameter)
        types.setNominalDirectSupertypes([channel], for: derived)

        let rootType = types.make(.typeParam(TypeParamType(symbol: root)))
        let cycleType = types.make(.typeParam(TypeParamType(symbol: cycle, nullability: .nullable)))
        let first = types.make(.classType(ClassType(classSymbol: derived, args: [.out(types.intType)])))
        let later = types.make(.classType(ClassType(classSymbol: channel, args: [.invariant(types.stringType)])))
        let unrelated = types.make(.classType(ClassType(classSymbol: otherChannel)))
        let intersection = types.make(.intersection([cycleType, unrelated, types.makeNullable(first), later]))
        symbols.setTypeParameterUpperBounds([intersection], for: root)
        symbols.setTypeParameterUpperBounds([rootType], for: cycle)

        #expect(classifier.channelUpperBoundType(of: rootType) == first)
        #expect(classifier.channelUpperBoundType(of: cycleType) == first)
        #expect(classifier.channelUpperBoundType(of: intersection) == nil)
        #expect(classifier.channelUpperBoundType(of: first) == nil)

        let inner = types.make(.typeParam(TypeParamType(
            symbol: cycle,
            capture: CapturedTypeBounds(identity: 0, lower: types.nothingType, upper: types.makeNullable(later))
        )))
        let outer = types.make(.typeParam(TypeParamType(
            symbol: root, nullability: .nullable,
            capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: inner)
        )))

        #expect(classifier.channelUpperBoundType(of: outer) == later)

        symbols.setTypeParameterUpperBounds([cycleType], for: root)
        #expect(classifier.channelUpperBoundType(of: rootType) == nil)
    }
}

@Suite
struct ChannelIteratorElementTypeTests {
    @Test
    func iterationPreservesElementTypes() throws {
        let library = try stdlibLibraryPath(useLibrary: true)
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.*
        fun probe(ints: Channel<Int>, strings: ReceiveChannel<String>, nullable: Channel<String?>, stars: Channel<*>) {
            for (value in ints) { val result: Int = value }
            for (value in strings) { val result: String = value }
            for (value in nullable) { val result: String? = value }
            for (value in stars) { val result: Any? = value }
            val nextInt: Int = ints.iterator().next()
            val nextString: String = strings.iterator().next()
            val nextNullable: String? = nullable.iterator().next()
            val nextStar: Any? = stars.iterator().next()
        }
        """,
            includeStdlib: true,
            stdlibLibraryPath: library
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func iterationRejectsIncorrectElementType() throws {
        let library = try stdlibLibraryPath(useLibrary: true)
        try withTemporaryFile(contents: """
        package negative.loop
        import kotlinx.coroutines.channels.*
        fun probeLoop(ints: Channel<Int>) {
            for (value in ints) { val result: String = value }
        }
        """) { loopPath in
            try withTemporaryFile(contents: """
            package negative.direct
            import kotlinx.coroutines.channels.*
            fun probeNext(ints: Channel<Int>) {
                val result: String = ints.iterator().next()
            }
            """) { nextPath in
                let ctx = makeCompilationContext(inputs: [loopPath, nextPath], includeStdlib: true, stdlibLibraryPath: library)
                try runSema(ctx)
                for path in [loopPath, nextPath] {
                    let file = try #require(ctx.sourceManager.fileID(forPath: path))
                    #expect(ctx.diagnostics.diagnostics.contains {
                        $0.severity == .error && $0.code == "KSWIFTK-SEMA-0468" && $0.primaryRange?.start.file == file
                    }, "Expected an initializer type mismatch in \(path): \(ctx.diagnostics.diagnostics)")
                }
            }
        }
    }

    private func stdlibLibraryPath(useLibrary: Bool) throws -> String? {
        guard useLibrary else { return nil }
        TestStdlibCache.shared.prepare()
        return try #require(CompilerOptions.defaultStdlibLibraryPath, "Expected a prepared stdlib artifact")
    }
}

@Suite
struct ChannelReceiveElementTypeTests {
    @Test func directNullableReceiversNeedSafeCallOrApplicableExtension() throws {
        let ctx = makeContextFromSource("""
            import kotlinx.coroutines.channels.Channel
            import kotlinx.coroutines.channels.ReceiveChannel
            suspend fun channel(value: Channel<Int>?): Int = value.receive()
            suspend fun directAlias(value: ReceiveChannel<Int>?): Int = value.receive()
            """, includeStdlib: false)
        try? runSema(ctx)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let calls = memberCallExprIDs(named: "receive", in: ast, path: path, ctx: ctx, interner: ctx.interner)
        #expect(calls.count == 2)
        #expect(ctx.diagnostics.hasError)
        #expect(calls.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.errorType })
    }

    @Test(arguments: ["Channel", "ReceiveChannel"])
    func nullableReceiveUsesDeclaredExtensionAndSafeMember(receiver: String) throws {
        let ctx = try semaContext(from: """
            package probe
            import kotlinx.coroutines.channels.\(receiver)
            suspend fun \(receiver)<Int>?.receive(): String = "extension"
            suspend fun direct(value: \(receiver)<Int>?): String = value.receive()
            suspend fun safe(value: \(receiver)<Int>?): Int? = value?.receive()
            suspend fun member(value: \(receiver)<Int>): Int = value.receive()
            """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let path = try #require(ctx.options.inputs.first)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "receive"
            default: return false
            }
        }
        #expect(calls.count == 3)
        let selected = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        #expect(selected.filter { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) == ["probe", "receive"] }.count == 1)
        let types = Set(calls.compactMap { sema.bindings.exprType(for: $0) })
        #expect(types == [sema.types.stringType, sema.types.intType, sema.types.makeNullable(sema.types.intType)])
    }

    private static let receiveSource = """
        import kotlinx.coroutines.channels.Channel
        import kotlinx.coroutines.channels.ReceiveChannel
        class UserTypes {
            class Channel<T> { fun receive(): String = "custom" }
        }
        fun ordinary(ch: UserTypes.Channel<Int>): String = ch.receive()
        suspend fun number(ch: Channel<Int>): Int = ch.receive()
        suspend fun nullable(ch: Channel<String?>): String? = ch.receive()
        suspend fun projected(ch: Channel<out String>): String = ch.receive()
        suspend fun consumed(ch: Channel<in String>): Any? = ch.receive()
        suspend fun star(ch: Channel<*>): Any? = ch.receive()
        suspend fun safe(ch: Channel<Int>?): Int? = ch?.receive()
        suspend fun alias(ch: ReceiveChannel<String>): String = ch.receive()
        suspend fun <T> generic(ch: Channel<T>): T = ch.receive()
        """

    @Test
    func readsPreserveElementAndProjectionTypes() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: Self.receiveSource, includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sourceReceiveBindsDeclaredGenericMember() throws {
        let source = Self.receiveSource + "\n" + """
            suspend fun <C : Channel<Int>> bounded(ch: C): Int = ch.receive()
            suspend fun Channel<Int>.implicit(): Int = receive()
            """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: false)
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let ast = try #require(ctx.ast)
            let ownerPath = ["kotlinx", "coroutines", "channels", "Channel"].map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerPath))
            let candidates = sema.symbols.lookupAll(fqName: ownerPath + [ctx.interner.intern("receive")])
            try #require(candidates.count == 1)
            let declaration = try #require(candidates.first)
            let member = try #require(sema.symbols.symbol(declaration))
            let signature = try #require(sema.symbols.functionSignature(for: declaration))
            #expect(sema.symbols.parentSymbol(for: declaration) == owner)
            #expect(!sema.symbols.isSyntheticStubSymbol(declaration))
            #expect(member.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == "__bundled_kotlinx/coroutines/channels/Channel.kt")
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.isSuspend)
            #expect(sema.symbols.externalLinkName(for: declaration) == "kk_channel_receive")
            let element = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
            #expect(signature.returnType == sema.types.make(.typeParam(TypeParamType(symbol: element, nullability: .nonNull))))
            let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
                switch expression {
                case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                    return ctx.interner.resolve(name) == "receive"
                case let .call(callee, _, _, _):
                    guard case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
                    return ctx.interner.resolve(name) == "receive"
                default: return false
                }
            }
            #expect(calls.count == 11)
            let selected = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
            #expect(selected.filter { $0 == declaration }.count == 10)
            let ordinary = try #require(selected.first { $0 != declaration })
            #expect(sema.symbols.symbol(ordinary)?.fqName.map(ctx.interner.resolve) == ["UserTypes", "Channel", "receive"])

            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration else { return nil }
                return function
            }
            for name in ["number", "nullable", "projected", "consumed", "star", "safe", "alias", "generic", "bounded", "implicit"] {
                let wrapper = try #require(functions.first { ctx.interner.resolve($0.name) == name })
                let loweredByID = Dictionary(uniqueKeysWithValues: functions.filter {
                    $0.symbol != wrapper.symbol && ctx.interner.resolve($0.name).hasPrefix("kk_suspend_" + name)
                }.map { (Int64($0.symbol.rawValue), $0) })
                let lowered = try #require(wrapper.body.compactMap { instruction -> KIRFunction? in
                    guard case let .call(_, _, arguments, _, _, _, _, _) = instruction,
                          let argument = arguments.first,
                          case let .intLiteral(rawValue) = kir.arena.expr(argument) else { return nil }
                    return loweredByID[rawValue]
                }.first)
                let receives = lowered.body.compactMap { instruction -> (SymbolID?, Int, Bool)? in
                    guard case let .call(symbol, callee, arguments, _, canThrow, _, _, _) = instruction,
                          ctx.interner.resolve(callee) == "kk_channel_receive" else { return nil }
                    return (symbol, arguments.count, canThrow)
                }
                try #require(receives.count == 1, "\(name) must call receive through its declared runtime ABI")
                let call = try #require(receives.first)
                #expect(call.0 == declaration)
                #expect(call.2, "ABI-lowered receive must have a thrown channel")
                #expect(call.1 == 1 || call.1 == 2)
                let plan = LeanChannelReceiveCallPlanner.plan(argumentCount: call.1, usesThrownChannel: call.2)
                #expect(plan.contains(.appendContinuationPlaceholder) == (call.1 == 1))
                #expect(plan.contains([.appendOutValueSlot, .appendOutThrownArgument, .allocateOutThrownSlot]))
            }
        }
    }

    @Test
    func nullableAndUnknownElementsCannotBeReadAsNonNull() throws {
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let source = """
        suspend fun nullable(ch: kotlinx.coroutines.channels.Channel<String?>): String = ch.receive()
        suspend fun consumed(ch: kotlinx.coroutines.channels.Channel<in String>): String? = ch.receive()
        suspend fun star(ch: kotlinx.coroutines.channels.Channel<*>): String = ch.receive()
        suspend fun typeArgs(ch: kotlinx.coroutines.channels.Channel<Int>) = ch.receive<String>()
        suspend fun property(ch: kotlinx.coroutines.channels.Channel<Int>) = ch.receive
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
            try runSema(ctx)
            let errors = ctx.errorDiagnostics
            let errorLines = Set(errors.compactMap { diagnostic in
                diagnostic.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
            })
            #expect(errorLines == [1, 2, 3, 4, 5], "\(errors)")
        }
    }
}

@Suite
struct ChannelSendChannelSubtypeTests {
    @Test(arguments: [true, false])
    func assignmentPreservesElementTypeAndVariance(valid: Bool) throws {
        let pairs = valid ? [
            ("Channel<Int>", "SendChannel<Int>"),
            ("Channel<Any>", "SendChannel<String>"),
            ("Channel<Int>", "SendChannel<*>"),
            ("Channel<Int>", "SendChannel<Int>?"),
            ("Channel<Int>?", "SendChannel<Int>?"),
        ] : [
            ("Channel<String>", "SendChannel<Any>"),
            ("Channel<Int>", "SendChannel<String>"),
            ("Channel<Int>?", "SendChannel<Int>"),
            ("SendChannel<Int>", "Channel<Int>"),
            ("Channel<String>", "Channel<Any>"),
        ]
        let source = "import kotlinx.coroutines.channels.*\n" + pairs.enumerated().map { index, pair in
            "fun convert\(index)(channel: \(pair.0)): \(pair.1) = channel"
        }.joined(separator: "\n")
        let ctx = try semaContext(from: source, expecting: valid ? [] : [.error("KSWIFTK-SEMA-0469", count: pairs.count)], includeStdlib: true)
        let errors = ctx.errorDiagnostics
        if valid {
            #expect(errors.isEmpty, "\(errors)")
        } else {
            #expect(errors.count == pairs.count, "\(errors)")
            #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0469" }, "\(errors)")
        }
    }
}

@Suite
struct ReceiveChannelAliasSourceOwnershipTests {
    @Test(arguments: [false, true])
    func compatibilityAliasPreservesChannelTypeAndOwnsSourceWhenPresent(authored: Bool) throws {
        let source = """
            import kotlinx.coroutines.channels.Channel
            import kotlinx.coroutines.channels.ReceiveChannel
            fun asChannel(value: ReceiveChannel<String?>): Channel<String?> = value
            fun asAlias(value: Channel<Int>): ReceiveChannel<Int> = value
            suspend fun read(value: ReceiveChannel<String?>): String? = value.receive()
            suspend fun safe(value: ReceiveChannel<Int>?): Int? = value?.receive()
            class Local { fun receive(): String = "local" }
            fun ordinary(value: Local): String = value.receive()
            """
        let catalogPath = "kotlinx/coroutines/channels/ReceiveChannel.kt"
        let ctx = try kirContext(from: source, bundledStdlibFiles: authored ? [catalogPath] : [])
        let sema = try #require(ctx.sema)
        let package = ["kotlinx", "coroutines", "channels"].map(ctx.interner.intern)
        let fqName = package + [ctx.interner.intern("ReceiveChannel")]
        let aliases = sema.symbols.lookupAll(fqName: fqName)
        try #require(aliases.count == 1)
        let alias = try #require(aliases.first)
        let info = try #require(sema.symbols.symbol(alias))
        #expect(info.kind == .typeAlias)
        #expect(info.flags.contains(.synthetic) != authored)
        #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) }
            == (authored ? "__bundled_" + catalogPath : nil))
        let parameters = sema.symbols.typeAliasTypeParameters(for: alias)
        try #require(parameters.count == 1)
        let parameter = try #require(parameters.first)
        let channel = try #require(sema.symbols.lookupNominal(fqName: package + [ctx.interner.intern("Channel")]))
        let underlying = try #require(sema.symbols.typeAliasUnderlyingType(for: alias))
        #expect(underlying == sema.types.make(.classType(ClassType(
            classSymbol: channel,
            args: [.invariant(sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull))))],
            nullability: .nonNull
        ))))
        let ast = try #require(ctx.ast)
        let path = try #require(ctx.options.inputs.first)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ctx.interner.resolve(name) == "receive"
            default: return false
            }
        }
        #expect(calls.count == 3)
        let chosen = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        // The declaration-free Channel compatibility path may defer receive
        // selection to KIR. Require actual result types and the same checked
        // physical calls rather than assuming an ordinary Sema binding.
        #expect(Set(calls.compactMap { sema.bindings.exprType(for: $0) }) == [
            sema.types.makeNullable(sema.types.stringType),
            sema.types.makeNullable(sema.types.intType),
            sema.types.stringType,
        ])
        #expect(chosen.contains { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) == ["Local", "receive"] })
        try LoweringPhase().run(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let kir = try #require(ctx.kir)
        let receives = kir.arena.declarations.flatMap { declaration -> [KIRInstruction] in
            guard case let .function(function) = declaration else { return [] }
            return function.body
        }.compactMap { instruction -> (Int, Bool)? in
            guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                  ctx.interner.resolve(callee) == "kk_channel_receive" else { return nil }
            return (arguments.count, canThrow)
        }
        #expect(receives.count == 2)
        #expect(receives.allSatisfy { ($0.0 == 1 || $0.0 == 2) && $0.1 })

        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "KSwiftKStdlib",
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false,
            includeSyntheticNominalAnchors: true, includePrecomputedStdlibSynthesis: true
        ).filter { $0.fqName == "kotlinx.coroutines.channels.ReceiveChannel" }
        try #require(records.count == 1)
        let record = try #require(records.first)
        #expect(record.kind == .typeAlias)
        #expect(record.typeSignature?.contains("kotlinx.coroutines.channels.Channel") == true)
        #expect(MetadataDecoder().decode(encoder.serializeCompactIndexed(records)).first?.typeSignature == record.typeSignature)
    }
}
