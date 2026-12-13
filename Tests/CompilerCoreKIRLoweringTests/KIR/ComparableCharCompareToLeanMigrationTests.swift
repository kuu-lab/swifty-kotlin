@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ComparableCharCompareToLeanMigrationTests {
    private func makeMinimalComparableContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return context
    }

    private func installComparableCompareToBinding(
        _ context: CompilationContext,
        externalLinkName: String = "__kk_comparable_compareTo"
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
        externalLinkName: String = "__kk_comparable_compareTo"
    ) throws -> (CompilationContext, [KIRInstruction]) {
        let context = makeMinimalComparableContext(source)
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

    @Test
    func normalNullAssertedReceiverRewritesAndEvaluatesSideEffectingArgumentOnce() throws {
        let (context, instructions) = try compileProbe("""
        fun sideEffect(): Char = 'a'
        fun probe() {
            val receiver: Comparable<Char>? = 'z'
            receiver!!.compareTo(sideEffect())
        }
        """)
        let charCompareIndices = callIndices(instructions, named: "kk_char_compareTo", interner: context.interner)
        let sideEffectIndices = callIndices(instructions, named: "sideEffect", interner: context.interner)
        #expect(charCompareIndices.count == 1)
        #expect(sideEffectIndices.count == 1)
        #expect(sideEffectIndices.first != nil && charCompareIndices.first != nil)
        if let sideEffectIndex = sideEffectIndices.first, let charCompareIndex = charCompareIndices.first {
            #expect(sideEffectIndex < charCompareIndex)
        }
        #expect(instructions.contains { instruction in
            if case .nullAssert = instruction { return true }
            return false
        })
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
        let charCompareIndices = callIndices(instructions, named: "kk_char_compareTo", interner: context.interner)
        let sideEffectIndices = callIndices(instructions, named: "sideEffect", interner: context.interner)
        #expect(charCompareIndices.count == 1)
        #expect(sideEffectIndices.count == 1)
        guard let jumpIndex = instructions.firstIndex(where: {
            if case .jumpIfNotNull = $0 { return true }
            return false
        }), case let .jumpIfNotNull(loweredReceiver, nonNullLabel) = instructions[jumpIndex],
              let labelIndex = instructions.firstIndex(of: .label(nonNullLabel)),
              let sideEffectIndex = sideEffectIndices.first,
              let charCompareIndex = charCompareIndices.first
        else {
            Issue.record("missing null-control instructions")
            return
        }
        #expect(jumpIndex < labelIndex)
        #expect(labelIndex < sideEffectIndex)
        #expect(sideEffectIndex < charCompareIndex)

        guard case let .call(_, _, compareArguments, nonNullResult, _, _, _, _) = instructions[charCompareIndex],
              compareArguments.count == 2
        else {
            Issue.record("malformed kk_char_compareTo call")
            return
        }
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
        #expect(callIndices(instructions, named: "kk_char_compareTo", interner: context.interner).count == 1)
        #expect(callIndices(instructions, named: "__kk_comparable_compareTo", interner: context.interner).count == 1)
    }
}
