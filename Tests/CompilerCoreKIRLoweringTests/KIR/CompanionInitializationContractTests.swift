@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompanionConstructorInitializationTests {
    @Test
    func singletonAndCompanionKeepPropertyDelegateAndInitBlockOrder() throws {
        let context = try kirContext(from: """
        class Delegate(private val value: Int) {
            operator fun getValue(thisRef: Any?, property: Any?): Int = value
        }
        fun plainFirst(): Int = 1
        fun plainMiddle(): Int = 2
        fun plainDelegate(): Int = 3
        fun plainLast(): Int = 4
        fun companionFirst(): Int = 5
        fun companionMiddle(): Int = 6
        fun companionDelegate(): Int = 7
        fun companionLast(): Int = 8
        enum class Choice(val code: Int) { A(7), B(8) }
        object Plain {
            val first = plainFirst()
            init { plainMiddle() }
            val delegated by Delegate(plainDelegate())
            val last = plainLast()
        }
        class Holder {
            companion object {
                val first = companionFirst()
                init { companionMiddle() }
                val delegated by Delegate(companionDelegate())
                val last = companionLast()
            }
        }
        fun main() {
            val a = Plain.first + Plain.delegated + Plain.last
            val b = Holder.first + Holder.delegated + Holder.last
            val c = Choice.A.code
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let functions = findAllKIRFunctions(in: module)
        let sema = try #require(context.sema)
        let delegate = try #require(context.symbol("Delegate"))
        let property = try #require(sema.symbols.lookup(fqName: [
            context.interner.intern("Delegate"), context.interner.intern("value"),
        ]))
        let target = sema.symbols.backingFieldSymbol(for: property) ?? property
        let offset = try #require(sema.symbols.nominalLayout(for: delegate)?.fieldOffsets[target])
        let constructor = try #require(functions.first {
            sema.symbols.symbol($0.symbol)?.kind == .constructor
                && sema.symbols.parentSymbol(for: $0.symbol) == delegate
        })
        let signature = try #require(sema.symbols.functionSignature(for: constructor.symbol))
        let parameter = try #require(signature.valueParameterSymbols.first)
        let index = try #require(constructor.body.indices.dropLast(2).first { index in
            guard case let .constValue(value, .symbolRef(symbol)) = constructor.body[index],
                  symbol == parameter,
                  case let .constValue(offsetExpr, .intLiteral(bits)) = constructor.body[index + 1],
                  bits == Int64(offset),
                  case let .call(_, _, args, _, canThrow, _, _, _) = constructor.body[index + 2]
            else { return false }
            return !canThrow && args.count == 3 && args[1] == offsetExpr && args[2] == value
        })
        if case let .constValue(value, _) = constructor.body[index],
           case let .constValue(offsetExpr, _) = constructor.body[index + 1] {
            #expect(module.arena.expr(value) == .symbolRef(parameter))
            #expect(module.arena.exprType(value) == sema.types.intType)
            #expect(module.arena.expr(offsetExpr) == .intLiteral(Int64(offset)))
            #expect(module.arena.exprType(offsetExpr) == sema.types.intType)
            #expect(offsetExpr != value)
            #expect(constructor.instructionLocations[index] == constructor.instructionLocations[index + 1])
        }
        for prefix in ["plain", "companion"] {
            let names = ["First", "Middle", "Delegate", "Last"].map { prefix + $0 }
            let symbols = try names.map { try #require(context.symbol($0)) }
            let initializer = try #require(functions.first { function in
                kirCalls(in: function.body).contains { $0.symbol == symbols[0] }
            })
            let calls = kirCalls(in: initializer.body).filter { call in
                call.symbol.map { symbols.contains($0) } ?? false
            }
            #expect(calls.compactMap(\.symbol) == symbols)
            try #require(calls.count == 4)
            if prefix == "companion" {
                let sema = try #require(context.sema)
                let holder = try #require(context.symbol("Holder"))
                let companion = try #require(sema.symbols.companionObjectSymbol(for: holder))
                let receivers = initializer.body.prefix(calls[0].index).compactMap { instruction -> KIRExprID? in
                    guard case let .loadGlobal(value, symbol) = instruction, symbol == companion else { return nil }
                    return value
                }
                let receiver = try #require(receivers.first)
                #expect(module.arena.expr(receiver) == .symbolRef(companion))
            }
            let firstResult = try #require(calls[0].result)
            let lastResult = try #require(calls[3].result)
            func stores(_ value: KIRExprID, after call: Int, before limit: Int) -> Bool {
                initializer.body[(call + 1)..<limit].contains { instruction in
                    if case let .storeGlobal(stored, _) = instruction { return stored == value }
                    return false
                }
            }
            #expect(stores(firstResult, after: calls[0].index, before: calls[1].index))
            #expect(stores(lastResult, after: calls[3].index, before: initializer.body.count))
        }

        let constantSema = try #require(context.sema)
        let intType = constantSema.types.intType
        let plain = try #require(context.symbol("Plain"))
        let allocationBody = try #require(functions.first { function in
            function.body.contains { instruction in
                if case let .storeGlobal(_, symbol) = instruction { return symbol == plain }
                return false
            }
        })
        let allocation = try #require(kirCalls(in: allocationBody.body).first)
        try #require(allocation.arguments.count == 2 && allocation.index >= 2)
        for (offset, argument) in allocation.arguments.enumerated() {
            let index = allocation.index - 2 + offset
            guard case let .constValue(result, .intLiteral(bits)) = allocationBody.body[index] else {
                Issue.record("Expected object allocation constant")
                return
            }
            #expect(result == argument && module.arena.expr(result) == .intLiteral(bits))
            #expect(module.arena.exprType(result) == intType)
        }
        #expect(allocation.arguments[1] != allocation.arguments[0])

        let getterName = context.interner.intern(EnumPropertyHelperNames.getterPrefix + "code")
        let getter = try #require(functions.first { $0.name == getterName })
        var ordinals: [Int64] = []
        for (index, instruction) in getter.body.enumerated() {
            guard case let .jumpIfEqual(_, rhs, _) = instruction else { continue }
            guard index > 0, case let .constValue(result, .intLiteral(ordinal)) = getter.body[index - 1] else {
                Issue.record("Expected adjacent enum ordinal constant")
                return
            }
            #expect(rhs == result && module.arena.expr(rhs) == .intLiteral(ordinal))
            #expect(module.arena.exprType(rhs) == intType)
            ordinals.append(ordinal)
        }
        #expect(ordinals == [0, 1])
    }

    @Test(arguments: [false, true], [false, true])
    func guardPreservesConstructorArgumentEvaluationOrder(
        qualified: Bool,
        hasInlineArgument: Bool
    ) throws {
        let subject = """
        class Subject(first: Int, second: Int, last: Int) {
            companion object { init { record(4) } }
            init { record(5) }
        }
        """
        let target = qualified ? "Outer.Subject" : "Subject"
        let second = hasInlineArgument ? "inlineSecond" : "regularSecond"
        let context = try kirContext(from: """
        var state = 0
        fun record(value: Int): Int { state = state * 10 + value; return value }
        fun first(): Int = record(1)
        inline fun inlineSecond(block: () -> Int): Int = block()
        fun regularSecond(block: () -> Int): Int = block()
        fun last(): Int = record(3)
        \(qualified ? "class Outer { \(subject) }" : subject)
        fun main() { \(target)(first(), \(second) { record(2) }, last()) }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: context.interner)
        let calls = extractCallees(from: body, interner: context.interner)
        let guardCall = try #require(calls.first { $0.hasPrefix("__companion_lazy_init_") })
        let relevantCalls = calls.filter { [guardCall, "first", second, "last"].contains($0) }
        let arguments = ["first", second, "last"]
        #expect(relevantCalls == (hasInlineArgument ? arguments + [guardCall] : [guardCall] + arguments))
    }

    @Test
    func blockOnlyConstructorUsesBlockGuard() throws {
        let context = try kirContext(from: """
        var state = 0
        fun argument(): Int { state = 1; return state }
        class BlockOnly(value: Int) {
            companion { val initialized = argument() }
        }
        class Plain(value: Int)
        fun blockOnly() { BlockOnly(argument()) }
        fun plain() { Plain(argument()) }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let blockCalls = try extractCallees(
            from: findKIRFunctionBody(named: "blockOnly", in: module, interner: context.interner),
            interner: context.interner
        )
        let guardCall = try #require(blockCalls.first { $0.hasPrefix("__object_lazy_init_") })
        #expect(blockCalls.filter { $0 == guardCall || $0 == "argument" } == [guardCall, "argument"])

        let plainCalls = try extractCallees(
            from: findKIRFunctionBody(named: "plain", in: module, interner: context.interner),
            interner: context.interner
        )
        #expect(!plainCalls.contains { $0.hasPrefix("__object_lazy_init_") || $0.hasPrefix("__companion_lazy_init_") })
    }
}

#if canImport(Testing)
@Suite
struct SyntheticCompanionInitializationTests {
    private func defineCompanion(
        in fixture: KIRDirectLoweringFixture,
        ownerName: String,
        ownerKind: SymbolKind = .class,
        companionKind: SymbolKind = .object,
        companionFlags: SymbolFlags = [.synthetic],
        registerCompanionEdge: Bool = true,
        externalLinkName: String? = nil
    ) -> SymbolID {
        let owner = defineSemanticSymbol(
            in: fixture,
            kind: ownerKind,
            fqName: ["pkg", ownerName]
        )
        let companion = defineSemanticSymbol(
            in: fixture,
            kind: companionKind,
            fqName: ["pkg", ownerName, "Companion"],
            flags: companionFlags
        )
        fixture.symbols.setParentSymbol(owner, for: companion)
        if registerCompanionEdge {
            fixture.symbols.setCompanionObjectSymbol(companion, for: owner)
        }
        if let externalLinkName {
            fixture.symbols.setExternalLinkName(externalLinkName, for: companion)
        }
        return companion
    }

    private func declarations(
        _ ids: [KIRDeclID],
        in arena: KIRArena
    ) -> [KIRDecl] {
        ids.compactMap { arena.decl($0) }
    }

    @Test
    func uninitializedHandlesFollowStorageOrderAndRespectOwnershipGates() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let symbols = fixture.symbols
        let first = defineCompanion(in: fixture, ownerName: "ZOwner")
        let existing = defineCompanion(in: fixture, ownerName: "MOwner", companionFlags: [.importedLibrary])
        let last = defineCompanion(in: fixture, ownerName: "AOwner")
        _ = defineCompanion(in: fixture, ownerName: "Plain", companionFlags: [])
        _ = defineCompanion(in: fixture, ownerName: "Expected", companionFlags: [.synthetic, .expectDeclaration])
        _ = defineCompanion(in: fixture, ownerName: "External", externalLinkName: "external_companion")
        _ = defineCompanion(in: fixture, ownerName: "NoEdge", registerCompanionEdge: false)
        _ = defineCompanion(in: fixture, ownerName: "WrongKind", companionKind: .field)
        let initialized = defineCompanion(in: fixture, ownerName: "Initialized")
        let ownerInitialized = defineCompanion(in: fixture, ownerName: "OwnerInitialized")
        let initializer = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["initializer"])
        symbols.setObjectInitializerSymbol(initializer, for: initialized)
        symbols.setCompanionObjectInitializerSymbol(initializer,
            for: try #require(symbols.parentSymbolIfKnown(for: ownerInitialized)))
        _ = fixture.kirArena.appendDecl(.global(KIRGlobal(symbol: existing, type: fixture.types.intType)))

        let ids = fixture.driver.synthesizeUninitializedCompanionHandles(shared: fixture.makeShared())
        let decls = declarations(ids, in: fixture.kirArena)
        #expect(decls.count == 5)
        let globals = decls.compactMap { decl -> SymbolID? in
            guard case let .global(global) = decl else { return nil }
            return global.symbol
        }
        let functions = decls.compactMap { decl -> KIRFunction? in
            guard case let .function(function) = decl else { return nil }
            return function
        }
        #expect(globals == [first, last])
        #expect(functions.count == 3)
        for (function, companion) in zip(functions, [first, existing, last]) {
            let owner = try #require(symbols.parentSymbolIfKnown(for: companion))
            #expect(function.name == fixture.interner.intern("__companion_init_\(owner.rawValue)_\(companion.rawValue)"))
            #expect(function.body.contains {
                guard case let .storeGlobal(_, symbol) = $0 else { return false }
                return symbol == companion
            })
        }
    }

    @Test
    func duplicateReferencesAreEmittedOnceInFQNameOrder() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let zCompanion = defineCompanion(in: fixture, ownerName: "ZOwner")
        let aCompanion = defineCompanion(in: fixture, ownerName: "AOwner", ownerKind: .interface)
        let mCompanion = defineCompanion(in: fixture, ownerName: "MEnum", ownerKind: .enumClass)
        let accentCompanion = defineCompanion(in: fixture, ownerName: "e\u{301}Owner")

        _ = fixture.kirArena.appendExpr(.symbolRef(accentCompanion), type: fixture.types.intType)
        _ = fixture.kirArena.appendExpr(.symbolRef(zCompanion), type: fixture.types.intType)
        _ = fixture.kirArena.appendExpr(.symbolRef(zCompanion), type: fixture.types.intType)
        _ = fixture.kirArena.appendExpr(.symbolRef(mCompanion), type: fixture.types.intType)
        _ = fixture.kirArena.appendExpr(.symbolRef(aCompanion), type: fixture.types.intType)

        let expectedCompanions = [aCompanion, mCompanion, zCompanion, accentCompanion]
        let plan = LeanParser.referencedSyntheticCompanionPlan(
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner
        )
        #expect(plan.map(\.symbol) == expectedCompanions)
        let allEmitNominalType = plan.allSatisfy(\.emitNominalType)
        #expect(allEmitNominalType)
        let declIDs = fixture.driver.synthesizeReferencedSyntheticCompanions(shared: fixture.makeShared())
        let decls = declarations(declIDs, in: fixture.kirArena)
        #expect(decls.count == expectedCompanions.count * 3)

        for (index, companion) in expectedCompanions.enumerated() {
            let base = index * 3
            guard case let .nominalType(nominal) = decls[base] else {
                Issue.record("expected nominal type at plan index \(base)")
                continue
            }
            #expect(nominal.symbol == companion)
            guard case let .global(global) = decls[base + 1] else {
                Issue.record("expected global at plan index \(base + 1)")
                continue
            }
            #expect(global.symbol == companion)
            guard case let .function(initializer) = decls[base + 2] else {
                Issue.record("expected initializer at plan index \(base + 2)")
                continue
            }
            #expect(initializer.name == fixture.interner.intern("__kk_synthetic_companion_init_\(companion.rawValue)"))
            #expect(initializer.body.contains {
                guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
                return fixture.interner.resolve(callee) == "kk_object_new"
            })
            #expect(initializer.body.contains {
                guard case let .storeGlobal(_, symbol) = $0 else { return false }
                return symbol == companion
            })
        }
    }

    @Test
    func ineligibleReferencesAreSkipped() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let missingParent = defineSemanticSymbol(
            in: fixture,
            kind: .object,
            fqName: ["pkg", "MissingParent", "Companion"],
            flags: [.synthetic]
        )
        let mismatched = defineCompanion(in: fixture, ownerName: "Mismatched", registerCompanionEdge: false)
        let edgeTarget = defineCompanion(in: fixture, ownerName: "EdgeTarget", registerCompanionEdge: false)
        if let mismatchedOwner = fixture.symbols.parentSymbolIfKnown(for: mismatched) {
            fixture.symbols.setCompanionObjectSymbol(edgeTarget, for: mismatchedOwner)
        }
        let candidates = [
            defineCompanion(in: fixture, ownerName: "Plain", companionFlags: []),
            defineCompanion(in: fixture, ownerName: "Expected", companionFlags: [.synthetic, .expectDeclaration]),
            defineCompanion(in: fixture, ownerName: "External", externalLinkName: "external_companion"),
            defineCompanion(in: fixture, ownerName: "MissingEdge", registerCompanionEdge: false),
            defineCompanion(in: fixture, ownerName: "WrongOwner", ownerKind: .object),
            defineCompanion(in: fixture, ownerName: "NonObject", companionKind: .field),
            missingParent,
            mismatched,
        ]
        for candidate in candidates {
            _ = fixture.kirArena.appendExpr(.symbolRef(candidate), type: fixture.types.intType)
        }

        #expect(LeanParser.referencedSyntheticCompanionPlan(
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner
        ).isEmpty)
        let declIDs = fixture.driver.synthesizeReferencedSyntheticCompanions(shared: fixture.makeShared())
        #expect(declIDs.isEmpty)
    }

    @Test
    func existingNominalIsReusedAndExistingGlobalSuppressesSynthesis() throws {
        let fixture = makeKIRDirectLoweringFixture()
        let reusedNominal = defineCompanion(in: fixture, ownerName: "ReusedNominal")
        let existingGlobal = defineCompanion(in: fixture, ownerName: "ExistingGlobal")

        _ = fixture.kirArena.appendDecl(.nominalType(KIRNominalType(symbol: reusedNominal)))
        _ = fixture.kirArena.appendDecl(.global(KIRGlobal(symbol: existingGlobal, type: fixture.types.intType)))
        _ = fixture.kirArena.appendExpr(.symbolRef(existingGlobal), type: fixture.types.intType)
        _ = fixture.kirArena.appendExpr(.symbolRef(reusedNominal), type: fixture.types.intType)

        let plan = LeanParser.referencedSyntheticCompanionPlan(
            sema: fixture.sema, arena: fixture.kirArena, interner: fixture.interner
        )
        #expect(plan == [.init(symbol: reusedNominal, emitNominalType: false)])
        let declIDs = fixture.driver.synthesizeReferencedSyntheticCompanions(shared: fixture.makeShared())
        let decls = declarations(declIDs, in: fixture.kirArena)
        #expect(decls.count == 2)
        #expect(!decls.contains {
            guard case let .nominalType(nominal) = $0 else { return false }
            return nominal.symbol == reusedNominal
        })
        guard case let .global(global)? = decls.first else {
            Issue.record("expected only the reused-nominal companion global")
            return
        }
        #expect(global.symbol == reusedNominal)
        guard case let .function(initializer)? = decls.last else {
            Issue.record("expected only the reused-nominal companion initializer")
            return
        }
        #expect(initializer.name == fixture.interner.intern("__kk_synthetic_companion_init_\(reusedNominal.rawValue)"))
    }

}
#endif
