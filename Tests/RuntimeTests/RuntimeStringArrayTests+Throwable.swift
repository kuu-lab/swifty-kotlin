#if canImport(Testing)
@testable import Runtime
import Testing
import Foundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

extension RuntimeStringArrayTests {
    private func captureStandardError(_ block: () -> Void) -> String {
        let pipe = Pipe()
        let savedFD = dup(STDERR_FILENO)
        fflush(nil)
        dup2(pipe.fileHandleForWriting.fileDescriptor, STDERR_FILENO)
        block()
        fflush(nil)
        dup2(savedFD, STDERR_FILENO)
        close(savedFD)
        pipe.fileHandleForWriting.closeFile()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }


    // MARK: - __kk_throwable_new

    @Test
    func testThrowableNewCreatesThrowable() {
        let msg = makeRuntimeString("error occurred")
        let throwable = __kk_throwable_new(msg)
        #expect(throwable as UnsafeMutableRawPointer? != nil)
        let output = capturePrintln { kk_println_any(throwable) }
        #expect(output.contains("error occurred"))
    }

    @Test
    func testThrowableNewWithNilUsesDefaultMessage() {
        let throwable = __kk_throwable_new(nil)
        #expect(throwable as UnsafeMutableRawPointer? != nil)
        #expect(__kk_throwable_message(Int(bitPattern: throwable)) == runtimeNullSentinelInt)
        let output = capturePrintln { kk_println_any(throwable) }
        #expect(output.contains("Throwable"))
    }

    @Test
    func testThrowableNewCauseUsesCauseToStringAndPreservesCause() {
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("root cause")))
        let throwable = Int(bitPattern: __kk_throwable_new_cause(cause))

        #expect(runtimeTestStringValue(__kk_throwable_message(throwable)) == "java.lang.Throwable: root cause")
        #expect(__kk_throwable_cause(throwable) == cause)
    }

    @Test
    func testThrowableNewCauseWithNilPreservesNullMessageAndCause() {
        let causeOnly = Int(bitPattern: __kk_throwable_new_cause(runtimeNullSentinelInt))
        let messageCause = Int(bitPattern: __kk_throwable_new_with_cause(nil, runtimeNullSentinelInt))

        for throwable in [causeOnly, messageCause] {
            #expect(__kk_throwable_message(throwable) == runtimeNullSentinelInt)
            #expect(__kk_throwable_cause(throwable) == runtimeNullSentinelInt)
        }
    }

    private typealias CharSequenceLength = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int
    private typealias CharSequenceGet = @convention(c) (Int, Int, UnsafeMutablePointer<Int>?) -> Int
    private typealias CharSequenceSubSequence = @convention(c) (Int, Int, Int, UnsafeMutablePointer<Int>?) -> Int

    @Test
    func testThrowableMessageDispatchesAsCharSequence() throws {
        let message = __kk_throwable_message(runtimeAllocateThrowable(message: "cannot be cast"))
        let get = kk_itable_lookup(message, 0, 0)
        let subSequence = kk_itable_lookup(message, 0, 1)
        let length = kk_itable_lookup(message, 0, 2)
        try #require(get != 0 && subSequence != 0 && length != 0)

        var thrown = 0
        #expect(unsafeBitCast(length, to: CharSequenceLength.self)(message, &thrown) == 14)
        #expect(unsafeBitCast(get, to: CharSequenceGet.self)(message, 0, &thrown) == 99)
        let slice = unsafeBitCast(subSequence, to: CharSequenceSubSequence.self)(message, 0, 6, &thrown)
        #expect(runtimeTestStringValue(slice) == "cannot")
        #expect(thrown == 0)
    }

    @Test
    func testCoroutineNameDispatchesAsCharSequence() throws {
        let element = kk_coroutine_name_create(Int(bitPattern: makeRuntimeString("worker")))

        for name in [kk_coroutine_name_get(element), kk_context_get_name(element)] {
            let length = kk_itable_lookup(name, 0, 2)
            try #require(length != 0)

            var thrown = 0
            #expect(unsafeBitCast(length, to: CharSequenceLength.self)(name, &thrown) == 6)
            #expect(thrown == 0)
        }
    }

    /// JVM parity: `Throwable(message)` keeps the argument String's reference,
    /// so the getter returns the same handle it was constructed with.
    @Test
    func testThrowableMessagePreservesArgumentStringIdentity() {
        let msg = makeRuntimeString("identity")
        let messageRaw = Int(bitPattern: msg)

        for throwable in [
            Int(bitPattern: __kk_throwable_new(msg)),
            Int(bitPattern: __kk_throwable_new_with_cause(msg, runtimeNullSentinelInt)),
            kk_illegal_state_exception_new_message(messageRaw),
        ] {
            #expect(__kk_throwable_message(throwable) == messageRaw)
            #expect(__kk_throwable_message(throwable) == __kk_throwable_message(throwable))
        }
    }

    /// Synthesized messages (cause-only ctor) are materialized once and cached,
    /// so repeated getter calls return one stable String handle.
    @Test
    func testThrowableSynthesizedMessageIsStableAcrossGetterCalls() {
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("inner")))
        let throwable = Int(bitPattern: __kk_throwable_new_cause(cause))

        let first = __kk_throwable_message(throwable)
        #expect(first != runtimeNullSentinelInt)
        #expect(__kk_throwable_message(throwable) == first)
    }

    /// Runtime-allocated throwables have no Kotlin vtable; the open `message`
    /// and `cause` getter slots must resolve to raw-ABI runtime bridges.
    @Test
    func testThrowableVtableLookupResolvesMessageAndCauseSlots() {
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("inner")))
        let throwable = Int(bitPattern: __kk_throwable_new_with_cause(makeRuntimeString("outer"), cause))
        typealias Getter = @convention(c) (Int, UnsafeMutablePointer<Int>?) -> Int

        let messageGetter = unsafeBitCast(
            kk_vtable_lookup(throwable, RuntimeThrowableVtableSlot.message),
            to: Getter.self
        )
        var thrown = -1
        #expect(runtimeTestStringValue(messageGetter(throwable, &thrown)) == "outer")
        #expect(thrown == 0)

        let causeGetter = unsafeBitCast(
            kk_vtable_lookup(throwable, RuntimeThrowableVtableSlot.cause),
            to: Getter.self
        )
        #expect(causeGetter(throwable, nil) == cause)

        let noMessage = Int(bitPattern: __kk_throwable_new(nil))
        #expect(messageGetter(noMessage, nil) == runtimeNullSentinelInt)
    }

    @Test
    func testThrowableIsCancellationReturnsFalseForNil() {
        #expect(kk_throwable_is_cancellation(0) == 0)
    }

    @Test
    func testThrowableIsCancellationReturnsFalseForRegularThrowable() {
        let throwable = __kk_throwable_new(makeRuntimeString("not cancellation"))
        let raw = Int(bitPattern: throwable)
        #expect(kk_throwable_is_cancellation(raw) == 0)
    }

    @Test
    func testThrowableAddSuppressedPreservesInsertionOrder() {
        let primary = Int(bitPattern: __kk_throwable_new(makeRuntimeString("primary")))
        let suppressed1 = Int(bitPattern: __kk_throwable_new(makeRuntimeString("suppressed1")))
        let suppressed2 = Int(bitPattern: __kk_throwable_new(makeRuntimeString("suppressed2")))

        _ = __kk_throwable_appendSuppressed(primary, suppressed1)
        _ = __kk_throwable_appendSuppressed(primary, suppressed2)

        let suppressed = __kk_throwable_suppressedRaw(primary)
        #expect(kk_array_size(suppressed) == 2)

        var thrown = 0
        #expect(kk_array_get(suppressed, 0, &thrown) == suppressed1)
        #expect(thrown == 0)
        #expect(kk_array_get(suppressed, 1, &thrown) == suppressed2)
        #expect(thrown == 0)
    }

    @Test
    func testSuppressedSnapshotsKeepFreshArrayStorageAndManagedFields() throws {
        let child1 = Int(bitPattern: __kk_throwable_new(makeRuntimeString("child1")))
        let child2 = Int(bitPattern: __kk_throwable_new(makeRuntimeString("child2")))
        let nativeRaw = Int(bitPattern: __kk_throwable_new(makeRuntimeString("native")))
        let native = try #require(runtimeThrowableBox(from: nativeRaw))
        let object = RuntimeObjectBox(length: 0, classID: runtimeStableNominalTypeID(fqName: "sample.ThrowableSnapshot"))
        let objectRaw = registerRuntimeObject(object)
        // Populate the held boxes directly; this test does not exercise or
        // change raw child-publication/append ownership semantics.
        native.suppressed = [child1, child2]
        object.throwableSuppressed = [child1, child2]

        func check(_ raw: Int, expected: [Int]) throws {
            let first = __kk_throwable_suppressedRaw(raw)
            let second = __kk_throwable_suppressedRaw(raw)
            #expect(first != second)
            let array = try #require(runtimeArrayBox(from: first))
            let other = try #require(runtimeArrayBox(from: second))
            #expect(array.elements == expected)
            #expect(other.elements == expected)
            let fields: [Int: UInt] = runtimeStorage.withGCLock { state in
                let key = UInt(bitPattern: first)
                guard state.objectPointers.contains(key),
                      let storageID = state.arrayStorageByOwner[key] else { return [-1: 0] }
                return state.retainedArrayHeapFields[storageID]?.fields ?? [:]
            }
            #expect(fields == Dictionary(uniqueKeysWithValues: expected.enumerated().map { ($0.offset, UInt(bitPattern: $0.element)) }))
            if !expected.isEmpty {
                array[0] = child2
                #expect(other.elements == expected)
                #expect(runtimeArrayBox(from: __kk_throwable_suppressedRaw(raw))?.elements == expected)
            }
        }

        try check(nativeRaw, expected: [child1, child2])
        try check(objectRaw, expected: [child1, child2])
        native.suppressionEnabled = false
        object.throwableSuppressionEnabled = false
        try check(nativeRaw, expected: [])
        try check(objectRaw, expected: [])
        try check(0, expected: [])
        try check(registerRuntimeObject(RuntimeIntBox(123)), expected: [])
    }

    @Test
    func testThrowableAddSuppressedRejectsSelfSuppression() {
        let primary = Int(bitPattern: __kk_throwable_new(makeRuntimeString("primary")))

        _ = __kk_throwable_appendSuppressed(primary, primary)

        let suppressed = __kk_throwable_suppressedRaw(primary)
        #expect(kk_array_size(suppressed) == 0)
    }

    @Test
    func testThrowableAddSuppressedIgnoresNullAndInvalidHandles() {
        let primary = Int(bitPattern: __kk_throwable_new(makeRuntimeString("primary")))

        _ = __kk_throwable_appendSuppressed(primary, runtimeNullSentinelInt)
        _ = __kk_throwable_appendSuppressed(primary, 0)
        _ = __kk_throwable_appendSuppressed(primary, 123456789)
        _ = __kk_throwable_appendSuppressed(runtimeNullSentinelInt, primary)
        _ = __kk_throwable_appendSuppressed(123456789, primary)

        let suppressed = __kk_throwable_suppressedRaw(primary)
        #expect(kk_array_size(suppressed) == 0)
    }

    @Test
    func testThrowableRawStackFramesReturnsQualifiedHeaderAndSavedFrames() throws {
        let throwable = Int(bitPattern: __kk_throwable_new(makeRuntimeString("print me")))

        let frames = __kk_throwable_rawStackFrames(throwable)
        let box = try #require(throwableBox(from: throwable))
        #expect(kk_array_size(frames) == box.stackTraceAddresses.count + 1)

        var thrown = 0
        let frameRaw = kk_array_get(frames, 0, &thrown)
        #expect(thrown == 0)
        #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: frameRaw)) == "java.lang.Throwable: print me")
        let savedLines = runtimeThrowableStackFrameLines(box.stackTraceAddresses)
        #expect(!savedLines.isEmpty)
        for (index, savedLine) in savedLines.enumerated() {
            let raw = kk_array_get(frames, index + 1, &thrown)
            #expect(extractString(from: UnsafeMutableRawPointer(bitPattern: raw)) == savedLine)
            #expect(savedLine.hasPrefix("\tat "))
        }
    }

    @Test
    func testPrintStderrWritesMessageToStandardError() {
        let message = rawFromRuntimeString("print me")

        let output = captureStandardError {
            #expect(__kk_printStderr(message) == 0)
        }

        #expect(output == "print me")
    }

    // MARK: - __kk_throwable_initCause (KUU-4321 JVM guards)

    /// `java.lang.Throwable.initCause` returns the receiver and stores the
    /// cause on the first call for an uninitialized throwable.
    @Test
    func testThrowableInitCauseStoresCauseAndReturnsReceiver() {
        let throwable = Int(bitPattern: __kk_throwable_new(makeRuntimeString("e")))
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("c")))
        var thrown = 0

        let result = __kk_throwable_initCause(throwable, cause, &thrown)

        #expect(thrown == 0)
        #expect(result == throwable)
        #expect(__kk_throwable_cause(throwable) == cause)
    }

    /// Self-causation throws IllegalArgumentException("Self-causation not
    /// permitted") whose own cause is the receiver, like the JDK.
    @Test
    func testThrowableInitCauseRejectsSelfCausation() throws {
        let throwable = Int(bitPattern: __kk_throwable_new(makeRuntimeString("e")))
        var thrown = 0

        _ = __kk_throwable_initCause(throwable, throwable, &thrown)

        #expect(thrown != 0)
        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let guardBox = try #require(tryCast(ptr, to: RuntimeThrowableBox.self))
        #expect(runtimeThrowableBoxHasExactType(guardBox, RuntimeIllegalArgumentExceptionBox.self))
        #expect(runtimeTestStringValue(__kk_throwable_message(thrown)) == "Self-causation not permitted")
        #expect(__kk_throwable_cause(thrown) == throwable)
        // The failed call must not have stored the self-cause.
        #expect(__kk_throwable_cause(throwable) == runtimeNullSentinelInt)
    }

    /// `initCause(null)` succeeds once but still initializes the slot, so a
    /// second `initCause` fails with IllegalStateException ("...with a null").
    @Test
    func testThrowableInitCauseNullCountsAsInitialized() throws {
        let throwable = Int(bitPattern: __kk_throwable_new(makeRuntimeString("e")))
        var thrown = 0

        let first = __kk_throwable_initCause(throwable, runtimeNullSentinelInt, &thrown)
        #expect(thrown == 0)
        #expect(first == throwable)
        #expect(__kk_throwable_cause(throwable) == runtimeNullSentinelInt)

        // A second `initCause(null)` hits the overwrite guard; `Objects.toString`
        // renders the null argument as "a null".
        _ = __kk_throwable_initCause(throwable, runtimeNullSentinelInt, &thrown)

        #expect(thrown != 0)
        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let guardBox = try #require(tryCast(ptr, to: RuntimeThrowableBox.self))
        #expect(runtimeThrowableBoxHasExactType(guardBox, RuntimeIllegalStateExceptionBox.self))
        #expect(
            runtimeTestStringValue(__kk_throwable_message(thrown))
                == "Can't overwrite cause with a null"
        )
        #expect(__kk_throwable_cause(thrown) == throwable)
        #expect(__kk_throwable_cause(throwable) == runtimeNullSentinelInt)
    }

    /// A cause-taking constructor marks the slot initialized even when the
    /// cause argument is null, so `initCause` must fail immediately.
    @Test
    func testThrowableInitCauseAfterConstructorWithNullCause() throws {
        let throwable = Int(bitPattern: __kk_throwable_new_with_cause(nil, runtimeNullSentinelInt))
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("c")))
        var thrown = 0

        _ = __kk_throwable_initCause(throwable, cause, &thrown)

        #expect(thrown != 0)
        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let guardBox = try #require(tryCast(ptr, to: RuntimeThrowableBox.self))
        #expect(runtimeThrowableBoxHasExactType(guardBox, RuntimeIllegalStateExceptionBox.self))
        #expect(
            runtimeTestStringValue(__kk_throwable_message(thrown))
                == "Can't overwrite cause with java.lang.Throwable: c"
        )
    }

    /// Overwriting an initialized cause reports the *argument's* toString in
    /// the IllegalStateException message, matching `Objects.toString(cause, "a null")`.
    @Test
    func testThrowableInitCauseOverwriteMessageUsesArgumentToString() throws {
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("root")))
        let throwable = Int(bitPattern: __kk_throwable_new_with_cause(makeRuntimeString("e"), cause))
        let second = Int(bitPattern: __kk_throwable_new(makeRuntimeString("second")))
        var thrown = 0

        _ = __kk_throwable_initCause(throwable, second, &thrown)

        #expect(thrown != 0)
        #expect(
            runtimeTestStringValue(__kk_throwable_message(thrown))
                == "Can't overwrite cause with java.lang.Throwable: second"
        )
        // The original constructor cause is preserved.
        #expect(__kk_throwable_cause(throwable) == cause)
    }

    /// `initCause(this)` on an already-initialized throwable hits the
    /// overwrite guard first, like the JDK's check order.
    @Test
    func testThrowableInitCauseSelfAfterInitThrowsIllegalState() throws {
        let throwable = Int(bitPattern: __kk_throwable_new(makeRuntimeString("e")))
        let cause = Int(bitPattern: __kk_throwable_new(makeRuntimeString("c")))
        var thrown = 0
        _ = __kk_throwable_initCause(throwable, cause, &thrown)
        #expect(thrown == 0)

        _ = __kk_throwable_initCause(throwable, throwable, &thrown)

        #expect(thrown != 0)
        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: thrown))
        let guardBox = try #require(tryCast(ptr, to: RuntimeThrowableBox.self))
        #expect(runtimeThrowableBoxHasExactType(guardBox, RuntimeIllegalStateExceptionBox.self))
        #expect(
            runtimeTestStringValue(__kk_throwable_message(thrown))
                == "Can't overwrite cause with java.lang.Throwable: e"
        )
    }

    @Test(arguments: [false, true], [false, true])
    func testThrowableCauseWritesPreserveStorageAndInitialization(targetIsObject: Bool, sourceIsObject: Bool) throws {
        // Actual registered native and source-object throwable representations.
        func makeReceiver(_ isObject: Bool, name: String) -> Int {
            if isObject {
                return registerRuntimeObject(RuntimeObjectBox(
                    length: 0, classID: runtimeStableNominalTypeID(fqName: name)
                ))
            }
            return Int(bitPattern: __kk_throwable_new(nil))
        }

        let target = makeReceiver(targetIsObject, name: "sample.CauseTarget.\(sourceIsObject)")
        let targetRoot = RuntimeGCRootedValue(target)
        let source = makeReceiver(sourceIsObject, name: "sample.CauseSource.\(targetIsObject)")
        let sourceRoot = RuntimeGCRootedValue(source)
        let cause = Int(bitPattern: __kk_throwable_new(nil))
        let causeRoot = RuntimeGCRootedValue(cause)
        let adopted = makeReceiver(targetIsObject, name: "sample.CauseAdopted.\(sourceIsObject)")
        let adoptedRoot = RuntimeGCRootedValue(adopted)
        let initializedTarget = makeReceiver(targetIsObject, name: "sample.CauseInitialized.\(sourceIsObject)")
        let initializedRoot = RuntimeGCRootedValue(initializedTarget)
        defer { withExtendedLifetime([targetRoot, sourceRoot, causeRoot, adoptedRoot, initializedRoot]) {} }

        func initialized(_ raw: Int) throws -> Bool {
            let ptr = try #require(UnsafeMutableRawPointer(bitPattern: raw))
            if let throwable = tryCast(ptr, to: RuntimeThrowableBox.self) {
                return throwable.causeInitialized
            }
            return try #require(tryCast(ptr, to: RuntimeObjectBox.self)).throwableCauseInitialized
        }

        // Adoption preserves an uninitialized source, including on a source-object target.
        #expect(runtimeIsThrowableRaw(target) == !targetIsObject)
        #expect(runtimeIsThrowableRaw(adopted) == !targetIsObject)
        #expect(runtimeIsThrowableRaw(initializedTarget) == !targetIsObject)
        #expect(__kk_throwable_adoptCause(adopted, source) == adopted)
        #expect(try !initialized(adopted))
        #expect(runtimeIsThrowableRaw(adopted))
        #expect(__kk_throwable_setCause(target, cause) == target)
        #expect(runtimeIsThrowableRaw(target))
        #expect(try initialized(target))
        #expect(__kk_throwable_adoptCause(target, source) == target)
        #expect(try !initialized(target))
        #expect(__kk_throwable_cause(target) == runtimeNullSentinelInt)

        var thrown = 0
        #expect(__kk_throwable_initCause(initializedTarget, cause, &thrown) == initializedTarget)
        #expect(thrown == 0)
        #expect(try initialized(initializedTarget))
        #expect(runtimeIsThrowableRaw(initializedTarget))
        #expect(__kk_throwable_cause(initializedTarget) == cause)
        #expect(__kk_throwable_initCause(target, cause, &thrown) == target)
        #expect(thrown == 0)
        #expect(try initialized(target))
        #expect(__kk_throwable_cause(target) == cause)
        #expect(runtimeIsThrowableRaw(target))

        // Initialized null and concrete source causes are copied exactly.
        for value in [runtimeNullSentinelInt, 0, cause] {
            #expect(__kk_throwable_setCause(source, value) == source)
            #expect(__kk_throwable_adoptCause(target, source) == target)
            #expect(try initialized(target))
            #expect(__kk_throwable_cause(target) == (value == 0 ? runtimeNullSentinelInt : value))
            #expect(runtimeIsThrowableRaw(source))
            #expect(runtimeIsThrowableRaw(target))
        }
    }
}
#endif
