@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ComparableCharComponentsLeanMigrationTests {
    private func makeMinimalComparableContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return context
    }

    private func acceptedLocalNames(_ context: CompilationContext) throws -> Set<String> {
        let sema = try #require(context.sema)
        return Set(sema.bindings.nonEscapingComparableCharLocals.compactMap { symbol in
            sema.symbols.name(of: symbol).map(context.interner.resolve)
        })
    }

    private func installComparableCompareToBinding(_ context: CompilationContext) throws {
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
        sema.symbols.setExternalLinkName("__kk_comparable_compareTo", for: callee)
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
            guard case let .memberCall(_, name, _, args, _) = ast.arena.expr(exprID),
                  name == compareToName,
                  args.count == 1
            else { continue }
            sema.bindings.bindCall(exprID, binding: CallBinding(
                chosenCallee: callee,
                substitutedTypeArguments: [],
                parameterMapping: [0: 0]
            ))
        }
    }

    @Test
    func chainsCyclesAndIsolatedCandidatesUseComponentWideEscape() throws {
        let context = makeMinimalComparableContext("""
        fun probe() {
            val chainA: Comparable<Char> = 'a'
            val chainB = chainA
            val chainC = chainB
            chainA.compareTo('a')
            chainB.compareTo('a')
            chainC.compareTo('a')

            var cycleA: Comparable<Char> = 'a'
            var cycleB: Comparable<Char> = cycleA
            var cycleC: Comparable<Char> = cycleB
            cycleB = cycleC
            cycleC = cycleB
            cycleA.compareTo('a')

            val isolated: Comparable<Char> = 'z'
            isolated.compareTo('a')

            val captureA: Comparable<Char> = 'a'
            val captureB = captureA
            val captureC = captureB
            captureA.compareTo('a')
            val captureLambda = { captureC }
        }
        """)
        try runSema(context)
        // `compareTo` itself is bundled-source-backed; the no-stdlib probe uses the
        // synthetic Comparable shell and therefore leaves those calls unresolved.
        let accepted = try acceptedLocalNames(context)
        #expect(accepted == Set([
            "chainA", "chainB", "chainC",
            "cycleA", "cycleB", "cycleC",
            "isolated",
        ]))
        #expect(!accepted.contains("captureA"))
        #expect(!accepted.contains("captureB"))
        #expect(!accepted.contains("captureC"))
    }

    @Test
    func capturedChainTailKeepsGenericCompareToWhileCleanChainUsesCharCompareTo() throws {
        let context = makeMinimalComparableContext("""
        fun probe() {
            val acceptedA: Comparable<Char> = 'a'
            val acceptedB = acceptedA
            acceptedB.compareTo('a')

            val capturedA: Comparable<Char> = 'a'
            val capturedB = capturedA
            val capturedC = capturedB
            capturedC.compareTo('a')
            val captureLambda = { capturedC }
        }
        """)
        try runSema(context)
        try installComparableCompareToBinding(context)
        try BuildKIRPhase().run(context)
        let kir = try #require(context.kir)
        var callNames: [String] = []
        for declaration in kir.arena.declarations {
            guard case let .function(function) = declaration else { continue }
            for instruction in function.body {
                switch instruction {
                case let .call(_, callee, _, _, _, _, _, _):
                    callNames.append(context.interner.resolve(callee))
                case let .virtualCall(_, callee, _, _, _, _, _, _):
                    callNames.append(context.interner.resolve(callee))
                default:
                    break
                }
            }
        }
        #expect(callNames.contains("kk_char_compareTo"))
        #expect(callNames.contains("__kk_comparable_compareTo"))
    }
}
