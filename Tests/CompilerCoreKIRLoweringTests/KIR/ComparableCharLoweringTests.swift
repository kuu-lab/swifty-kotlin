@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ComparableCharLoweringTests {}

extension ComparableCharLoweringTests {
    // The generic binding triggers the production optimization; symbol names
    // below are only used to set up that binding and check the negative case.
    private static let genericCompareToLink = "__kk_comparable_compareTo"

    private func installComparableCompareToBinding(
        _ context: CompilationContext,
        externalLinkName: String = Self.genericCompareToLink
    ) throws {
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let comparableSymbol = try #require(sema.types.comparableInterfaceSymbol)
        let comparableInfo = try #require(sema.symbols.symbol(comparableSymbol))
        let compareToName = context.interner.intern("compareTo")
        let callee = sema.symbols.define(
            kind: .function,
            name: compareToName,
            fqName: comparableInfo.fqName + [compareToName],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .operatorFunction]
        )
        sema.symbols.setParentSymbol(comparableSymbol, for: callee)
        sema.symbols.setExternalLinkName(externalLinkName, for: callee)
        let receiverType = sema.types.make(.classType(ClassType(
            classSymbol: comparableSymbol,
            args: [.invariant(sema.types.charType)]
        )))
        sema.symbols.setFunctionSignature(FunctionSignature(
            receiverType: receiverType,
            parameterTypes: [sema.types.charType],
            returnType: sema.types.intType
        ), for: callee)

        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            var safeCall = false
            switch ast.arena.expr(exprID) {
            case let .memberCall(_, name, _, args, _):
                guard name == compareToName, args.count == 1 else { continue }
            case let .safeMemberCall(_, name, _, args, _):
                guard name == compareToName, args.count == 1 else { continue }
                safeCall = true
            default:
                continue
            }
            sema.bindings.bindCall(exprID, binding: CallBinding(
                chosenCallee: callee,
                substitutedTypeArguments: [],
                parameterMapping: [0: 0]
            ))
            let resultType = safeCall
                ? sema.types.makeNullable(sema.types.intType)
                : sema.types.intType
            sema.bindings.bindExprType(exprID, type: resultType)
        }
    }

    private func compileProbe(
        _ source: String,
        externalLinkName: String = Self.genericCompareToLink
    ) throws -> (CompilationContext, [KIRInstruction]) {
        let context = makeContextFromSource(source)
        try runSema(context)
        try installComparableCompareToBinding(context, externalLinkName: externalLinkName)
        try BuildKIRPhase().run(context)
        let kir = try #require(context.kir)
        var probe: KIRFunction?
        for declaration in kir.arena.declarations {
            guard case let .function(function) = declaration,
                  context.interner.resolve(function.name) == "probe"
            else { continue }
            probe = function
        }
        return (context, try #require(probe).body)
    }

    private func callIndices(
        _ instructions: [KIRInstruction],
        named calleeName: String,
        interner: StringInterner
    ) -> [Int] {
        instructions.indices.filter { index in
            switch instructions[index] {
            case let .call(_, callee, _, _, _, _, _, _):
                return interner.resolve(callee) == calleeName
            case let .virtualCall(_, callee, _, _, _, _, _, _):
                return interner.resolve(callee) == calleeName
            default:
                return false
            }
        }
    }

    private func comparisons(
        consumingArgumentCallAt argumentIndex: Int,
        in instructions: [KIRInstruction],
        context: CompilationContext
    ) throws -> [KIRCallSite] {
        let module = try #require(context.kir)
        let sema = try #require(context.sema)
        let argument = try #require(
            kirCalls(in: instructions).first { $0.index == argumentIndex }?.result
        )
        return kirCalls(in: instructions).filter { call in
            call.index > argumentIndex && call.arguments.count == 2
                && call.arguments.last == argument && !call.canThrow
                && call.result.flatMap(module.arena.exprType) == sema.types.intType
        }
    }

    @Test
    func safeNonnullMutableReceiverIsSavedBeforeArgumentOverwrite() throws {
        let (context, instructions) = try compileProbe("""
        fun probe(flag: Boolean) {
            var receiver: Comparable<Char> = 'a'
            receiver?.compareTo(if (flag) { receiver = 'z'; 'm' } else 'm')
        }
        """)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let symbol = try #require(sema.bindings.nonEscapingComparableCharLocals.first {
            sema.symbols.name(of: $0).map(context.interner.resolve) == "receiver"
        })
        let receiverType = try #require(sema.symbols.propertyType(for: symbol))
        let comparisons = kirCalls(in: instructions).filter { call in
            call.symbol == nil && !call.canThrow && call.arguments.count == 2
                && call.arguments.first.flatMap(module.arena.exprType) == receiverType
                && call.arguments.last.flatMap(module.arena.exprType) == sema.types.charType
                && call.result.flatMap(module.arena.exprType) == sema.types.intType
        }
        #expect(comparisons.count == 1)
        let comparison = try #require(comparisons.first)
        let saved = comparison.arguments[0]
        guard let jumpIndex = instructions.firstIndex(where: {
            if case .jumpIfNotNull = $0 { return true }
            return false
        }), case let .jumpIfNotNull(storage, nonNullLabel) = instructions[jumpIndex],
              let labelIndex = instructions.firstIndex(of: .label(nonNullLabel)),
              jumpIndex < labelIndex, labelIndex < comparison.index
        else {
            Issue.record("Expected safe-call branch before comparison")
            return
        }
        #expect(storage != saved)
        let snapshotIndex = try #require(instructions[(labelIndex + 1)..<comparison.index].firstIndex {
            if case let .copy(from, to) = $0 { return from == storage && to == saved }
            return false
        })
        #expect(instructions[(snapshotIndex + 1)..<comparison.index].contains {
            if case let .copy(_, to) = $0 { return to == storage }
            return false
        })
    }

    @Test
    func normalNullAssertedReceiverRewritesAndEvaluatesSideEffectingArgumentOnce() throws {
        let (context, instructions) = try compileProbe("""
        fun sideEffect(): Char = 'a'
        fun probe() {
            val receiver: Comparable<Char>? = 'z'
            receiver!!.compareTo(sideEffect())
        }
        """)
        let sideEffectIndices = callIndices(instructions, named: "sideEffect", interner: context.interner)
        #expect(sideEffectIndices.count == 1)
        let sideEffectIndex = try #require(sideEffectIndices.first)
        let calls = try comparisons(consumingArgumentCallAt: sideEffectIndex, in: instructions, context: context)
        #expect(calls.count == 1)
        let comparison = try #require(calls.first)
        let assertionIndex = try #require(instructions.firstIndex {
            if case .nullAssert = $0 { return true }
            return false
        })
        #expect(assertionIndex < sideEffectIndex)
        #expect(sideEffectIndex < comparison.index)
    }

    @Test
    func safeCallMergesNullDefersSideEffectingArgumentAndUnwrapsReceiver() throws {
        let (context, instructions) = try compileProbe("""
        fun sideEffect(): Char = 'a'
        fun probe() {
            val receiver: Comparable<Char>? = 'z'
            receiver?.compareTo(sideEffect())
        }
        """)
        let sideEffectIndices = callIndices(instructions, named: "sideEffect", interner: context.interner)
        #expect(sideEffectIndices.count == 1)
        let sideEffectIndex = try #require(sideEffectIndices.first)
        let calls = try comparisons(consumingArgumentCallAt: sideEffectIndex, in: instructions, context: context)
        #expect(calls.count == 1)
        let comparison = try #require(calls.first)
        guard let jumpIndex = instructions.firstIndex(where: {
            if case .jumpIfNotNull = $0 { return true }
            return false
        }), case let .jumpIfNotNull(loweredReceiver, nonNullLabel) = instructions[jumpIndex],
              let labelIndex = instructions.firstIndex(of: .label(nonNullLabel))
        else {
            Issue.record("missing null-control instructions")
            return
        }
        let charCompareIndex = comparison.index
        #expect(jumpIndex < labelIndex)
        #expect(labelIndex < sideEffectIndex)
        #expect(sideEffectIndex < charCompareIndex)

        let nonNullResult = try #require(comparison.result)
        let compareArguments = comparison.arguments
        let unwrapsReceiver = instructions[(labelIndex + 1)..<charCompareIndex].contains {
            if case let .copy(from, to) = $0 {
                return from == loweredReceiver && to == compareArguments[0]
            }
            return false
        }
        #expect(unwrapsReceiver)

        var mergedResult: KIRExprID?
        for index in charCompareIndex..<instructions.count {
            if case let .copy(from, to) = instructions[index], from == nonNullResult {
                mergedResult = to
                break
            }
        }
        let result = try #require(mergedResult)
        let nullValue = instructions[..<labelIndex].first { instruction in
            if case let .constValue(_, value) = instruction, value == .null { return true }
            return false
        }
        let nullResult = try #require(nullValue)
        guard case let .constValue(nullID, _) = nullResult else { return }
        #expect(instructions[..<labelIndex].contains {
            if case let .copy(from, to) = $0 {
                return from == nullID && to == result
            }
            return false
        })
    }

    @Test
    func directMutableReceiverIsSavedBeforeArgumentOverwrite() throws {
        let (context, instructions) = try compileProbe("""
        fun probe(flag: Boolean) {
            var receiver: Comparable<Char> = 'a'
            receiver.compareTo(if (flag) { receiver = 'z'; 'm' } else 'm')
        }
        """)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let symbol = try #require(sema.bindings.nonEscapingComparableCharLocals.first {
            sema.symbols.name(of: $0).map(context.interner.resolve) == "receiver"
        })
        let receiverType = try #require(sema.symbols.propertyType(for: symbol))
        let comparisons = kirCalls(in: instructions).filter { call in
            call.symbol == nil && !call.canThrow && call.arguments.count == 2
                && call.arguments.first.flatMap(module.arena.exprType) == receiverType
                && call.arguments.last.flatMap(module.arena.exprType) == sema.types.charType
                && call.result.flatMap(module.arena.exprType) == sema.types.intType
        }
        #expect(comparisons.count == 1)
        let comparison = try #require(comparisons.first)
        let saved = comparison.arguments[0]
        let snapshotIndex = try #require(instructions[..<comparison.index].lastIndex {
            if case let .copy(_, to) = $0 { return to == saved }
            return false
        })
        guard case let .copy(storage, _) = instructions[snapshotIndex] else {
            Issue.record("Expected saved receiver")
            return
        }
        #expect(storage != saved)
        #expect(module.arena.exprType(storage) == receiverType)
        #expect(instructions[(snapshotIndex + 1)..<comparison.index].contains {
            if case let .copy(_, to) = $0 { return to == storage }
            return false
        })
    }

    @Test
    func sameNamedUserCalleeFallsBackToResolvedFunction() throws {
        let (context, instructions) = try compileProbe("""
        fun probe() {
            val receiver: Comparable<Char> = 'z'
            receiver.compareTo('a')
        }
        """, externalLinkName: "user_compareTo")
        #expect(callIndices(instructions, named: "kk_char_compareTo", interner: context.interner).isEmpty)
        #expect(callIndices(instructions, named: "user_compareTo", interner: context.interner).count == 1)
    }

    @Test
    func escapedReceiverFallsBackWhileCleanReceiverRewrites() throws {
        let (context, instructions) = try compileProbe("""
        fun probe() {
            val clean: Comparable<Char> = 'z'
            clean.compareTo('a')
            val escaped: Comparable<Char> = 'z'
            escaped.compareTo('a')
            val capture = { escaped }
        }
        """)
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let accepted = Set(sema.bindings.nonEscapingComparableCharLocals.compactMap {
            sema.symbols.name(of: $0).map(context.interner.resolve)
        })
        #expect(accepted.contains("clean"))
        #expect(!accepted.contains("escaped"))
        let comparable = try #require(sema.types.comparableInterfaceSymbol)
        let owner = try #require(sema.symbols.symbol(comparable))
        let generic = try #require(sema.symbols.lookupAll(
            fqName: owner.fqName + [context.interner.intern("compareTo")]
        ).first { sema.symbols.functionSignature(for: $0)?.parameterTypes == [sema.types.charType] })
        let externalName = try #require(sema.symbols.externalLinkName(for: generic))
        let fallbacks = callIndices(instructions, named: externalName, interner: context.interner)
        #expect(fallbacks.count == 1)
        let fallback = try #require(fallbacks.first)
        let direct = kirCalls(in: instructions).filter { call in
            call.index < fallback && call.symbol == nil && !call.canThrow
                && call.arguments.count == 2
                && call.arguments.last.flatMap(module.arena.exprType) == sema.types.charType
                && call.result.flatMap(module.arena.exprType) == sema.types.intType
        }
        #expect(direct.count == 1)
    }
}

extension ComparableCharLoweringTests {
    @Test
    func semaDistinguishesDirectUsesFromCapturedAndBoxingUses() throws {
        let context = try semaContext(from: """
        fun Comparable<Char>.compareTo(other: Char): Int = 0
        fun Comparable<Char>.touch() {}
        fun consumeComparable(value: Comparable<Char>) {}
        fun fromCall(): Comparable<Char> = 'z'
        fun probe() {
            val charProbeStatement: Comparable<Char> = 'z'
            charProbeStatement
            val charProbeEqual: Comparable<Char> = 'z'
            val equal = charProbeEqual == 'z'
            val charProbeTypeSubject: Comparable<Char> = 'z'
            val check = charProbeTypeSubject is Char
            val charProbeSafeReceiver: Comparable<Char>? = 'z'
            charProbeSafeReceiver?.compareTo('a')
            val charProbeAssertedReceiver: Comparable<Char>? = 'z'
            charProbeAssertedReceiver!!.compareTo('a')
            var charProbeCharWrite: Comparable<Char> = 'z'
            charProbeCharWrite = 'b'
            charProbeCharWrite.compareTo('a')
            val charProbeObjectInit: Comparable<Char> = 'z'
            val charProbeObjectMember: Comparable<Char> = 'z'
            val charProbeLocalNominal: Comparable<Char> = 'z'
            val objectCapture = object {
                init { charProbeObjectInit.compareTo('a') }
                fun run() {
                    charProbeObjectMember.compareTo('a')
                    val charProbeInsideMember: Comparable<Char> = 'z'
                    charProbeInsideMember.compareTo('a')
                }
            }
            class Local {
                fun run() { charProbeLocalNominal.compareTo('a') }
            }
            val charProbeIdentity: Comparable<Char> = 'z'
            val same = charProbeIdentity === 'z'
            val charProbeMember: Comparable<Char> = 'z'
            charProbeMember.touch()
            val charProbeArgument: Comparable<Char> = 'z'
            consumeComparable(charProbeArgument)
            val charProbeNonChar: Comparable<Char> = fromCall()
            val charProbeCapture: Comparable<Char> = 'z'
            fun nested() { charProbeCapture.compareTo('a') }
            val charProbeCopySource: Comparable<Char> = 'z'
            var charProbeCopyTarget: Comparable<Char> = 'z'
            charProbeCopyTarget = charProbeCopySource
            consumeComparable(charProbeCopyTarget)
            val charProbeCopyTail: Comparable<Char> = charProbeCopySource
            charProbeCopyTail.compareTo('a')
            val charProbeCleanHead: Comparable<Char> = 'z'
            val charProbeCleanMiddle: Comparable<Char> = charProbeCleanHead
            var charProbeCleanTail: Comparable<Char> = 'z'
            charProbeCleanTail = charProbeCleanMiddle
            charProbeCleanTail.compareTo('a')
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let accepted = sema.bindings.nonEscapingComparableCharLocals.compactMap { symbol in
            sema.symbols.name(of: symbol).map(context.interner.resolve)
        }
        #expect(Set(accepted.filter { $0.hasPrefix("charProbe") }) == Set([
            "charProbeStatement", "charProbeEqual", "charProbeTypeSubject",
            "charProbeInsideMember",
            "charProbeSafeReceiver", "charProbeAssertedReceiver", "charProbeCharWrite",
            "charProbeCleanHead", "charProbeCleanMiddle", "charProbeCleanTail",
        ]))
    }
}

extension ComparableCharLoweringTests {
    @Test(arguments: [
        ("a: Char, b: Char", "a.compareTo(b)", "kk_char_compareTo"),
        ("a: Char?, b: Char", "a?.compareTo(b)", "kk_char_compareTo"),
        ("a: Comparable<Char>, b: Char", "a.compareTo(b)", "__kk_comparable_compareTo"),
    ])
    func onlyStaticCharOperandsUseTheNormalizedCompare(
        parameters: String, expression: String, callee: String
    ) throws {
        let context = try loweringContext(
            from: "fun probe(\(parameters)) { \(expression) }", includeStdlib: true
        )
        let module = try #require(context.kir)
        let body = try findKIRFunctionBody(named: "probe", in: module, interner: context.interner)
        let comparisons = extractCallees(from: body, interner: context.interner)
            .filter { $0.contains("compareTo") }
        #expect(comparisons == [callee])
    }
}
