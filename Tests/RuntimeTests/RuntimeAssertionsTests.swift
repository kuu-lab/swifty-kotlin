import Foundation
@testable import Runtime
import Testing

private func makeRuntimeString(_ value: String) -> Int {
    value.withCString { cstr in
        cstr.withMemoryRebound(to: UInt8.self, capacity: value.utf8.count) { pointer in
            Int(bitPattern: kk_string_from_utf8(pointer, Int32(value.utf8.count)))
        }
    }
}

private func runtimeBox<T: AnyObject>(from raw: Int, as type: T.Type) -> T? {
    guard let pointer = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
    return tryCast(pointer, to: type)
}

enum ThrowableBoxKind: CaseIterable, Sendable {
    case assertionError
    case illegalState
    case illegalArgument
    case invalidParameter
    case noWhenBranchMatched
    case concurrentModification
    case malformedInput
    case invalidMutability
    case arrayIndexOutOfBounds
    case negativeArraySize

    var renderedName: String {
        switch self {
        case .assertionError: "AssertionError"
        case .illegalState: "IllegalStateException"
        case .illegalArgument: "IllegalArgumentException"
        case .invalidParameter: "InvalidParameterException"
        case .noWhenBranchMatched: "NoWhenBranchMatchedException"
        case .concurrentModification: "ConcurrentModificationException"
        case .malformedInput: "MalformedInputException"
        case .invalidMutability: "InvalidMutabilityException"
        case .arrayIndexOutOfBounds: "ArrayIndexOutOfBoundsException"
        case .negativeArraySize: "NegativeArraySizeException"
        }
    }

    var fqName: String {
        switch self {
        case .assertionError: "kotlin.AssertionError"
        case .illegalState: "kotlin.IllegalStateException"
        case .illegalArgument: "kotlin.IllegalArgumentException"
        case .invalidParameter: "java.security.InvalidParameterException"
        case .noWhenBranchMatched: "kotlin.NoWhenBranchMatchedException"
        case .concurrentModification: "kotlin.ConcurrentModificationException"
        case .malformedInput: "java.nio.charset.MalformedInputException"
        case .invalidMutability: "kotlin.native.concurrent.InvalidMutabilityException"
        case .arrayIndexOutOfBounds: "kotlin.ArrayIndexOutOfBoundsException"
        case .negativeArraySize: "kotlin.NegativeArraySizeException"
        }
    }

    var hierarchy: [String] {
        switch self {
        case .assertionError:
            ["kotlin.AssertionError", "kotlin.Error", "kotlin.Throwable"]
        case .illegalState:
            ["kotlin.IllegalStateException", "kotlin.RuntimeException", "kotlin.Exception", "kotlin.Throwable"]
        case .illegalArgument:
            ["kotlin.IllegalArgumentException", "kotlin.RuntimeException", "kotlin.Exception", "kotlin.Throwable"]
        case .invalidParameter:
            [
                "java.security.InvalidParameterException",
                "java.lang.IllegalArgumentException",
                "kotlin.IllegalArgumentException",
                "kotlin.RuntimeException",
                "kotlin.Exception",
                "kotlin.Throwable",
            ]
        case .noWhenBranchMatched:
            ["kotlin.NoWhenBranchMatchedException", "kotlin.RuntimeException", "kotlin.Exception", "kotlin.Throwable"]
        case .concurrentModification:
            ["kotlin.ConcurrentModificationException", "kotlin.RuntimeException", "kotlin.Exception", "kotlin.Throwable"]
        case .malformedInput:
            [
                "java.nio.charset.MalformedInputException",
                "java.nio.charset.CharacterCodingException",
                "kotlin.text.CharacterCodingException",
                "kotlin.Exception",
                "kotlin.Throwable",
            ]
        case .invalidMutability:
            [
                "kotlin.native.concurrent.InvalidMutabilityException",
                "kotlin.RuntimeException",
                "kotlin.Exception",
                "kotlin.Throwable",
            ]
        case .arrayIndexOutOfBounds:
            [
                "kotlin.ArrayIndexOutOfBoundsException",
                "kotlin.IndexOutOfBoundsException",
                "kotlin.RuntimeException",
                "kotlin.Exception",
                "kotlin.Throwable",
            ]
        case .negativeArraySize:
            ["kotlin.NegativeArraySizeException", "kotlin.RuntimeException", "kotlin.Exception", "kotlin.Throwable"]
        }
    }

    func make(message: String, cause: Int) -> RuntimeThrowableBox {
        switch self {
        case .assertionError: return RuntimeAssertionErrorBox(message: message, cause: cause)
        case .illegalState: return RuntimeIllegalStateExceptionBox(message: message, cause: cause)
        case .illegalArgument: return RuntimeIllegalArgumentExceptionBox(message: message, cause: cause)
        case .invalidParameter: return RuntimeInvalidParameterExceptionBox(message: message, cause: cause)
        case .noWhenBranchMatched: return RuntimeNoWhenBranchMatchedExceptionBox(message: message, cause: cause)
        case .concurrentModification: return RuntimeConcurrentModificationExceptionBox(message: message, cause: cause)
        case .malformedInput: return RuntimeMalformedInputExceptionBox(message: message, cause: cause)
        case .invalidMutability: return RuntimeInvalidMutabilityExceptionBox(message: message, cause: cause)
        case .arrayIndexOutOfBounds: return RuntimeArrayIndexOutOfBoundsExceptionBox(message: message, cause: cause)
        case .negativeArraySize: return RuntimeNegativeArraySizeExceptionBox(message: message, cause: cause)
        }
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeAssertionsTests {
    @Test(arguments: ThrowableBoxKind.allCases)
    func testThrowableBoxReportsIdentityHierarchyAndCause(_ kind: ThrowableBoxKind) {
        let message = kind == .malformedInput ? runtimeMalformedInputExceptionDefaultMessage : "sample"
        let box = kind.make(message: message, cause: 0)
        #expect(box.exceptionFQName == kind.fqName)
        #expect(box.message == message)
        #expect(box.cause == 0)
        #expect(box.renderedMessage == "\(kind.renderedName): \(message)")
        #expect(box.exceptionHierarchyFQNames == kind.hierarchy)
        #expect(runtimeValueIsThrowableBox(box))

        let caused = kind.make(message: message, cause: 42)
        #expect(caused.cause == 42)
        #expect(caused.message == message)

        let empty = kind.make(message: "", cause: 0)
        #expect(empty.renderedMessage == "\(kind.renderedName): ")
        #expect(empty.cause == 0)
    }

    @Test
    func testNoWhenBranchMatchedExceptionRuntimeConstructors() throws {
        let messageRaw = makeRuntimeString("missing")
        let messageOnly = kk_no_when_branch_matched_exception_new_message(messageRaw)
        let noArg = kk_no_when_branch_matched_exception_new()
        let withCause = kk_no_when_branch_matched_exception_new_message_cause(messageRaw, noArg)
        let causeOnly = kk_no_when_branch_matched_exception_new_cause(noArg)

        let messageOnlyBox = try #require(
            runtimeBox(from: messageOnly, as: RuntimeNoWhenBranchMatchedExceptionBox.self),
            "Expected typed NoWhenBranchMatchedException runtime boxes"
        )
        let withCauseBox = try #require(
            runtimeBox(from: withCause, as: RuntimeNoWhenBranchMatchedExceptionBox.self),
            "Expected typed NoWhenBranchMatchedException runtime boxes"
        )
        let causeOnlyBox = try #require(
            runtimeBox(from: causeOnly, as: RuntimeNoWhenBranchMatchedExceptionBox.self),
            "Expected typed NoWhenBranchMatchedException runtime boxes"
        )

        let noArgBox = try #require(
            runtimeBox(from: noArg, as: RuntimeNoWhenBranchMatchedExceptionBox.self)
        )
        #expect(noArgBox.message == nil)
        #expect(noArgBox.cause == 0)
        #expect(causeOnlyBox.message == "kotlin.NoWhenBranchMatchedException")
        for nullRaw in [0, runtimeNullSentinelInt] {
            let nullMessage = kk_no_when_branch_matched_exception_new_message(nullRaw)
            let nullWithCause = kk_no_when_branch_matched_exception_new_message_cause(nullRaw, noArg)
            let nullCause = kk_no_when_branch_matched_exception_new_cause(nullRaw)
            let nullBoth = kk_no_when_branch_matched_exception_new_message_cause(nullRaw, nullRaw)
            for (raw, expectedCause) in [(nullMessage, 0), (nullWithCause, noArg), (nullCause, 0), (nullBoth, 0)] {
                let box = try #require(runtimeBox(from: raw, as: RuntimeNoWhenBranchMatchedExceptionBox.self))
                #expect(box.message == nil)
                #expect(box.cause == expectedCause)
            }
        }

        #expect(messageOnlyBox.message == "missing")
        #expect(withCauseBox.message == "missing")
        #expect(withCauseBox.cause == noArg)
        #expect(causeOnlyBox.cause == noArg)
    }

    @Test
    func testConcurrentModificationExceptionRuntimeConstructors() throws {
        let messageRaw = makeRuntimeString("modified")
        let messageOnly = kk_concurrent_modification_exception_new_message(messageRaw)
        let noArg = kk_concurrent_modification_exception_new()
        let withCause = kk_concurrent_modification_exception_new_message_cause(messageRaw, noArg)
        let causeOnly = kk_concurrent_modification_exception_new_cause(noArg)

        let messageOnlyBox = try #require(
            runtimeBox(from: messageOnly, as: RuntimeConcurrentModificationExceptionBox.self),
            "Expected typed ConcurrentModificationException runtime boxes"
        )
        let noArgBox = try #require(
            runtimeBox(from: noArg, as: RuntimeConcurrentModificationExceptionBox.self),
            "Expected typed ConcurrentModificationException runtime boxes"
        )
        let withCauseBox = try #require(
            runtimeBox(from: withCause, as: RuntimeConcurrentModificationExceptionBox.self),
            "Expected typed ConcurrentModificationException runtime boxes"
        )
        let causeOnlyBox = try #require(
            runtimeBox(from: causeOnly, as: RuntimeConcurrentModificationExceptionBox.self),
            "Expected typed ConcurrentModificationException runtime boxes"
        )

        #expect(messageOnlyBox.message == "modified")
        #expect(noArgBox.message == nil)
        #expect(withCauseBox.message == "modified")
        #expect(withCauseBox.cause == noArg)
        #expect(causeOnlyBox.message == "java.util.ConcurrentModificationException")
        #expect(causeOnlyBox.cause == noArg)
    }

    @Test
    func testInvalidMutabilityExceptionRuntimeConstructor() throws {
        let messageRaw = makeRuntimeString("mutation blocked")
        let raw = kk_invalid_mutability_exception_new_message(messageRaw)
        let box = try #require(
            runtimeBox(from: raw, as: RuntimeInvalidMutabilityExceptionBox.self),
            "Expected a typed InvalidMutabilityException runtime box"
        )

        #expect(box.message == "mutation blocked")
        #expect(box.cause == 0)
    }

    @Test
    func testSourceBackedExceptionCauseOnlyConstructors() throws {
        let cause = kk_exception_new()

        #expect(runtimeBox(from: kk_error_new_cause(cause), as: RuntimeErrorBox.self) != nil)
        #expect(runtimeBox(from: kk_exception_new_cause(cause), as: RuntimeExceptionBox.self) != nil)
        #expect(runtimeBox(from: kk_illegal_argument_exception_new_cause(cause), as: RuntimeIllegalArgumentExceptionBox.self) != nil)
        #expect(runtimeBox(from: kk_illegal_state_exception_new_cause(cause), as: RuntimeIllegalStateExceptionBox.self) != nil)
        #expect(runtimeBox(from: kk_unsupported_operation_exception_new_cause(cause), as: RuntimeUnsupportedOperationExceptionBox.self) != nil)
        #expect(runtimeBox(from: kk_uninitialized_property_access_exception_new_cause(cause), as: RuntimeUninitializedPropertyAccessExceptionBox.self) != nil)
    }

    @Test
    func testIllegalStateExceptionCauseOnlyUsesJVMExceptionFQName() throws {
        let messageRaw = makeRuntimeString("root")
        let runtimeCause = kk_illegal_argument_exception_new_message(messageRaw)
        let runtimeWrapped = try #require(
            runtimeBox(from: kk_illegal_state_exception_new_cause(runtimeCause), as: RuntimeIllegalStateExceptionBox.self)
        )
        #expect(runtimeWrapped.message == "java.lang.IllegalArgumentException: root")

        let javaUtilCause = kk_no_such_element_exception_new_message(messageRaw)
        let javaUtilWrapped = try #require(
            runtimeBox(from: kk_illegal_state_exception_new_cause(javaUtilCause), as: RuntimeIllegalStateExceptionBox.self)
        )
        #expect(javaUtilWrapped.message == "java.util.NoSuchElementException: root")

        let genericCause = Int(bitPattern: __kk_throwable_new(UnsafeMutableRawPointer(bitPattern: messageRaw)))
        let genericWrapped = try #require(
            runtimeBox(from: kk_illegal_state_exception_new_cause(genericCause), as: RuntimeIllegalStateExceptionBox.self)
        )
        #expect(genericWrapped.message == "java.lang.Throwable: root")
    }

    @Test
    func testArrayIndexOutOfBoundsExceptionRuntimeConstructors() throws {
        let messageRaw = makeRuntimeString("bad index")
        let messageOnly = kk_array_index_out_of_bounds_exception_new_message(messageRaw)
        let noArg = kk_array_index_out_of_bounds_exception_new()

        let messageOnlyBox = try #require(
            runtimeBox(from: messageOnly, as: RuntimeArrayIndexOutOfBoundsExceptionBox.self),
            "Expected typed ArrayIndexOutOfBoundsException runtime boxes"
        )
        let noArgBox = try #require(
            runtimeBox(from: noArg, as: RuntimeArrayIndexOutOfBoundsExceptionBox.self),
            "Expected typed ArrayIndexOutOfBoundsException runtime boxes"
        )

        #expect(messageOnlyBox.message == "bad index")
        #expect(noArgBox.message == nil)
    }

    @Test
    func testStringIndexOutOfBoundsExceptionRuntimeConstructors() throws {
        let cases: [(Int, String?)] = [
            (kk_string_index_out_of_bounds_exception_new(), nil),
            (kk_string_index_out_of_bounds_exception_new_message(makeRuntimeString("bad index")), "bad index"),
            (kk_string_index_out_of_bounds_exception_new_message(runtimeNullSentinelInt), nil),
        ]
        for (raw, message) in cases {
            let box = try #require(runtimeBox(from: raw, as: RuntimeStringIndexOutOfBoundsExceptionBox.self))
            #expect(box.exceptionFQName == "java.lang.StringIndexOutOfBoundsException")
            #expect(box.message == message)
        }
    }

    @Test
    func testNegativeArraySizeExceptionRuntimeConstructors() throws {
        let messageRaw = makeRuntimeString("-1")
        let messageOnly = kk_negative_array_size_exception_new_message(messageRaw)
        let noArg = kk_negative_array_size_exception_new()

        let messageOnlyBox = try #require(
            runtimeBox(from: messageOnly, as: RuntimeNegativeArraySizeExceptionBox.self),
            "Expected typed NegativeArraySizeException runtime boxes"
        )
        let noArgBox = try #require(
            runtimeBox(from: noArg, as: RuntimeNegativeArraySizeExceptionBox.self),
            "Expected typed NegativeArraySizeException runtime boxes"
        )

        #expect(messageOnlyBox.message == "-1")
        #expect(noArgBox.message == nil)
    }

    @Test
    func testArrayNewCheckedRejectsNegativeSizeWithoutAllocating() throws {
        var thrown: Int = 0
        let result = withUnsafeMutablePointer(to: &thrown) { kk_array_new_checked(-1, $0) }
        #expect(result == 0)
        #expect(thrown != 0)

        let box = try #require(
            runtimeBox(from: thrown, as: RuntimeNegativeArraySizeExceptionBox.self),
            "Expected kk_array_new_checked to throw a typed NegativeArraySizeException box"
        )
        #expect(box.message == "-1")
    }

    @Test
    func testArrayNewCheckedZeroFillsReferenceSlots() {
        var thrown: Int = 0
        let result = withUnsafeMutablePointer(to: &thrown) { kk_array_new_checked(2, $0) }
        #expect(thrown == 0)
        #expect(result != 0)
        #expect(kk_array_get(result, 0, &thrown) == 0)
        #expect(kk_array_get(result, 1, &thrown) == 0)
        #expect(thrown == 0)
    }

    @Test
    func testArrayNewCheckedZeroSizeDoesNotThrow() {
        var thrown: Int = 0
        let result = withUnsafeMutablePointer(to: &thrown) { kk_array_new_checked(0, $0) }
        #expect(thrown == 0)
        #expect(result != 0)
        #expect(kk_array_size(result) == 0)
    }
}

private final class RuntimeNativeUnhandledExceptionHookTestState: @unchecked Sendable {
    private let lock = NSLock()
    private var capturedThrowable = 0

    func reset() {
        lock.lock()
        capturedThrowable = 0
        lock.unlock()
    }

    func record(_ throwableRaw: Int) {
        lock.lock()
        capturedThrowable = throwableRaw
        lock.unlock()
    }

    func captured() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return capturedThrowable
    }
}

private let runtimeNativeUnhandledExceptionHookTestState = RuntimeNativeUnhandledExceptionHookTestState()

private func resetRuntimeNativeUnhandledExceptionHookTestState() {
    runtimeNativeUnhandledExceptionHookTestState.reset()
    _ = kk_native_setUnhandledExceptionHook(0)
}

private func runtimeNativeUnhandledExceptionHook(
    _ throwableRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    runtimeNativeUnhandledExceptionHookTestState.record(throwableRaw)
    outThrown?.pointee = 0
    return 0
}

private func runtimeNativeUnhandledExceptionThrowingHook(
    _ throwableRaw: Int,
    _ outThrown: UnsafeMutablePointer<Int>?
) -> Int {
    outThrown?.pointee = throwableRaw
    return 0
}

private func runtimeThrowingCancellationHandler(_ failure: Int, _ cause: Int, _ outThrown: UnsafeMutablePointer<Int>?) -> Int {
    _ = cause
    outThrown?.pointee = failure
    return 0
}

@Suite(
    .runtimeIsolation(
        .gcOnly,
        resetAdditionalState: resetRuntimeNativeUnhandledExceptionHookTestState
    )
)
struct RuntimeNativeUnhandledExceptionHookTests {
    @Test func getAndSetUnhandledExceptionHookRoundTrip() {
        let hookRaw = unsafeBitCast(
            runtimeNativeUnhandledExceptionHook as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )

        #expect(kk_native_getUnhandledExceptionHook() == runtimeNullSentinelInt)
        #expect(kk_native_setUnhandledExceptionHook(hookRaw) == runtimeNullSentinelInt)
        #expect(kk_native_getUnhandledExceptionHook() == hookRaw)
        #expect(kk_native_setUnhandledExceptionHook(runtimeNullSentinelInt) == hookRaw)
        #expect(kk_native_getUnhandledExceptionHook() == runtimeNullSentinelInt)
    }

    @Test func processUnhandledExceptionInvokesRegisteredHook() {
        let hookRaw = unsafeBitCast(
            runtimeNativeUnhandledExceptionHook as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let throwableRaw = 0x1234

        _ = kk_native_setUnhandledExceptionHook(hookRaw)
        #expect(kk_native_processUnhandledException(throwableRaw, nil) == 0)

        #expect(runtimeNativeUnhandledExceptionHookTestState.captured() == throwableRaw)
    }

    @Test func processUnhandledExceptionPropagatesHookThrownChannel() {
        let hookRaw = unsafeBitCast(
            runtimeNativeUnhandledExceptionThrowingHook as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let throwableRaw = 0x5678
        var thrown = 0

        _ = kk_native_setUnhandledExceptionHook(hookRaw)
        #expect(kk_native_processUnhandledException(throwableRaw, &thrown) == 0)

        #expect(thrown == throwableRaw)
    }

    @Test func cancellationReportsHandlerFailureSeparatelyFromItsResult() {
        let hookRaw = unsafeBitCast(
            runtimeNativeUnhandledExceptionHook as @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        _ = kk_native_setUnhandledExceptionHook(hookRaw)
        let handle = __kk_cancellable_continuation_new(kk_coroutine_continuation_new(9003))
        let cause = runtimeAllocateCancellationException(message: "cancelled")
        let failure = runtimeAllocateIllegalStateException(message: "cancellation handler failed")
        let handlerFn = unsafeBitCast(
            runtimeThrowingCancellationHandler as @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int,
            to: Int.self
        )
        let handler = kk_function_create_1(handlerFn, failure, nil)
        var thrown = 0
        __kk_cancellable_continuation_invoke_on_cancellation(handle, handler, &thrown)
        #expect(thrown == 0)
        #expect(__kk_cancellable_continuation_cancel(handle, cause) == 1)
        #expect(runtimeNativeUnhandledExceptionHookTestState.captured() == failure)
        runtimeNativeUnhandledExceptionHookTestState.reset()
        #expect(__kk_cancellable_continuation_cancel(handle, cause) == 0)
        #expect(runtimeNativeUnhandledExceptionHookTestState.captured() == 0)
        _ = __kk_cancellable_continuation_get_result(handle, &thrown)
        #expect(thrown == cause)
        #expect(runtimeNativeUnhandledExceptionHookTestState.captured() == 0)
    }

    @Test func processUnhandledExceptionNoopsWithoutHook() {
        let throwableRaw = 0x9abc

        #expect(kk_native_processUnhandledException(throwableRaw, nil) == 0)
        #expect(runtimeNativeUnhandledExceptionHookTestState.captured() == 0)
    }
}
