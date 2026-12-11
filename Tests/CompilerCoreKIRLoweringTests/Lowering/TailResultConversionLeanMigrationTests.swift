#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct TailResultConversionLeanMigrationTests {
    @Test("Generated scan resolves directly through typed dispatch")
    func directGeneratedScan() {
        let input = TailResultConversionInput(
            bytes: [UInt8]("kk_box_int".utf8),
            isVirtual: false,
            hasSymbol: false,
            isSuspendCall: false,
            hasDerivedArgument: true,
            hasResult: true
        )
        #expect(LeanParser.runScan(input)?.route == LeanTailResultConversionPlanner.CallRoute.forwardDerivedResult.rawValue)
        #expect(LeanParser.runScan(TailResultConversionInput(
            bytes: [UInt8]("kk_box_int".utf8),
            isVirtual: true,
            hasSymbol: false,
            isSuspendCall: false,
            hasDerivedArgument: true,
            hasResult: true
        ))?.route == LeanTailResultConversionPlanner.CallRoute.reject.rawValue)
    }

    @Test(arguments: [
        "kk_op_cast", "kk_op_cast_static", "kk_unbox", "kk_unbox_int_static",
        "kk_box", "kk_box_long_nonnull", "kk_int_narrow", "kk_int_narrow_tagged",
        "kk_long_narrow", "kk_long_narrow_tagged",
    ])
    func conversionCallPreservesTailSuspendClassification(conversionName: String) {
        #expect(transparentBody(afterSuspendCallNamed: conversionName))
    }

    @Test(arguments: [
        "kk_op_cas", "kk_unbo", "kk_bo", "kk_int_narro", "kk_long_narro",
        "kk_uint_narrow", "kk_int_to_string",
    ])
    func nearMissCallDoesNotPreserveTailSuspendClassification(conversionName: String) {
        #expect(!transparentBody(afterSuspendCallNamed: conversionName))
    }

    @Test
    func recognizedConversionRejectsUnrelatedArgument() {
        #expect(!transparentBody(afterSuspendCallNamed: "kk_op_cast_static", usesDerivedArgument: false))
    }

    @Test
    func recognizedConversionRejectsMissingResult() {
        #expect(!transparentBody(afterSuspendCallNamed: "kk_op_cast_static", hasResult: false))
    }

    @Test
    func suspendTailCallThroughCastSharesInterceptionInRealLowering() throws {
        let source = """
        suspend fun inner(): Any = 7
        suspend fun tailLeaf(): Int = inner() as Int
        suspend fun caller(): Int = tailLeaf()
        """
        let ctx = try loweringContext(
            from: source,
            moduleName: "TailResultConversionLowering",
            includeStdlib: false
        )
        let module = try #require(ctx.kir)
        let callees = findAllKIRFunctions(in: module).flatMap {
            extractCallees(from: $0.body, interner: ctx.interner)
        }
        #expect(callees.contains("kk_op_cast"), "callees: \(callees)")
        #expect(callees.contains("kk_coroutine_call_direct_suspend"), "callees: \(callees)")
        #expect(callees.contains("kk_coroutine_child_share_interception"), "callees: \(callees)")
    }

    private func transparentBody(
        afterSuspendCallNamed conversionName: String,
        usesDerivedArgument: Bool = true,
        hasResult: Bool = true
    ) -> Bool {
        let interner = StringInterner()
        let suspendCallee = interner.intern("inner")
        let conversionCallee = interner.intern(conversionName)
        let suspendResult = KIRExprID(rawValue: 1)
        let convertedResult = KIRExprID(rawValue: 2)
        let unrelatedArgument = KIRExprID(rawValue: 3)
        return CoroutineLoweringPass().isInterceptionTransparentBody(
            originalBody: [
                .call(callee: suspendCallee, arguments: [], result: suspendResult, canThrow: false),
                .call(
                    callee: conversionCallee,
                    arguments: [usesDerivedArgument ? suspendResult : unrelatedArgument],
                    result: hasResult ? convertedResult : nil,
                    canThrow: false
                ),
                .returnValue(hasResult ? convertedResult : suspendResult),
            ],
            interner: interner,
            suspendFunctionSymbols: [],
            suspendFunctionNames: [suspendCallee],
            runtimeSuspendCallNames: []
        )
    }
}
#endif
