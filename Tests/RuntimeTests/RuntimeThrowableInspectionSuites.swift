@testable import Runtime
import Testing

/// Regression coverage for a bug where `kk_op_is`'s nominal-type branch always
/// returned a match for any RuntimeThrowableBox-based exception, regardless of
/// the requested catch type. This meant `catch (e: IllegalStateException)`
/// incorrectly caught a `ClassCastException` (or any other exception whose
/// hierarchy lookup missed), because the "unknown nominal token" fallback
/// unconditionally returned 1 even when the throwable's real hierarchy was
/// known and simply didn't contain the requested type.
@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeExceptionTypeDiscriminationTests {
    private static let stringBaseToken = 2

    private func throwableBox(from raw: Int) -> RuntimeThrowableBox? {
        guard let ptr = UnsafeMutableRawPointer(bitPattern: raw) else { return nil }
        return tryCast(ptr, to: RuntimeThrowableBox.self)
    }

    @Test func stringIndexOutOfBoundsExceptionMatchesOnlyItsHierarchy() {
        let thrown = runtimeAllocateStringIndexOutOfBoundsException(message: "bad index")
        for fqName in [
            "java.lang.StringIndexOutOfBoundsException",
            "kotlin.IndexOutOfBoundsException",
            "kotlin.RuntimeException",
            "kotlin.Exception",
            "kotlin.Throwable",
        ] {
            #expect(kk_op_is(thrown, nominalTypeToken(for: fqName)) == 1)
        }
        for fqName in ["kotlin.ArrayIndexOutOfBoundsException", "kotlin.IllegalArgumentException"] {
            #expect(kk_op_is(thrown, nominalTypeToken(for: fqName)) == 0)
        }
        let arrayBounds = runtimeAllocateArrayIndexOutOfBoundsException(message: "bad index")
        #expect(kk_op_is(arrayBounds, nominalTypeToken(for: "java.lang.StringIndexOutOfBoundsException")) == 0)
    }

    // MARK: - kk_op_cast: `(42 as Any) as String` style failure (the reported repro)

    @Test func failedAsCastThrowsTypedClassCastException() throws {
        var thrown = 0
        let result = kk_op_cast(42, Self.stringBaseToken, &thrown)

        #expect(result == 0)
        #expect(thrown != 0)
        let box = try #require(throwableBox(from: thrown))
        #expect(runtimeThrowableBoxHasExactType(box, RuntimeClassCastExceptionBox.self))
    }

    @Test func classCastExceptionMatchesItsOwnHierarchy() {
        var thrown = 0
        _ = kk_op_cast(42, Self.stringBaseToken, &thrown)

        for fqName in [
            "kotlin.ClassCastException",
            "kotlin.RuntimeException",
            "kotlin.Exception",
            "kotlin.Throwable",
        ] {
            #expect(
                kk_op_is(thrown, nominalTypeToken(for: fqName)) == 1,
                "ClassCastException should satisfy an is/catch check for \(fqName)"
            )
        }
    }

    /// The exact bug from the report: `catch (e: IllegalStateException)` must NOT
    /// catch a ClassCastException — they are unrelated sibling RuntimeException
    /// subtypes, not a super/subtype pair.
    @Test func classCastExceptionDoesNotMatchUnrelatedSiblingTypes() {
        var thrown = 0
        _ = kk_op_cast(42, Self.stringBaseToken, &thrown)

        for fqName in [
            "kotlin.IllegalStateException",
            "kotlin.IllegalArgumentException",
            "kotlin.ArithmeticException",
            "kotlin.NoSuchElementException",
        ] {
            #expect(
                kk_op_is(thrown, nominalTypeToken(for: fqName)) == 0,
                "ClassCastException must not satisfy an is/catch check for unrelated \(fqName)"
            )
        }
    }

    // MARK: - General nominalBase discrimination (not ClassCastException-specific)

    /// Confirms the underlying `kk_op_is` fix generalizes to every typed
    /// RuntimeThrowableBox subclass (STDLIB-LOG-149 and friends), not just the
    /// newly-typed ClassCastException.
    @Test func illegalStateExceptionDoesNotMatchUnrelatedSiblingTypes() {
        let thrown = runtimeAllocateIllegalStateException(message: "bad state")

        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.IllegalStateException")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.Exception")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.ClassCastException")) == 0)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.ArithmeticException")) == 0)
    }

    /// Untyped/generic throwables (allocated via the base `runtimeAllocateThrowable`,
    /// used throughout the runtime for internal errors with no dedicated Kotlin
    /// exception type) intentionally keep the broad "matches any catch clause"
    /// fallback, since the runtime genuinely cannot tell their Kotlin type. This
    /// pins down that the fix does not overcorrect into making these uncatchable.
    @Test func untypedThrowableStillMatchesAnyNominalCatchClauseByDesign() {
        let thrown = runtimeAllocateThrowable(message: "Some internal runtime error")

        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.IllegalStateException")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.ArithmeticException")) == 1)
    }

    /// `MalformedInputException` is an Exception subtype, so `catch (e: Exception)`
    /// matches it without also matching unrelated sibling types.
    @Test func malformedInputExceptionMatchesExceptionButNotUnrelatedSiblings() {
        let thrown = runtimeAllocateMalformedInputException()

        #expect(kk_op_is(thrown, nominalTypeToken(for: "java.nio.charset.MalformedInputException")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.text.CharacterCodingException")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.Exception")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.Throwable")) == 1)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.IllegalStateException")) == 0)
        #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.IllegalArgumentException")) == 0)
    }

    @Test func throwableHierarchyTypeIDsAreCachedAcrossIsChecks() {
        let box = CountingThrowableBox(message: "count me")
        let thrown = runtimeRegisterThrowable(box)

        for _ in 0..<3 {
            #expect(kk_op_is(thrown, nominalTypeToken(for: "test.CountingException")) == 1)
            #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.Exception")) == 1)
            #expect(kk_op_is(thrown, nominalTypeToken(for: "kotlin.IllegalStateException")) == 0)
        }
        #expect(box.hierarchyAccessCount == 1)
    }
}

private final class CountingThrowableBox: RuntimeThrowableBox {
    private(set) var hierarchyAccessCount = 0

    init(message: String?) {
        super.init(message: message)
    }

    override var exceptionFQName: String {
        "test.CountingException"
    }

    override var exceptionHierarchyFQNames: [String] {
        hierarchyAccessCount += 1
        return [
            "test.CountingException",
            "kotlin.Exception",
            "kotlin.Throwable",
        ]
    }
}

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeNativeStackTraceAddressesTests {
    @Test func stackTraceOperationsRejectReleasedAndWrongTypeHandles() throws {
        let wrong = registerRuntimeObject(RuntimeStringBox("not a throwable"))
        defer { _ = runtimeReleaseObject(wrong) }
        let object = RuntimeObjectBox(length: 0, classID: 123)
        let raw = registerRuntimeObject(object)
        object.throwableStackTraceAddresses = [11, 22]
        let liveRaw = kk_native_getStackTraceAddresses(raw)
        defer { _ = runtimeReleaseObject(liveRaw) }
        let liveList = try #require(resolveRuntimeHandle(liveRaw, as: RuntimeListBox.self))
        #expect(liveList.elements == [11, 22])

        object.throwableWritableStackTrace = false
        #expect(__kk_throwable_captureStackTrace(raw) == raw)
        #expect(object.throwableStackTraceAddresses == [])
        object.throwableStackTraceAddresses = [33]
        #expect(runtimeReleaseObject(raw))
        withExtendedLifetime(object) {
            #expect(__kk_throwable_captureStackTrace(raw) == raw)
            #expect(__kk_throwable_captureStackTrace(wrong) == wrong)
            #expect(object.throwableStackTraceAddresses == [33])
        }
        object.throwableWritableStackTrace = true
        // The original object is deliberately still alive, so its address
        // cannot be reused by the result-list allocations below.
        for invalidRaw in [raw, wrong, 0, runtimeNullSentinelInt] {
            let listRaw = kk_native_getStackTraceAddresses(invalidRaw)
            defer { _ = runtimeReleaseObject(listRaw) }
            let list = try #require(resolveRuntimeHandle(listRaw, as: RuntimeListBox.self))
            #expect(list.elements.isEmpty)
        }
        withExtendedLifetime(object) {}
    }

    @Test func getStackTraceAddressesReturnsRuntimeList() throws {
        let throwableRaw = runtimeAllocateThrowable(message: "captured")
        let raw = kk_native_getStackTraceAddresses(throwableRaw)
        let ptr = try #require(UnsafeMutableRawPointer(bitPattern: raw))
        let list = try #require(tryCast(ptr, to: RuntimeListBox.self))
        let throwablePtr = try #require(UnsafeMutableRawPointer(bitPattern: throwableRaw))
        let throwable = try #require(tryCast(throwablePtr, to: RuntimeThrowableBox.self))

        #expect(!list.elements.isEmpty)
        #expect(list.elements == throwable.stackTraceAddresses)
    }
}

@Suite(.runtimeIsolation(.gcAndMetadata))
struct RuntimeThrowableRegisteredHandleTests {
    @Test func throwableReadersKeepSourceNativeAndUnregisteredSemantics() throws {
        let throwableID = runtimeStableNominalTypeID(fqName: "kotlin.Throwable")
        let sourceID = runtimeStableNominalTypeID(fqName: "kotlin.IllegalStateException")
        runtimeRegisterTypeEdge(childTypeID: sourceID, parentTypeID: throwableID)
        let source = RuntimeObjectBox(length: 0, classID: sourceID)
        source.throwableMessage = "source"
        let sourceRaw = registerRuntimeObject(source)
        let nativeRaw = runtimeAllocateThrowable(message: "native")
        let native = try #require(resolveRuntimeHandle(nativeRaw, as: RuntimeThrowableBox.self))
        let wrong = registerRuntimeObject(RuntimeStringBox("not a Throwable"))
        let tagged = kk_box_int(12_345)
        defer {
            _ = runtimeReleaseObject(wrong)
            _ = runtimeReleaseObject(tagged)
        }
        _ = try #require(runtimePrimitiveBoxBasePointer(from: tagged))
        #expect(runtimeIsThrowableRaw(sourceRaw))
        #expect(runtimeIsThrowableRaw(nativeRaw))
        #expect(runtimeStringFromRaw(__kk_throwable_toString(sourceRaw)) == "java.lang.IllegalStateException: source")
        #expect(runtimeStringFromRaw(__kk_throwable_toString(nativeRaw)) == "java.lang.Throwable: native")

        for name in ["kotlin.Error", "kotlin.io.AccessDeniedException",
                     "java.nio.charset.MalformedInputException", "kotlin.text.CharacterCodingException"] {
            #expect(runtimeSourceThrowableQualifiedName(for: runtimeStableNominalTypeID(fqName: name)) == name)
        }
        let customName = "test.OwnException"
        let token = runtimeNominalTypeToken(sourceID)
        _ = __kk_kclass_register_metadata(token, runtimeMakeStringRaw(customName), runtimeMakeStringRaw("OwnException"), 0, 0, 0, 0, 0)
        #expect(runtimeSourceThrowableQualifiedName(for: sourceID) == customName)
        #expect(runtimeStringFromRaw(__kk_throwable_toString(sourceRaw)) == "test.OwnException: source")

        #expect(runtimeReleaseObject(sourceRaw))
        #expect(runtimeReleaseObject(nativeRaw))
        withExtendedLifetime((source, native)) {
            for raw in [sourceRaw, nativeRaw, wrong, tagged, 0, runtimeNullSentinelInt] {
                #expect(!runtimeIsThrowableRaw(raw))
                var thrown = 123
                #expect(runtimeStringFromRaw(__kk_throwable_toString(raw, &thrown)) == "kotlin.Throwable")
                #expect(thrown == 0)
            }
        }
    }
}
