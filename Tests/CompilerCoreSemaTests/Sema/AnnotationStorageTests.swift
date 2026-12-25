@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct FieldAnnotationStorageTests {
    @Test
    func acceptsExplicitStorageAndSetterOnlyFieldReferences() throws {
        _ = try semaContext(
            from: """
            @Target(AnnotationTarget.FIELD) annotation class FieldMark

            class Stored {
                @field:FieldMark val explicit: Int
                    field = 1
                    get() = 2

                @FieldMark var setterOnly: Int = 0
                    get() = 1
                    set(value) { field = value }
            }
            """,
            includeStdlib: false
        )
    }

    // KUU-2071: keep the issue's reproducers directly usable by the Kotlin oracle.
    static let implicit = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark

    interface StateHolder<S> {
        var state: S
    }

    open class Machine<S> : StateHolder<S> {
        @FieldMark
        final override var state: S

        constructor(initialState: S) {
            state = initialState
        }
    }
    """

    static let explicit = implicit.replacingOccurrences(of: "@FieldMark", with: "@field:FieldMark")

    static let fieldPresent = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark

    interface StateHolder<S> {
        var state: S
    }

    class Initialized<S>(initialState: S) : StateHolder<S> {
        @FieldMark
        final override var state: S = initialState
    }

    open class Unmarked<S> : StateHolder<S> {
        final override var state: S

        constructor(initialState: S) {
            state = initialState
        }
    }
    """

    static let fieldAbsent = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark

    interface NoField {
        @FieldMark
        val state: Int
    }

    abstract class AbstractState {
        @FieldMark
        abstract var state: Int
    }

    class ComputedState {
        @field:FieldMark
        val state: Int
            get() = 1
    }
    """

    static let accessorStorage = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark

    abstract class Stored {
        @FieldMark val immutable: Int
        @field:FieldMark var mutable: Int
        @FieldMark val defaultGetter: Int
            get
        @field:FieldMark var defaultSetter: Int
            private set
        @FieldMark val customGetter: Int
            get() = field
        @field:FieldMark var customSetter: Int = 0
            set(value) { field = value }
        @FieldMark var partialAccessor: Int
            get() = 1
        @field:FieldMark var bothAccessors: Int = 0
            get() = field
            set(value) { field = value }

        constructor(value: Int) {
            immutable = value
            mutable = value
            defaultGetter = value
            defaultSetter = value
            customGetter = value
            customSetter = value
            partialAccessor = value
            bothAccessors = value
        }
    }
    """

    static let fieldlessAccessors = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark

    interface DefaultGetter {
        @field:FieldMark val value: Int
            get() = 1
    }
    class Computed {
        @FieldMark var value: Int
            get() = 1
            set(value) {}
        @field:FieldMark val defaultSetterDoesNotAddStorage: Int
            get() = 1
    }
    @FieldMark val String.extension: Int
        get() = 1
    class Delegate {
        operator fun getValue(thisRef: Any?, property: Any?): Int = 1
    }
    class Delegated {
        @field:FieldMark val value: Int by Delegate()
    }
    """

    static let uninitialized = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark

    class Missing {
        @FieldMark val immutable: Int
        @field:FieldMark var mutable: Int
    }
    """

    static let shadowedField = """
    @Target(AnnotationTarget.FIELD)
    annotation class FieldMark
    class Computed {
        @FieldMark val implicit: Int
            get() { val field = 0; return field }
        @field:FieldMark val explicit: Int
            get() { val field = 0; return field }
        init {}
    }
    """

    static let localStorage = """
    class Outer {
        @Target(AnnotationTarget.FIELD)
        annotation class FieldMark
        fun check() {
            class Local {
                @field:FieldMark val state: Int
                    get() = field
                constructor(value: Int) { state = value }
            }
            Local(1)
        }
    }
    """

    @Test(arguments: [implicit, explicit, fieldPresent, accessorStorage, localStorage])
    func acceptsStoredProperties(source: String) throws {
        let context = try frontend(source)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [(fieldAbsent, 3), (fieldlessAccessors, 5), (shadowedField, 2)])
    func rejectsFieldlessProperties(probe: (String, Int)) throws {
        let context = try frontend(probe.0)
        let errors = context.errorDiagnostics
        #expect(errors.count == probe.1, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }, "\(errors)")
    }

    @Test
    func fieldEligibilityDoesNotBypassInitialization() throws {
        let context = try frontend(Self.uninitialized)
        let errors = context.errorDiagnostics
        #expect(errors.count == 2, "\(errors)")
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0424" }, "\(errors)")
    }

    private func frontend(_ source: String) throws -> CompilationContext {
        // The annotation registry supplies Target/FIELD without bundled stdlib.
        // Source/artifact routes are checked separately by the compile-only matrix.
        let path = "/tmp/field-annotation-storage-\(UUID().uuidString).kt"
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(context)
        } catch {
            if !context.diagnostics.hasError { throw error }
        }
        return context
    }
}

@Suite(.serialized)
struct InternalAnnotationConstructionTests {
    @Test(arguments: ["source", "fresh .kklib"])
    func fullyQualifiedInternalAnnotationsRespectSuppressionAndConstructorVisibility(surface: String) throws {
        let source = """
        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @kotlin.internal.InlineOnly
        fun suppressedFunction(value: Int): Int = value

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @kotlin.internal.InlineOnly
        val suppressedProperty: Int = 1

        class SuppressedPrimary @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            @kotlin.internal.KsNoInline constructor()

        class RejectedPrimary @kotlin.internal.KsNoInline constructor()

        class Secondary() {
            @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            @kotlin.internal.KsNoInline constructor(value: Int) : this()

            @kotlin.internal.KsNoInline constructor(value: String) : this()
        }

        fun localConstructors() {
            class SuppressedLocalPrimary @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
                @kotlin.internal.KsNoInline constructor()

            class RejectedLocalPrimary @kotlin.internal.KsNoInline constructor()

            class LocalSecondary() {
                @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
                @kotlin.internal.KsNoInline constructor(value: Int) : this()

                @kotlin.internal.KsNoInline constructor(value: String) : this()
            }
        }

        @Target(AnnotationTarget.FUNCTION)
        @Retention(AnnotationRetention.BINARY)
        annotation class BinaryTag(val value: String)

        @Target(AnnotationTarget.FUNCTION)
        @Retention(AnnotationRetention.RUNTIME)
        annotation class RuntimeTag(val value: String)

        @BinaryTag() fun missingBinaryArgument() {}
        @BinaryTag(1) fun wrongBinaryArgumentType() {}
        @RuntimeTag() fun missingRuntimeArgument() {}
        @RuntimeTag(1) fun wrongRuntimeArgumentType() {}
        @BinaryTag("wrong target") class BinaryTargetError
        @RuntimeTag("wrong target") class RuntimeTargetError

        @Target(AnnotationTarget.FUNCTION)
        @Retention(AnnotationRetention.BINARY)
        @Deprecated("Use another annotation", level = DeprecationLevel.ERROR)
        annotation class DeprecatedBinaryTag

        @Target(AnnotationTarget.FUNCTION)
        @Retention(AnnotationRetention.RUNTIME)
        @Deprecated("Use another annotation", level = DeprecationLevel.ERROR)
        annotation class DeprecatedRuntimeTag

        @DeprecatedBinaryTag fun binaryDeprecationError() {}
        @DeprecatedRuntimeTag fun runtimeDeprecationError() {}
        @Suppress("DEPRECATION_ERROR") @DeprecatedBinaryTag fun suppressedBinaryDeprecationError() {}
        @Suppress("DEPRECATION_ERROR") @DeprecatedRuntimeTag fun suppressedRuntimeDeprecationError() {}

        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        @Retention(AnnotationRetention.BINARY)
        annotation class BinaryMarker

        @BinaryMarker
        @Target(AnnotationTarget.FUNCTION)
        @Retention(AnnotationRetention.BINARY)
        annotation class ExperimentalBinaryTag

        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        @Retention(AnnotationRetention.RUNTIME)
        annotation class RuntimeMarker

        @RuntimeMarker
        @Target(AnnotationTarget.FUNCTION)
        @Retention(AnnotationRetention.RUNTIME)
        annotation class ExperimentalRuntimeTag

        @ExperimentalBinaryTag fun binaryOptInError() {}
        @ExperimentalRuntimeTag fun runtimeOptInError() {}
        @Suppress("OPT_IN_USAGE") @ExperimentalBinaryTag fun suppressedBinaryOptInError() {}
        @Suppress("OPT_IN_USAGE") @ExperimentalRuntimeTag fun suppressedRuntimeOptInError() {}
        """

        let libraryPath: String?
        if surface == "fresh .kklib" {
            TestStdlibCache.shared.prepare()
            libraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        } else {
            libraryPath = nil
        }

        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(
                inputs: [path],
                includeStdlib: libraryPath == nil,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: false
            )
            try runSema(context)

            let errors = context.errorDiagnostics
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0044" }.count == 4, "Unexpected visibility errors for \(surface): \(errors)")
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 2, "Unexpected target errors for \(surface): \(errors)")
            // kotlinc splits annotation-constructor argument failures:
            // a missing required argument reports NO_VALUE_FOR_PARAMETER
            // (KUU-4168) while a wrong argument type reports
            // ARGUMENT_TYPE_MISMATCH (KUU-3953).
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0480" }.count == 2, "Unexpected missing-argument errors for \(surface): \(errors)")
            #expect(errors.filter { $0.message.contains("No value passed for parameter 'value'") }.count == 2, "Missing parameter name mismatch for \(surface): \(errors)")
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0473" }.count == 2, "Unexpected argument type mismatch errors for \(surface): \(errors)")
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-DEPRECATED" }.count == 2, "Unexpected deprecation errors for \(surface): \(errors)")
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }.count == 2, "Unexpected opt-in errors for \(surface): \(errors)")
            #expect(!errors.contains { $0.message.contains("Unresolved reference 'kotlin'") })
        }
    }

    @Test(arguments: ["source", "fresh .kklib"])
    func lowPriorityAnnotationTargetsAndInternalVisibilityAcrossStdlibSurfaces(surface: String) throws {
        let source = """
        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @kotlin.internal.LowPriorityInOverloadResolution
        fun allowedFunction() {}

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @kotlin.internal.LowPriorityInOverloadResolution
        val allowedProperty = 1

        class AllowedPrimary @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
            @kotlin.internal.LowPriorityInOverloadResolution constructor()

        class RejectedPrimary @kotlin.internal.LowPriorityInOverloadResolution constructor()

        @Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")
        @kotlin.internal.LowPriorityInOverloadResolution
        class RejectedClassTarget
        """

        let libraryPath: String?
        if surface == "fresh .kklib" {
            TestStdlibCache.shared.prepare()
            libraryPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        } else {
            libraryPath = nil
        }

        try withTemporaryFile(contents: source) { path in
            let context = makeCompilationContext(
                inputs: [path],
                includeStdlib: libraryPath == nil,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: false
            )
            try runSema(context)

            let errors = context.errorDiagnostics
            #expect(errors.count == 2, "Unexpected diagnostics for \(surface): \(errors)")
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0044" }.count == 1, "Unexpected visibility errors for \(surface): \(errors)")
            #expect(errors.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 1, "Unexpected target errors for \(surface): \(errors)")
            #expect(!errors.contains { $0.message.contains("Unresolved reference 'kotlin'") })
        }
    }
}

@Suite
struct DeprecationSeverityDiagnosticsTests {
    @Test
    func thresholdsExplicitLevelsAndConflictsSelectExpectedSeverity() throws {
        let source = """
        @Deprecated("warning")
        @DeprecatedSinceKotlin(warningSince = "2.4")
        fun warningAtThreshold(): Int = 1

        @Deprecated("future")
        @DeprecatedSinceKotlin(warningSince = "2.5")
        fun warningBeforeThreshold(): Int = 2

        @Deprecated("conflict")
        @DeprecatedSinceKotlin(warningSince = "2.4", errorSince = "2.4", hiddenSince = "2.4")
        fun conflictingThresholds(): Int = 3

        @Deprecated("explicit", level = DeprecationLevel.ERROR)
        @DeprecatedSinceKotlin(warningSince = "9.9")
        fun explicitError(): Int = 4

        fun caller(): Int = warningAtThreshold() + warningBeforeThreshold() + conflictingThresholds() + explicitError()
        """
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-DEPRECATED")
        #expect(diagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error], "\(diagnostics)")
        #expect(diagnostics[0].message.contains("warning"))
        #expect(diagnostics[1].message.contains("conflict"))
        #expect(diagnostics[2].message.contains("explicit"))
        #expect(!diagnostics.contains { $0.message.contains("future") })
    }
}

@Suite
struct AssignmentSuppressAnnotationTests {
    @Test
    func suppressOnAssignmentStatementCoversAssignedValue() throws {
        let ctx = try semaContext(from: """
        class Storage(size: Int) {
            val keys: Array<String>
            val values: Array<String>

            init {
                @Suppress("UNCHECKED_CAST")
                keys = arrayOfNulls<String>(size) as Array<String>
                @Suppress("UNCHECKED_CAST")
                this.values = arrayOfNulls<String>(size) as Array<String>
            }
        }

        fun fill(size: Int, slots: Array<Any?>): Int {
            val local: Array<String>
            @Suppress("UNCHECKED_CAST")
            local = arrayOfNulls<String>(size) as Array<String>
            @Suppress("UNCHECKED_CAST")
            slots[0] = arrayOfNulls<String>(size) as Array<String>
            return local.size
        }
        """, includeStdlib: true)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST").isEmpty, "\(ctx.warningDiagnostics)")
    }

    @Test
    func unannotatedAssignmentStillWarns() throws {
        let ctx = try semaContext(from: """
        fun fill(size: Int): Int {
            val local: Array<String>
            local = arrayOfNulls<String>(size) as Array<String>
            return local.size
        }
        """, includeStdlib: true)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-UNCHECKED-CAST").count == 1, "\(ctx.warningDiagnostics)")
    }
}

@Suite
struct IntroducedAtVersionOverloadingTests {
    @Test
    func multilineAnnotatedDefaultParametersKeepFunctionBody() throws {
        let source = """
        @file:OptIn(ExperimentalVersionOverloading::class)
        fun g(value: String): Int = 1
        fun f(value: String = "a",
              @IntroducedAt("1") transform: (String) -> Int = ::g,
              @IntroducedAt("2") result: Int = transform(value)): Int = result
        """

        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            try runSema(ctx)

            let diagnostics = diagnosticsForPath(path, in: ctx)
            #expect(!diagnostics.contains { $0.code == "KSWIFTK-PARSE-0004" })
            #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-0009" })
        }
    }
}
