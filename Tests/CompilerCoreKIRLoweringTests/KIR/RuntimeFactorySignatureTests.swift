@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct RuntimeFactorySignatureTests {
    @Test
    func validatesFunctionPairsAndFlatStringGroups() {
        let word = RuntimeABIParameter(name: "value", type: .intptr)
        let pointer = RuntimeABIParameter(name: "value", type: .opaquePointer)
        let flat = flatStringGroup()
        let prefixed = flatStringGroup(namePrefix: "pattern")

        #expect(matches([], []))
        #expect(!matches([], [word]))
        #expect(!matches([false], []))
        #expect(matches([false], [pointer]))
        #expect(matches([true], [word, word]))
        #expect(!matches([true], [word]))
        #expect(!matches([true], [word, pointer]))
        #expect(!matches([true], [pointer, word]))
        #expect(!matches([true], [word, word, word]))
        #expect(!matches([true], flat))
        #expect(matches([false], flat))
        #expect(matches([false], flatStringGroup(namePrefix: "")))
        #expect(matches([false, true, false, false], flat + [word, word, pointer] + prefixed))
        #expect(!matches([false], Array(flat.dropLast())))
        #expect(!matches([false], flat + [word]))
        #expect(!matches([false, false, false, false], flat))

        for index in prefixed.indices {
            var wrongName = prefixed
            wrongName[index] = RuntimeABIParameter(name: "other", type: prefixed[index].type)
            #expect(!matches([false], wrongName))
            #expect(matches([false, false, false, false], wrongName))

            var wrongType = prefixed
            wrongType[index] = RuntimeABIParameter(name: prefixed[index].name, type: .constUInt8Pointer)
            #expect(!matches([false], wrongType))
        }

        var mismatchedPrefix = prefixed
        mismatchedPrefix[2] = RuntimeABIParameter(name: "otherByteCount", type: .intptr)
        #expect(!matches([false], mismatchedPrefix))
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

    private func matches(_ functionParameters: [Bool], _ abiParameters: [RuntimeABIParameter]) -> Bool {
        LeanParser.runtimeFactorySignatureMatches(
            functionParameters: functionParameters,
            abiParameters: abiParameters
        )
    }

    private func flatStringGroup(namePrefix: String? = nil) -> [RuntimeABIParameter] {
        let names = if let namePrefix {
            ["Data", "Length", "ByteCount", "Hash"].map { namePrefix + $0 }
        } else {
            ["data", "length", "byteCount", "hash"]
        }
        return names.enumerated().map { index, name in
            RuntimeABIParameter(name: name, type: index == 0 ? .nullableConstUInt8Pointer : .intptr)
        }
    }
}
