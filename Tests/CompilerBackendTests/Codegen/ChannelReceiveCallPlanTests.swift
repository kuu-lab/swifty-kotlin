#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ChannelReceiveCallPlanTests {
    @Test
    func plansContinuationAndOutputArgumentsForThrowingAndNonThrowingCalls() {
        for argumentCount in [0, 1, 2, 3] {
            for usesThrownChannel in [false, true] {
                let plan = LeanChannelReceiveCallPlanner.plan(
                    argumentCount: argumentCount,
                    usesThrownChannel: usesThrownChannel
                )
                #expect(plan.contains(.appendContinuationPlaceholder) == (argumentCount == 1))
                #expect(plan.contains(.appendOutValueSlot))
                #expect(plan.contains(.appendOutThrownArgument))
                #expect(plan.contains(.allocateOutThrownSlot) == usesThrownChannel)
            }
        }
    }

    @Test
    func directReceiveCallEmitsOutputSlotsAndLoadsTheValueResult() throws {
        let source = """
        import kotlinx.coroutines.channels.Channel
        suspend fun receive(channel: Channel<Int>): Int = channel.receive()
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let context = CompilerTestSupport.makeCompilationContext(
                inputs: [inputPath],
                moduleName: "ChannelReceiveCallPlan",
                emit: .llvmIR,
                outputPath: outputBase,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try runToKIR(context)
            try LoweringPhase().run(context)
            #expect(context.errorDiagnostics.isEmpty)

            let kir = try #require(context.kir)
            var removedContinuation = false
            kir.arena.transformFunctions { function in
                var updated = function
                let body = function.body.map { instruction -> KIRInstruction in
                    guard case let .call(
                        symbol,
                        callee,
                        arguments,
                        result,
                        canThrow,
                        thrownResult,
                        isSuperCall,
                        qualifiedSuperType
                    ) = instruction,
                    callee == context.interner.intern("kk_channel_receive"),
                    arguments.count == 2
                    else {
                        return instruction
                    }
                    removedContinuation = true
                    return .call(
                        symbol: symbol,
                        callee: callee,
                        arguments: [arguments[0]],
                        result: result,
                        canThrow: canThrow,
                        thrownResult: thrownResult,
                        isSuperCall: isSuperCall,
                        qualifiedSuperType: qualifiedSuperType
                    )
                }
                updated.replaceBody(body, locations: function.instructionLocations)
                return updated
            }
            #expect(removedContinuation)
            try CodegenPhase().run(context)

            let llvmPath = try #require(context.generatedLLVMIRPath)
            let llvm = try String(contentsOfFile: llvmPath, encoding: .utf8)
            let receiveCallLine = try #require(llvm.split(separator: "\n").first {
                $0.contains("call") && $0.contains("@kk_channel_receive(")
            }.map(String.init))
            let callName = try #require(receiveCallLine.range(of: "@kk_channel_receive("))
            let argumentsStart = callName.upperBound
            let argumentsEnd = try #require(receiveCallLine[argumentsStart...].lastIndex(of: ")"))
            let arguments = receiveCallLine[argumentsStart..<argumentsEnd]
                .components(separatedBy: ", ")

            #expect(arguments.count == 4)
            #expect(arguments[1] == "i64 0")
            #expect(arguments[2].contains("channel_out_value_"))
            #expect(arguments[2].contains("ptr") || arguments[2].contains("*"))
            #expect(arguments[3].contains("thrown_slot_"))
            #expect(arguments[3].contains("ptr") || arguments[3].contains("*"))
            #expect(llvm.split(separator: "\n").contains {
                $0.contains("= load i64")
                    && $0.contains("channel_out_value_")
                    && $0.contains("channel_recv_val_")
            })
        }
    }

}
#endif
