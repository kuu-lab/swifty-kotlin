@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct SuspensionContextLeanMigrationTests {
    @Test
    func typedBridgeFoldsNestedLambdasInOuterToInnerOrder() {
        let inlinePlain = LeanParser.suspensionContextLambdaFlags(suppliesSuspension: false, inheritsInline: true)
        let nonInlinePlain = LeanParser.suspensionContextLambdaFlags(suppliesSuspension: false, inheritsInline: false)
        let suspendInline = LeanParser.suspensionContextLambdaFlags(suppliesSuspension: true, inheritsInline: true)
        let suspendNonInline = LeanParser.suspensionContextLambdaFlags(suppliesSuspension: true, inheritsInline: false)

        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: true, lambdaFlags: []) == true)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: false, lambdaFlags: []) == false)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: true, lambdaFlags: [inlinePlain]) == true)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: false, lambdaFlags: [inlinePlain]) == false)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: true, lambdaFlags: [nonInlinePlain]) == false)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: false, lambdaFlags: [nonInlinePlain, suspendInline]) == true)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: true, lambdaFlags: [suspendNonInline, nonInlinePlain]) == false)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: false, lambdaFlags: [nonInlinePlain, inlinePlain, suspendNonInline, inlinePlain]) == true)
        #expect(LeanParser.suspensionContextAllowsSuspension(functionIsSuspend: true, lambdaFlags: [suspendInline, inlinePlain, nonInlinePlain, inlinePlain]) == false)
    }

    @Test
    func typedBridgeRejectsMalformedLambdaFlags() {
        let result = LeanParser.runScan(SuspensionContextsInput(values: [4], functionIsSuspend: true))
        #expect(result?.valid == false)
        #expect(result?.allowed == false)
    }

    @Test
    func noStdlibPositiveFixtureKeepsSuspendAndInlineContextsAccepted() throws {
        _ = try semaContext(from: """
        suspend fun sf(): Int = 1
        inline fun direct(block: () -> Int): Int = block()
        fun ordinary(block: () -> Unit) { block() }

        suspend fun caller(): Int {
            direct { sf() }
            return sf()
        }

        fun lambdaOwner() {
            val block: suspend () -> Int = { sf() }
        }

        suspend fun nestedPositive() {
            ordinary {
                val nested: suspend () -> Int = { direct { sf() } }
            }
        }
        """, includeStdlib: false)
    }

    @Test
    func noStdlibNegativeFixtureKeepsNonInlineBoundariesRejected() throws {
        let context = try semaContext(from: """
        suspend fun sf(): Int = 1
        inline fun direct(block: () -> Int): Int = block()
        fun ordinary(block: () -> Unit) { block() }

        suspend fun nestedNegative() {
            ordinary {
                val nested: suspend () -> Int = {
                    ordinary { sf() }
                    1
                }
            }
        }

        fun plainCaller(): Int = sf()
        suspend fun inlineThroughNonInline() {
            ordinary { direct { sf() } }
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0308", containing: "can only be called from a coroutine or another suspend function", count: 3),
        ], includeStdlib: false)
        let offsets = context.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0308" }
            .compactMap { $0.primaryRange?.start.offset }
        #expect(offsets.count == 3)
        for (earlier, later) in zip(offsets, offsets.dropFirst()) {
            #expect(earlier < later)
        }
    }

    @Test
    func noStdlibCoroutineContextFixtureKeepsPropertyDiagnosticEntryAndCode() throws {
        let context = try semaContext(from: """
        fun firstNegative() {
            kotlin.coroutines.coroutineContext
        }

        suspend fun positive() {
            kotlin.coroutines.coroutineContext
        }

        fun secondNegative() {
            kotlin.coroutines.coroutineContext
        }
        """, expecting: [
            .error("KSWIFTK-SEMA-0313", containing: "can only be accessed from a coroutine or suspend function", count: 2),
        ], includeStdlib: false)
        let offsets = context.diagnostics.diagnostics
            .filter { $0.code == "KSWIFTK-SEMA-0313" }
            .compactMap { $0.primaryRange?.start.offset }
        #expect(offsets.count == 2)
        for (earlier, later) in zip(offsets, offsets.dropFirst()) {
            #expect(earlier < later)
        }
    }
}
