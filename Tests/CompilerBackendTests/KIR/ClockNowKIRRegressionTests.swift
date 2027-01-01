#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ClockNowKIRRegressionTests {
    @Test
    func clockNowLowersToItableVirtualCall() throws {
        let source = """
        import kotlin.time.Clock
        import kotlin.time.Instant

        class FixedClock : Clock {
            override fun now(): Instant = Instant.fromEpochMilliseconds(1234L)
        }

        fun readClock(clock: Clock): Instant = clock.now()
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                emit: .kirDump,
                includeStdlib: true,
                allowDefaultStdlibLibrary: false
            )
            try runToLowering(ctx)

            let module = try #require(ctx.kir)
            let body = try findKIRFunctionBody(named: "readClock", in: module, interner: ctx.interner)
            let virtualCalls = body.compactMap { instruction -> (InternedString, KIRDispatchKind)? in
                guard case let .virtualCall(_, callee, _, _, _, _, _, dispatch) = instruction else {
                    return nil
                }
                return (callee, dispatch)
            }
            #expect(virtualCalls.count == 1, "Expected exactly one virtual call in readClock, got \(virtualCalls.map(\.1))")
            let clockCall = try #require(virtualCalls.first)
            guard case let .itableDynamic(_, methodSlot) = clockCall.1 else {
                Issue.record("Expected Clock.now to use dynamic itable dispatch, got \(clockCall.1)")
                return
            }
            #expect(methodSlot == 0)
            let unexpected = ctx.diagnostics.diagnostics.filter { diagnostic in
                guard diagnostic.severity == .warning,
                      let file = diagnostic.primaryRange?.start.file,
                      ctx.sourceManager.origin(of: file) == .bundledStdlib else {
                    return true
                }
                return ctx.sourceManager.path(of: file).hasPrefix("__bundled_kotlin/time/")
            }
            #expect(unexpected.isEmpty, "Unexpected Clock KIR diagnostics: \(unexpected)")
        }
    }
}
#endif
