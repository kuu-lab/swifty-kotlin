@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct RuntimeFactorySignatureTests {

    @Test
    func finalRuntimeFactoryNominalRequiresEveryOwnConstructorToBeAFactory() {
        let fixture = makeKIRDirectLoweringFixture()
        let lowerer = fixture.driver.callLowerer
        let symbols = fixture.symbols
        func owner(_ name: String, flags: SymbolFlags = []) -> SymbolID {
            defineSemanticSymbol(in: fixture, kind: .class, fqName: ["probe", name], flags: flags)
        }
        @discardableResult
        func constructor(_ owner: SymbolID, link: String?, parameters: [TypeID] = []) -> SymbolID {
            let ownerInfo = symbols.symbol(owner)!
            let ctor = symbols.define(kind: .constructor, name: fixture.interner.intern("<init>"),
                fqName: ownerInfo.fqName + [fixture.interner.intern("<init>")], declSite: nil, visibility: .public, flags: [])
            symbols.setParentSymbol(owner, for: ctor)
            symbols.setFunctionSignature(FunctionSignature(
                receiverType: nil, parameterTypes: parameters,
                returnType: fixture.types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
            ), for: ctor)
            if let link { symbols.setExternalLinkName(link, for: ctor) }
            return ctor
        }
        func classified(_ id: SymbolID) -> Bool {
            CallLowerer.isFinalRuntimeFactoryHandleNominal(id, sema: fixture.sema, interner: fixture.interner)
        }

        let unrelated = owner("UnrelatedFactory", flags: [.opaqueRuntimeHandle])
        // A deliberately marked arbitrary-name RuntimeABI factory proves that
        // this is not an arena name exception.
        constructor(unrelated, link: "kk_arena_new")
        #expect(classified(unrelated))
        constructor(unrelated, link: nil, parameters: [fixture.types.intType])
        #expect(!classified(unrelated))

        // Unmarked final factories may register nominal dispatch (ArrayDeque).
        let nominalFactory = owner("NominalFactory")
        let nominalCtor = constructor(nominalFactory, link: "__kk_arraydeque_new")
        #expect(lowerer.isRuntimeFactoryConstructor(nominalCtor, sema: fixture.sema))
        #expect(!classified(nominalFactory))

        let open = owner("OpenFactory", flags: [.opaqueRuntimeHandle, .openType])
        constructor(open, link: "kk_arena_new")
        #expect(!classified(open))
        let ordinary = owner("Ordinary")
        constructor(ordinary, link: nil)
        #expect(!classified(ordinary))
        let unknown = owner("Unknown", flags: [.opaqueRuntimeHandle])
        #expect(!classified(unknown))
        let invalidABI = owner("InvalidABI", flags: [.opaqueRuntimeHandle])
        constructor(invalidABI, link: "kk_arena_new", parameters: [fixture.types.intType])
        #expect(!classified(invalidABI))
    }

    @Test
    func lowererPreservesConstructorAndObjectReceiverPolicies() {
        let fixture = makeKIRDirectLoweringFixture()
        let lowerer = fixture.driver.callLowerer
        let owner = defineSemanticSymbol(in: fixture, kind: .object, fqName: ["Bridges"])
        let constructor = defineSemanticSymbol(in: fixture, kind: .constructor, fqName: ["Factory", "<init>"])
        let member = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["Bridges", "create"])
        fixture.symbols.setParentSymbol(owner, for: member)
        let string = fixture.types.stringType
        let closure = fixture.types.make(.functionType(FunctionType(
            params: [], returnType: fixture.types.anyType, isSuspend: false, nullability: .nullable
        )))

        func install(_ link: String, _ parameters: [TypeID], for symbol: SymbolID) {
            fixture.symbols.setExternalLinkName(link, for: symbol)
            fixture.symbols.setFunctionSignature(FunctionSignature(
                receiverType: nil, parameterTypes: parameters, returnType: fixture.types.anyType
            ), for: symbol)
        }

        install("__kk_regex_create_flat", [string], for: constructor)
        #expect(lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))
        install("__kk_locale_new_flat", [string], for: constructor)
        #expect(lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))
        install("__kk_regex_from_literal_flat", [string], for: constructor)
        #expect(!lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))
        install("__kk_atomicfu_current_parking_handle", [closure], for: constructor)
        #expect(lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))
        install("__kk_deep_recursive_function_new", [closure], for: constructor)
        #expect(lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))
        install("kk_abort_unreachable", [], for: constructor)
        #expect(!lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))
        install("kk_gc_collect", [fixture.types.intType], for: constructor)
        #expect(!lowerer.isRuntimeFactoryConstructor(constructor, sema: fixture.sema))

        install("__kk_regex_create_flat", [string], for: member)
        #expect(lowerer.runtimeExternalOmitsObjectReceiver(member, sema: fixture.sema))
        install("__kk_regex_from_literal_flat", [string], for: member)
        #expect(!lowerer.runtimeExternalOmitsObjectReceiver(member, sema: fixture.sema))
        install("__kk_atomicfu_current_parking_handle", [closure], for: member)
        #expect(lowerer.runtimeExternalOmitsObjectReceiver(member, sema: fixture.sema))
        install("kk_abort_unreachable", [], for: member)
        #expect(lowerer.runtimeExternalOmitsObjectReceiver(member, sema: fixture.sema))
        install("__kk_deep_recursive_function_new", [closure], for: member)
        #expect(!lowerer.runtimeExternalOmitsObjectReceiver(member, sema: fixture.sema))
        #expect(!lowerer.runtimeExternalOmitsObjectReceiver(constructor, sema: fixture.sema))
    }

    @Test(arguments: ["list", "primitive", "reference", "missing", "nonVararg", "bridgeWithoutList"])
    func defaultStubVarargSlotKeepsSelectedStorageAndForwarding(route: String) throws {
        let f = makeKIRDirectLoweringFixture()
        let function = defineSemanticSymbol(in: f, kind: .function, fqName: ["probe"])
        let parameter = defineSemanticSymbol(in: f, kind: .valueParameter, fqName: ["probe", "values"])
        let input = route == "primitive" ? f.types.intType : f.types.stringType
        var expected = input
        if route == "primitive" || route == "list" || route == "bridgeWithoutList" {
            f.symbols.setExternalLinkName("external_probe", for: function)
        }
        if route == "primitive" {
            _ = defineSemanticSymbol(in: f, kind: .interface, fqName: ["kotlin", "collections", "List"])
            _ = defineSemanticSymbol(in: f, kind: .class, fqName: ["kotlin", "Array"])
            let array = defineSemanticSymbol(in: f, kind: .class, fqName: ["kotlin", "IntArray"])
            expected = f.types.make(.classType(ClassType(classSymbol: array)))
        } else if route == "reference" || route == "nonVararg" || route == "bridgeWithoutList" {
            let array = defineSemanticSymbol(in: f, kind: .class, fqName: ["kotlin", "Array"])
            if route != "nonVararg" { expected = f.types.make(.classType(ClassType(classSymbol: array, args: [.out(input)]))) }
        } else if route == "list" {
            _ = defineSemanticSymbol(in: f, kind: .class, fqName: ["kotlin", "Array"])
            let list = defineSemanticSymbol(in: f, kind: .interface, fqName: ["kotlin", "collections", "List"])
            expected = f.types.make(.classType(ClassType(classSymbol: list, args: [.invariant(input)])))
        }
        let signature = FunctionSignature(parameterTypes: [input], returnType: f.types.unitType,
            valueParameterSymbols: [parameter], valueParameterIsVararg: route == "nonVararg" ? [] : [true])
        f.symbols.setFunctionSignature(signature, for: function)
        let id = f.driver.callSupportLowerer.generateDefaultStubFunction(originalSymbol: function,
            originalName: f.interner.intern("probe"), signature: signature, defaultExpressions: [],
            ast: f.ast, sema: f.sema, arena: f.kirArena, interner: f.interner, propertyConstantInitializers: [:])
        guard case let .function(stub)? = f.kirArena.decl(id) else { Issue.record("Expected a default stub"); return }
        let slot = try #require(stub.params.first)
        #expect(slot.symbol == parameter && slot.type == expected)
        let call = try #require(kirCalls(in: stub.body).first { $0.symbol == function })
        let argument = try #require(call.arguments.first)
        #expect(call.arguments.count == 1 && f.kirArena.exprType(argument) == expected)
        #expect(f.kirArena.expr(argument) == .symbolRef(parameter))
    }

    @Test
    func emittedCallsOmitOnlyTheReceiversAbsentFromTheABI() throws {
        let context = try semaContext(from: """
        class Factory(val pattern: String)

        object Bridge {
            fun withoutReceiver(pattern: String): String = pattern
            fun withReceiver(pattern: String): String = pattern
        }

        fun construct(pattern: String): Factory = Factory(pattern)
        fun omitReceiver(pattern: String): String = Bridge.withoutReceiver(pattern)
        fun retainReceiver(pattern: String): String = Bridge.withReceiver(pattern)
        """, includeStdlib: false)
        let symbols = try #require(context.sema?.symbols)
        func setRuntimeLink(_ link: String, for name: [String]) throws {
            let symbol = try #require(symbols.lookup(fqName: name.map(context.interner.intern)))
            symbols.setExternalLinkName(link, for: symbol)
        }
        try setRuntimeLink("__kk_regex_create_flat", for: ["Factory", "<init>"])
        try setRuntimeLink("__kk_string_first_flat", for: ["Bridge", "withoutReceiver"])
        try setRuntimeLink("__kk_regex_from_literal_flat", for: ["Bridge", "withReceiver"])
        try BuildKIRPhase().run(context)
        let arena = try #require(context.kir?.arena)
        func call(in functionName: String, to link: String) throws -> KIRCallSite {
            let function = try #require(arena.declarations.compactMap { declaration -> KIRFunction? in
                guard case let .function(function) = declaration,
                      context.interner.resolve(function.name) == functionName
                else { return nil }
                return function
            }.first)
            return try #require(kirCalls(in: function.body).first {
                context.interner.resolve($0.callee) == link
            })
        }
        let constructor = try call(in: "construct", to: "__kk_regex_create_flat")
        let withoutReceiver = try call(in: "omitReceiver", to: "__kk_string_first_flat")
        let withReceiver = try call(in: "retainReceiver", to: "__kk_regex_from_literal_flat")
        #expect(constructor.arguments.count == 1)
        #expect(withoutReceiver.arguments.count == 1)
        #expect(withReceiver.arguments.count == 2)
    }

}

#if canImport(Testing)
@Suite
struct RuntimeBuiltinCalleePlannerTests {
    private func loweredCallee(
        _ name: String,
        argumentCount: Int,
        argumentTypes: [TypeID],
        fixture: KIRDirectLoweringFixture
    ) -> String? {
        let result = fixture.driver.callSupportLowerer.loweredRuntimeBuiltinCallee(
            for: fixture.interner.intern(name),
            argumentCount: argumentCount,
            argumentTypes: argumentTypes,
            interner: fixture.interner,
            types: fixture.types,
            knownNames: KnownCompilerNames(interner: fixture.interner)
        )
        return result.map(fixture.interner.resolve)
    }

    @Test
    func routesBuiltinFamiliesByArityAndArgumentTypes() throws {
        let fixture = makeKIRDirectLoweringFixture()
        fixture.types.symbolTable = fixture.symbols

        #expect(loweredCallee("IntArray", argumentCount: 1, argumentTypes: [fixture.types.intType], fixture: fixture) == "kk_array_new")
        #expect(loweredCallee("IntArray", argumentCount: 2, argumentTypes: [fixture.types.intType, fixture.types.intType], fixture: fixture) == nil)
        #expect(loweredCallee("Regex", argumentCount: 1, argumentTypes: [fixture.types.stringType], fixture: fixture) == "__kk_regex_create_flat")
        #expect(loweredCallee("Regex", argumentCount: 0, argumentTypes: [], fixture: fixture) == nil)
        #expect(loweredCallee("Regex", argumentCount: 3, argumentTypes: [fixture.types.stringType, fixture.types.intType, fixture.types.intType], fixture: fixture) == nil)

        let optionResult = loweredCallee(
            "Regex",
            argumentCount: 2,
            argumentTypes: [fixture.types.stringType, fixture.types.anyType],
            fixture: fixture
        )
        #expect(optionResult == "__kk_regex_create_with_option_flat")

        let setSymbol = fixture.symbols.define(
            kind: .class,
            name: fixture.interner.intern("Set"),
            fqName: ["kotlin", "collections", "Set"].map(fixture.interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        let setType = fixture.types.make(.classType(ClassType(
            classSymbol: setSymbol,
            args: [],
            nullability: .nonNull
        )))
        #expect(loweredCallee("Regex", argumentCount: 2, argumentTypes: [fixture.types.stringType, setType], fixture: fixture) == "__kk_regex_create_with_options_flat")

        // StringBuilder is a pure-Kotlin stdlib class: its constructors go
        // through regular object construction, never a runtime factory.
        #expect(loweredCallee("StringBuilder", argumentCount: 0, argumentTypes: [], fixture: fixture) == nil)
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [fixture.types.stringType], fixture: fixture) == nil)
        #expect(loweredCallee("StringBuilder", argumentCount: 1, argumentTypes: [fixture.types.intType], fixture: fixture) == nil)
        #expect(LeanRuntimeBuiltinCalleePlanner.decision(
            calleeKind: .other, argumentCount: 1,
            firstArgumentKind: .charSequence, secondArgumentKind: .unresolved
        ) == .noRewrite)
        #expect(LeanRuntimeBuiltinCalleePlanner.decision(
            calleeKind: .regex, argumentCount: 1,
            firstArgumentKind: .charSequence, secondArgumentKind: .unresolved
        ) == .regexPattern)
    }

    @Test
    func routesCharSequenceAndDoesNotRewriteResolvedUserFunctionCalls() throws {
        let context = try kirContext(from: """
        fun Regex(seed: Int): String = "user:$seed"

        fun main() {
            IntArray(2)
            Regex("a")
            Regex("a", RegexOption.IGNORE_CASE)
            Regex("a", setOf(RegexOption.IGNORE_CASE))
            StringBuilder("text")
            val sequence: CharSequence = "sequence"
            StringBuilder(sequence)
            StringBuilder(2)
            Regex(7)
        }
        """, includeStdlib: true)
        let module = try #require(context.kir)
        let functions = findAllKIRFunctions(in: module)
        let mainFunction = try #require(
            functions.first { context.interner.resolve($0.name) == "main" }
        )
        let userRegexFunction = try #require(
            functions.first { context.interner.resolve($0.name) == "Regex" && $0.params.count == 1 }
        )
        let callees = extractCallees(from: mainFunction.body, interner: context.interner)
        #expect(!callees.contains { $0.hasPrefix("__kk_string_builder_") })

        let callsResolvedRegex = mainFunction.body.contains { instruction in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  symbol == userRegexFunction.symbol,
                  arguments.count == 1
            else {
                return false
            }
            return context.interner.resolve(callee) != "__kk_regex_create_flat"
        }
        #expect(callsResolvedRegex)
    }
}
#endif
