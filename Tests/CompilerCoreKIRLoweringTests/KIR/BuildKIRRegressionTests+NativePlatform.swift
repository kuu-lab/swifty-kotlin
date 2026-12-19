#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension BuildKIRRegressionTests {

    private static let _sharedNativePlatformMemoryModelKIRCtx = Result<CompilationContext, any Error> {
        // Keep this synthetic object-property fixture isolated; combining it with the other native bridge fixtures drops the runtime call from KIR.
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)

        import kotlin.native.Platform

        fun main(): kotlin.native.MemoryModel = Platform.memoryModel
        """

        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)

        return ctx
    }

    private func sharedNativePlatformMemoryModelKIRCtx() throws -> CompilationContext {
        try Self._sharedNativePlatformMemoryModelKIRCtx.get()
    }

    private static let _sharedNativePlatformAllAPIsKIRCtx = Result<CompilationContext, any Error> {
        let source = """
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        @file:Suppress("DEPRECATION")

        import kotlin.native.Platform

        fun allPlatformAPIs(): Int {
            val unaligned = Platform.canAccessUnaligned
            val littleEndian = Platform.isLittleEndian
            val osFamily = Platform.osFamily
            val cpuArchitecture = Platform.cpuArchitecture
            val memoryModel = Platform.memoryModel
            val debugBinary = Platform.isDebugBinary
            val programName = Platform.programName
            val leakChecker = Platform.isMemoryLeakCheckerActive
            Platform.isMemoryLeakCheckerActive = !leakChecker
            val processors = Platform.getAvailableProcessors()
            return processors +
                if (unaligned || littleEndian || debugBinary || programName != null) 1 else 0 +
                if (osFamily == osFamily && cpuArchitecture == cpuArchitecture && memoryModel == memoryModel) 1 else 0
        }
        """

        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runToKIR(ctx)

        return ctx
    }

    private func sharedNativePlatformAllAPIsKIRCtx() throws -> CompilationContext {
        try Self._sharedNativePlatformAllAPIsKIRCtx.get()
    }

    @Test func testNativePlatformMemoryModelUsesTheCurrentConstant() throws {
        let ctx = try sharedNativePlatformMemoryModelKIRCtx()
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "main", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(!callees.contains(runtimeCallee(.platformMemoryModel)))
    }
    @Test func testABILoweringMarksNativePlatformMemoryModelAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(
            callees.contains(interner.intern(runtimeCallee(.platformMemoryModel))),
            "The platform memory-model bridge must not receive an outThrown slot during ABI lowering"
        )
    }

    @Test func testNativePlatformAPIsLowerToBundledSourceLayer() throws {
        let ctx = try sharedNativePlatformAllAPIsKIRCtx()
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "allPlatformAPIs", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)

        #expect(callees.contains("getAvailableProcessors"))
        #expect(callees.contains("set"), "Expected the source-backed Platform var setter call")
        #expect(Set(callees).isDisjoint(with: runtimeCallees(in: .platform)))
        try expectResolvedKIRCallTargets(in: body, context: ctx)
    }

    @Test func testABILoweringMarksNativePlatformRuntimeBridgesAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        for callee in [
            runtimeCallee(.platformCanAccessUnaligned),
            runtimeCallee(.platformIsLittleEndian),
            runtimeCallee(.platformOsFamily),
            runtimeCallee(.platformCpuArchitecture),
            runtimeCallee(.platformMemoryModel),
            runtimeCallee(.platformIsDebugBinary),
            runtimeCallee(.platformProgramName),
            runtimeCallee(.platformIsMemoryLeakCheckerActiveLoad),
            runtimeCallee(.platformIsMemoryLeakCheckerActiveStore),
            runtimeCallee(.platformGetAvailableProcessorsEnv),
            runtimeCallee(.platformGetAvailableProcessors),
        ] {
            #expect(callees.contains(interner.intern(callee)), "Expected non-throwing ABI entry for \(callee)")
        }
    }

    @Test func testABILoweringMarksNativeIdentityHashCodeAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeIdentityHashCode))))
    }

    @Test func testABILoweringMarksNativeGetStackTraceAddressesAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeGetStackTraceAddresses))))
    }

    @Test func testABILoweringMarksNonThrowingNativeUnhandledExceptionHooks() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeGetUnhandledExceptionHook))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeSetUnhandledExceptionHook))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeTerminateWithUnhandledException))))
        #expect(!(callees.contains(interner.intern(runtimeCallee(.nativeProcessUnhandledException)))))
    }

    @Test func testABILoweringMarksNativeByteArrayAccessorsAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetByteAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetShortAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetIntAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetLongAt))))
    }

    @Test func testABILoweringMarksNativeByteArraySettersAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetByteAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetShortAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetIntAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetLongAt))))
    }

    @Test func testABILoweringMarksNativeUnsignedByteArrayAccessorsAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetUByteAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetUShortAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetUIntAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetULongAt))))
    }

    @Test func testABILoweringMarksNativeUnsignedByteArraySettersAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetUByteAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetUShortAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetUIntAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetULongAt))))
    }

    @Test func testABILoweringMarksNativePrimitiveByteArrayAccessorsAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetCharAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetFloatAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArrayGetDoubleAt))))
    }

    @Test func testABILoweringMarksNativePrimitiveByteArraySettersAsNonThrowing() {
        let pass = ABILoweringPass()
        let interner = StringInterner()
        let callees = pass.nonThrowingCallees(interner: interner)

        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetCharAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetFloatAt))))
        #expect(callees.contains(interner.intern(runtimeCallee(.nativeByteArraySetDoubleAt))))
    }

}
#endif
