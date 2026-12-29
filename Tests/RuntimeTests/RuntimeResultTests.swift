#if canImport(Testing)
@testable import Runtime
import Testing

@_cdecl("runtime_result_success_lambda")
private func runtime_result_success_lambda(
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    return 42
}

@_cdecl("runtime_result_failure_lambda")
private func runtime_result_failure_lambda(
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = runtimeAllocateThrowable(message: "boom")
    return 0
}

@_cdecl("runtime_result_transform_lambda")
private func runtime_result_transform_lambda(
    _: Int,
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    return 1
}

@Suite
struct RuntimeResultTests {
    @Test
    func testResultSuccessStateAndGetOrThrow() {
        var thrown = 0
        let fn = unsafeBitCast(runtime_result_success_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let resultRaw = runtimeResultRunCatching(fn, 0, &thrown)

        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 1)
        #expect(runtimeResultFailureFlag(resultRaw) == 0)
        #expect(runtimeResultGetOrThrow(resultRaw, &thrown) == 42)
        #expect(thrown == 0)
    }

    @Test
    func testRunCatchingAcceptsBoxedFunctionValue() {
        var thrown = 0
        let fn = unsafeBitCast(runtime_result_success_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let boxedFn = kk_function_create_0(fn, 0, &thrown)
        #expect(thrown == 0)

        let resultRaw = runtimeResultRunCatching(boxedFn, 0, &thrown)

        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 1)
        #expect(runtimeResultGetOrThrow(resultRaw, &thrown) == 42)
        #expect(thrown == 0)
    }

    @Test
    func testResultFailureStateAndGetOrThrowRethrows() {
        var thrown = 0
        let fn = unsafeBitCast(runtime_result_failure_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let resultRaw = runtimeResultRunCatching(fn, 0, &thrown)

        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 0)
        #expect(runtimeResultFailureFlag(resultRaw) == 1)
        _ = runtimeResultGetOrThrow(resultRaw, &thrown)
        #expect(thrown != 0)
    }

    @Test
    func testResultGetOrElseUsesFailureTransform() {
        var thrown = 0
        let failureFn = unsafeBitCast(runtime_result_failure_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let transformFn = unsafeBitCast(runtime_result_transform_lambda as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)

        let resultRaw = runtimeResultRunCatching(failureFn, 0, &thrown)
        #expect(thrown == 0)

        let fallbackValue = runtimeResultGetOrElse(resultRaw, transformFn, 0, &thrown)
        #expect(thrown == 0)
        #expect(fallbackValue == 1)
    }

    @Test
    func testResultGetOrElseAcceptsBoxedFunctionValue() {
        var thrown = 0
        let failureFn = unsafeBitCast(runtime_result_failure_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let transformFn = unsafeBitCast(runtime_result_transform_lambda as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let boxedTransform = kk_function_create_1(transformFn, 0, &thrown)
        #expect(thrown == 0)

        let resultRaw = runtimeResultRunCatching(failureFn, 0, &thrown)
        #expect(thrown == 0)

        let fallbackValue = runtimeResultGetOrElse(resultRaw, boxedTransform, 0, &thrown)
        #expect(thrown == 0)
        #expect(fallbackValue == 1)
    }

    @Test
    func testResultComponentsExposeValueAndExceptionSlots() {
        var thrown = 0
        let successFn = unsafeBitCast(runtime_result_success_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let failureFn = unsafeBitCast(runtime_result_failure_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)

        let successRaw = runtimeResultRunCatching(successFn, 0, &thrown)
        #expect(thrown == 0)
        #expect(runtimeResultValueOrNull(successRaw) == 42)
        #expect(runtimeResultExceptionOrNull(successRaw) == runtimeNullSentinelInt)

        let failureRaw = runtimeResultRunCatching(failureFn, 0, &thrown)
        #expect(thrown == 0)
        #expect(runtimeResultValueOrNull(failureRaw) == runtimeNullSentinelInt)
        #expect(runtimeResultExceptionOrNull(failureRaw) != runtimeNullSentinelInt)

        #expect(runtimeResultValueOrNull(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(runtimeResultExceptionOrNull(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(runtimeResultSuccessFlag(runtimeNullSentinelInt) == 0)
        #expect(runtimeResultFailureFlag(runtimeNullSentinelInt) == 1)
        #expect(runtimeResultValueOrNull(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(runtimeResultValueOrDefault(runtimeNullSentinelInt, 7) == 7)
    }
}

@_cdecl("runtime_result_throwing_transform_lambda")
private func runtime_result_throwing_transform_lambda(
    _: Int,
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = runtimeAllocateThrowable(message: "transform failed")
    return 0
}

@Suite(.runtimeIsolation(.all))
struct RuntimeResultExportBridgeTests {
    private func invoke(_ body: (UnsafeMutablePointer<Int>) -> Int) -> (value: Int, thrown: Int) {
        var thrown = Int.max
        let value = body(&thrown)
        return (value, thrown)
    }

    private func expectBridge(_ result: (value: Int, thrown: Int), _ value: Int, _ thrown: Int) {
        #expect(result.value == value)
        #expect(result.thrown == thrown)
    }

    @Test func exportsClearStaleThrownAndPreserveResultValues() {
        let successFn = unsafeBitCast(runtime_result_success_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let failureFn = unsafeBitCast(runtime_result_failure_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let transform = unsafeBitCast(runtime_result_transform_lambda as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let throwingTransform = unsafeBitCast(runtime_result_throwing_transform_lambda as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)

        let success = invoke { kk_runtime_result_run_catching(successFn, 0, $0) }
        let failure = invoke { kk_runtime_result_run_catching(failureFn, 0, $0) }
        #expect(success.thrown == 0)
        #expect(failure.thrown == 0)
        let exception = kk_runtime_result_exception_or_null(failure.value)
        #expect(exception != runtimeNullSentinelInt)
        expectBridge(invoke { kk_runtime_result_get_or_throw(success.value, $0) }, 42, 0)
        expectBridge(invoke { kk_runtime_result_get_or_throw(failure.value, $0) }, 0, exception)
        expectBridge(invoke { kk_runtime_result_get_or_else(failure.value, transform, 0, $0) }, 1, 0)

        let mapped = invoke { kk_runtime_result_map(success.value, transform, 0, $0) }
        #expect(mapped.thrown == 0)
        #expect(kk_runtime_result_value_or_null(mapped.value) == 1)
        expectBridge(invoke { kk_runtime_result_fold(success.value, transform, 0, throwingTransform, 0, $0) }, 1, 0)
        expectBridge(invoke { kk_runtime_result_fold(failure.value, throwingTransform, 0, transform, 0, $0) }, 1, 0)
        expectBridge(invoke { kk_runtime_result_on_success(success.value, transform, 0, $0) }, success.value, 0)
        expectBridge(invoke { kk_runtime_result_on_success(failure.value, throwingTransform, 0, $0) }, failure.value, 0)
        expectBridge(invoke { kk_runtime_result_on_failure(failure.value, transform, 0, $0) }, failure.value, 0)
        expectBridge(invoke { kk_runtime_result_on_failure(success.value, throwingTransform, 0, $0) }, success.value, 0)
        let recovered = invoke { kk_runtime_result_recover(failure.value, transform, 0, $0) }
        #expect(recovered.thrown == 0)
        #expect(kk_runtime_result_value_or_null(recovered.value) == 1)
        let caught = invoke { kk_runtime_result_recover_catching(failure.value, throwingTransform, 0, $0) }
        #expect(caught.thrown == 0)
        #expect(kk_runtime_result_is_failure(caught.value) == 1)
        #expect(kk_runtime_result_exception_or_null(caught.value) != runtimeNullSentinelInt)
    }

    @Test func exportsPropagateThrowingTransformAndRejectNullResult() {
        let success = kk_runtime_result_success(42)
        let failure = runtimeResultFailure(runtimeAllocateThrowable(message: "original"))
        let throwingTransform = unsafeBitCast(runtime_result_throwing_transform_lambda as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let results = [
            invoke { kk_runtime_result_map(success, throwingTransform, 0, $0) },
            invoke { kk_runtime_result_on_success(success, throwingTransform, 0, $0) },
            invoke { kk_runtime_result_on_failure(failure, throwingTransform, 0, $0) },
            invoke { kk_runtime_result_recover(failure, throwingTransform, 0, $0) },
            invoke { kk_runtime_result_get_or_throw(runtimeNullSentinelInt, $0) },
        ]
        for result in results {
            #expect(result.value == 0)
            #expect(result.thrown != 0 && result.thrown != Int.max)
        }
    }
}
#endif

#if canImport(Testing)

@_cdecl("runtime_runcatching_success_lambda")
private func runtime_runcatching_success_lambda(
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = 0
    return 99
}

@_cdecl("runtime_runcatching_failure_lambda")
private func runtime_runcatching_failure_lambda(
    _: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = runtimeAllocateThrowable(message: "runcatching failure")
    return 0
}

@Suite(.serialized, .runtimeIsolation(.noReset))
struct RuntimeRunCatchingTests {
    @Test
    func testRunCatchingWrapsSuccessAsResult() {

        var thrown = 0
        let fn = unsafeBitCast(runtime_runcatching_success_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let resultRaw = runtimeResultRunCatching(fn, 0, &thrown)

        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 1)
        #expect(runtimeResultFailureFlag(resultRaw) == 0)
        #expect(runtimeResultValueOrNull(resultRaw) == 99)
    }

    @Test
    func testRunCatchingWrapsFailureWithoutThrowingOutward() {

        var thrown = 0
        let fn = unsafeBitCast(runtime_runcatching_failure_lambda as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int, to: Int.self)
        let resultRaw = runtimeResultRunCatching(fn, 0, &thrown)

        #expect(thrown == 0)
        #expect(runtimeResultSuccessFlag(resultRaw) == 0)
        #expect(runtimeResultFailureFlag(resultRaw) == 1)
        #expect(runtimeResultExceptionOrNull(resultRaw) != runtimeNullSentinelInt)
    }
}
#endif
