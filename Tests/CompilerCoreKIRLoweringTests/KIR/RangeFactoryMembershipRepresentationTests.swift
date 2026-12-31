#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FloatingPointRangeContainsTests {
    @Test
    func selectedSamePackageSourceExtensionOwnsMarkedRangeContains() throws {
        let ctx = makeContextFromSource("""
        package kotlin.ranges
        interface ClosedFloatingPointRange<T> {
            fun contains(value: T): Boolean
            fun isEmpty(): Boolean
        }
        fun ClosedFloatingPointRange<Double>.contains(word: String): String = word
        fun direct(): String = (1.0..2.0).contains("own")
        fun stored(): String {
            val r = 1.0..2.0
            return r.contains("own")
        }
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let extensionSymbol = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "ranges", "contains"].map(ctx.interner.intern)
        ))
        let declaration = try #require(sema.symbols.symbol(extensionSymbol))
        let signature = try #require(sema.symbols.functionSignature(for: extensionSymbol))
        let declarationSite = try #require(declaration.declSite)
        #expect(ctx.sourceManager.origin(of: declarationSite.start.file) == .user)
        #expect(signature.parameterTypes == [sema.types.stringType])
        #expect(signature.returnType == sema.types.stringType)
        for name in ["direct", "stored"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(to: extensionSymbol, in: body).first)
            #expect(call.arguments.count == 2)
            #expect(kirCalls(to: extensionSymbol, in: body).count == 1)
            let result = try #require(call.result)
            #expect(body.contains { instruction in
                if case let .returnValue(value) = instruction { return value == result }
                return false
            })
        }
    }

    @Test
    func directFloatRangePromotesBoundsForInclusiveEnd() throws {
        let ctx = makeContextFromSource("""
        fun inclusive(x: Double): Boolean = x in 0.0f..1.0f
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        let inclusiveBody = try findKIRFunctionBody(named: "inclusive", in: module, interner: ctx.interner)
        let inclusiveCallees = extractCallees(from: inclusiveBody, interner: ctx.interner)
        #expect(kirCalls(to: .doubleToFloat, in: inclusiveBody, interner: ctx.interner).isEmpty)
        #expect(!inclusiveCallees.contains(runtimeCallee(.floatRangeContains)), "got: \(inclusiveCallees)")
        let inclusiveOps = binaryOperators(in: inclusiveBody)
        #expect(inclusiveOps.filter { $0 == .lessOrEqual }.count == 2, "got: \(inclusiveOps)")
        #expect(!inclusiveOps.contains(.lessThan), "got: \(inclusiveOps)")
    }

    @Test
    func rangeMembershipDoesNotUseTheWrongPrecisionConversions() throws {
        let ctx = makeContextFromSource("""
        fun stored(x: Double): Boolean {
            val range = 0.0f..1.0f
            return x in range
        }
        fun floatDirect(x: Float): Boolean = x in 0.0f..1.0f
        fun doubleDirect(x: Double): Boolean = x in 0.0..1.0
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)

        let interner = ctx.interner
        let checks: [(function: String, prohibited: [KIRRuntimeFunction])] = [
            ("stored", [.floatRangeStart]),
            ("floatDirect", [.doubleToFloat, .floatToDoubleBits]),
            ("doubleDirect", [.floatToDoubleBits]),
        ]
        for check in checks {
            let body = try findKIRFunctionBody(named: check.function, in: module, interner: interner)
            for prohibited in check.prohibited {
                #expect(kirCalls(to: prohibited, in: body, interner: interner).isEmpty,
                        "Unexpected precision bridge in \(check.function)")
            }
        }
    }

    private func binaryOperators(in body: [KIRInstruction]) -> [KIRBinaryOp] {
        body.compactMap { instruction in
            guard case let .binary(op, _, _, _) = instruction else { return nil }
            return op
        }
    }
}
#endif

@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct RuntimeRangeFactoryTests {
    @Test
    func existingRangeFactoryABIAndLegacyResultConversionPolicyAreDistinct() throws {
        for factory in RuntimeRangeFactory.allCases {
            let abi = try #require(RuntimeABISpec.byName[factory.rawValue])
            #expect(abi.returnType == .intptr)
            #expect(abi.parameters.count == 2)
            #expect(!abi.isThrowing)
        }
        let legacy = Set(RuntimeRangeFactory.allCases.filter(\.suppressesLegacyResultConversion))
        #expect(legacy == Set([.intOpen, .longOpen, .charOpen, .uintOpen]))
        #expect(RuntimeRangeFactory.ulongOpen.nominalClassName == "ULongRange")
        #expect(!RuntimeRangeFactory.ulongOpen.suppressesLegacyResultConversion)
        #expect(RuntimeRangeFactory.doubleOpen.nominalClassName == nil)
        #expect(RuntimeRangeFactory(rawValue: "__kk_range_first") == nil)
    }

    @Test func rangeBoxOwnerKeepsBothNameAndFQNameFallbacks() {
        let names = ["IntRange", "LongRange", "CharRange", "UIntRange", "ULongRange",
                     "IntProgression", "LongProgression", "CharProgression", "UIntProgression", "ULongProgression"]
        let controls = names.flatMap { name in
            [(name, ["kotlin", "ranges", name], true), ("Other", ["kotlin", "ranges", name], true),
             (name, ["kotlin", "ranges", "Other"], true), (name, ["user", "ranges", name], false)]
        } + [("ClosedRange", ["kotlin", "ranges", "ClosedRange"], false),
             ("Other", ["kotlin", "ranges", "Other"], false), ("IntRange", ["kotlin", "IntRange"], false),
             ("IntRange", ["kotlin", "ranges", "nested", "IntRange"], false)]
        for (name, fqName, direct) in controls {
            let f = makeKIRDirectLoweringFixture()
            let owner = f.symbols.define(kind: .class, name: f.interner.intern(name),
                fqName: fqName.map(f.interner.intern), declSite: nil, visibility: .public, flags: [.openType])
            let method = defineSemanticSymbol(in: f, kind: .function, fqName: fqName + ["member"])
            f.symbols.setParentSymbol(owner, for: method)
            f.symbols.setFunctionSignature(FunctionSignature(parameterTypes: [], returnType: f.types.unitType), for: method)
            f.symbols.setNominalLayout(NominalLayout(objectHeaderWords: 2, instanceFieldCount: 0, instanceSizeWords: 2,
                vtableSlots: [method: 3], itableSlots: [:], superClass: nil), for: owner)
            let dispatch = resolveVirtualDispatchKind(callee: method, receiverTypeID: nil, sema: f.sema, interner: f.interner)
            #expect(dispatch == (direct ? nil : .vtable(slot: 3)), "\(name): \(fqName)")
        }
    }

    @Test
    func rawClosedAndOpenRangeFactoriesKeepResultAndNominalRegistration() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let intRange = defineSemanticSymbol(in: fixture, kind: .class, fqName: ["kotlin", "ranges", "IntRange"])
        let sourceRange = makeRange()
        let lhs = appendTypedExpr(.intLiteral(1, sourceRange), type: fixture.types.intType, fixture: fixture)
        let rhs = appendTypedExpr(.intLiteral(4, sourceRange), type: fixture.types.intType, fixture: fixture)
        let cases: [(BinaryOp, RuntimeRangeFactory)] = [(.rangeTo, .intClosed), (.rangeUntil, .intOpen)]
        for (op, factory) in cases {
            let expr = appendTypedExpr(
                .binary(op: op, lhs: lhs, rhs: rhs, range: sourceRange),
                type: fixture.types.intType, fixture: fixture
            )
            var body = KIRLoweringEmitContext()
            let result = fixture.driver.callLowerer.lowerBinaryExpr(
                expr, op: op, lhs: lhs, rhs: rhs, shared: fixture.makeShared(), emit: &body
            )
            let calls = kirCalls(in: body.instructions).filter {
                $0.callee == fixture.interner.intern(factory.rawValue)
            }
            try #require(calls.count == 1)
            #expect(calls[0].arguments.count == 2)
            #expect(calls[0].result == result)
            #expect(!calls[0].canThrow)
            let type = try #require(fixture.kirArena.exprType(result))
            #expect(fixture.types.kind(of: type) == .classType(ClassType(
                classSymbol: intRange, args: [], nullability: .nonNull
            )))
        }
    }

    @Test
    func ordinaryUntilDeclarationsKeepNominalRangeResults() throws {
        let ctx = try kirContext(from: """
        fun ints(): IntRange = 1 until 4
        fun longs(): LongRange = 1L until 4L
        fun chars(): CharRange = 'a' until 'd'
        fun uints(): UIntRange = 1u until 4u
        fun ulongs(): ULongRange = 1uL until 4uL
        """, includeStdlib: true)
        let module = try #require(ctx.kir)
        let sema = try #require(ctx.sema)
        for (function, expectedClass) in [
            ("ints", "IntRange"), ("longs", "LongRange"), ("chars", "CharRange"),
            ("uints", "UIntRange"), ("ulongs", "ULongRange"),
        ] {
            let body = try findKIRFunctionBody(named: function, in: module, interner: ctx.interner)
            let call = try #require(kirCalls(in: body).first { call in
                guard let symbol = call.symbol else { return false }
                return sema.symbols.symbol(symbol)?.name == ctx.interner.intern("until")
            })
            let symbol = try #require(call.symbol)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(RuntimeRangeFactory(rawValue: ctx.interner.resolve(call.callee)) == nil)
            let result = try #require(call.result)
            let type = try #require(module.arena.exprType(result))
            guard case let .classType(nominal) = sema.types.kind(of: type) else {
                Issue.record("Expected nominal range result for \(function), got \(sema.types.kind(of: type))")
                continue
            }
            #expect(sema.symbols.symbol(nominal.classSymbol)?.fqName
                == ["kotlin", "ranges", expectedClass].map(ctx.interner.intern))
        }
    }
}

@Suite
struct BootstrapRangeCallbackRepresentationTests {
    @Test
    func redundantSafeRangeSyntaxUsesTheSameUnboundReceiverRoute() throws {
        let ctx = try kirContext(from: """
        fun callbackFactory(): (Int) -> String = { "n$it" }
        fun factory(): List<String>? = (1..3)?.map(callbackFactory())
        fun opaque(callback: (Int) -> String): List<String>? = (1..3)?.map(callback)
        fun captured(s: String): List<String>? = (1..3)?.map { "$s$it" }
        fun toText(n: Int): String = "n$n"
        fun reference(): List<String>? = (1..3)?.map(::toText)
        fun longOpaque(callback: (Long) -> String): List<String>? = (1L..3L)?.map(callback)
        fun charOpaque(callback: (Char) -> String): List<String>? = ('a'..'c')?.map(callback)
        fun counted(): Int? = (1..3)?.count()
        class Box { fun map(callback: (Int) -> String): String = callback(8) }
        fun ordinary(x: Box?, callback: (Int) -> String): String? = x?.map(callback)
        fun primitive(n: Int?): String? = n?.toString()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for name in ["factory", "opaque", "captured", "reference", "longOpaque", "charOpaque"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            let mapped = try #require(calls.first {
                let callee = ctx.interner.resolve($0.callee)
                return callee == "__kk_range_map" || callee == "__kk_long_range_map"
            })
            let receiverCheck = body.firstIndex {
                if case .jumpIfNotNull = $0 { return true }
                return false
            }
            if name == "longOpaque" {
                // The non-null Long range constructor needs no redundant
                // null guard; evaluation must still precede the callback.
                let range = try #require(calls.first {
                    ctx.interner.resolve($0.callee) == "__kk_long_rangeTo"
                })
                #expect(range.index < mapped.index)
            } else {
                let check = try #require(receiverCheck, "\(name)")
                #expect(check < mapped.index)
            }
            let abi = try #require(RuntimeABISpec.byName[ctx.interner.resolve(mapped.callee)])
            try #require(mapped.arguments.count == abi.parameters.count - 1)
            if name == "factory" {
                let factory = calls.filter { ctx.interner.resolve($0.callee) == "callbackFactory" }
                try #require(factory.count == 1)
                let check = try #require(receiverCheck)
                #expect(check < factory[0].index && factory[0].index < mapped.index)
            }
        }
        let ordinary = try findKIRFunctionBody(named: "ordinary", in: module, interner: ctx.interner)
        #expect(!kirCalls(in: ordinary).contains { ctx.interner.resolve($0.callee) == "__kk_range_map" })
        let primitive = try findKIRFunctionBody(named: "primitive", in: module, interner: ctx.interner)
        #expect(!kirCalls(in: primitive).contains { ctx.interner.resolve($0.callee).hasPrefix("__kk_range_") })
    }

    @Test
    func declaredRuntimeCallbackShapeNormalizesOpaqueAndKnownValues() throws {
        let ctx = try kirContext(from: """
        fun callbackFactory(): (Int) -> String = { "n$it" }
        fun factory(): List<String> = (1..3).map(callbackFactory())
        fun opaque(callback: (Int) -> String): List<String> = (1..3).map(callback)
        fun captured(s: String): List<String> = (1..3).map { "$s$it" }
        fun toText(n: Int): String = "n$n"
        fun reference(): List<String> = (1..3).map(::toText)
        fun longOpaque(callback: (Long) -> String): List<String> = (1L..3L).map(callback)
        fun charOpaque(callback: (Char) -> String): List<String> = ('a'..'c').map(callback)
        fun folded() = (1..3).fold(0) { _, n -> n }
        fun counted(): Int = (1..3).count()
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        for name in ["factory", "opaque", "captured", "reference", "longOpaque", "charOpaque"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = kirCalls(in: body)
            let rangeCalls = calls.filter {
                let callee = ctx.interner.resolve($0.callee)
                return callee == "__kk_range_map" || callee == "__kk_long_range_map"
            }
            #expect(rangeCalls.count == 1, "\(name)")
            let call = try #require(rangeCalls.first)
            let abi = try #require(RuntimeABISpec.byName[ctx.interner.resolve(call.callee)])
            try #require(call.arguments.count == abi.parameters.count - 1, "\(name)")
            #expect(call.canThrow)
            if name == "factory" || name.lowercased().contains("opaque") {
                let pointer = try #require(calls.first {
                    ctx.interner.resolve($0.callee) == "kk_function_value_fn_ptr"
                }?.result)
                let environment = try #require(calls.first {
                    ctx.interner.resolve($0.callee) == "kk_function_value_closure_raw"
                }?.result)
                #expect(call.arguments[1] == pointer)
                #expect(call.arguments[2] == environment)
            }
            if name == "factory" {
                #expect(calls.filter { ctx.interner.resolve($0.callee) == "callbackFactory" }.count == 1)
            }
        }
        let fold = try findKIRFunctionBody(named: "folded", in: module, interner: ctx.interner)
        #expect(kirCalls(in: fold).contains {
            ctx.interner.resolve($0.callee) == "fold" && $0.arguments.count == 4
        })
        let count = try findKIRFunctionBody(named: "counted", in: module, interner: ctx.interner)
        #expect(kirCalls(in: count).contains {
            ctx.interner.resolve($0.callee) == "__kk_range_count" && $0.arguments.count == 1
        })
    }
}

@Suite
struct NominalRangePropertyOwnershipTests {
    @Test
    func selectedUserNominalRangeGetterOwnsUnmarkedObject() throws {
        let ctx = makeContextFromSource("""
        package kotlin.ranges
        class IntRange(val seed: Int) {
            val first: Int get() = seed + 17
            val last: Int get() = seed + 23
            val step: Int get() = seed + 31
        }
        fun typed(r: IntRange): Int = r.first + r.last + r.step
        fun constructed(): Int = IntRange(5).first
        fun safe(r: IntRange?): Int? = r?.last
        """, includeStdlib: false)
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let checks = [("typed", ["first", "last", "step"]), ("constructed", ["first"]), ("safe", ["last"])]
        for (name, properties) in checks {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            for propertyName in properties {
                let property = try #require(sema.symbols.lookup(
                    fqName: ["kotlin", "ranges", "IntRange", propertyName].map(ctx.interner.intern)
                ))
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let call = try #require(kirCalls(to: getter, in: body).first)
                #expect(call.arguments.count == 1)
                #expect(kirCalls(to: getter, in: body).count == 1)
            }
        }
    }
}
