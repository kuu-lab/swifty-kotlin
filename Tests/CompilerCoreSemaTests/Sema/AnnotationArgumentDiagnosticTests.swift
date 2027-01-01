@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

#if canImport(Testing)
    struct JsFileNameAnnotationArgumentSelectionTests {
        @Test
        func selectsArgumentDiagnosticsForResolvedAnnotations() throws {
            let diagnostics = try semaContext(
                from: [
                    """
                    package kotlin.js
                    @Target(AnnotationTarget.FILE)
                    annotation class JsFileName(val name: String)
                    annotation class ExperimentalJsFileName
                    """,
                    """
                    @file:kotlin.js.JsFileName(name = FILE_NAME)
                    package filenames
                    const val FILE_NAME = "Resolved"
                    const val NUMBER = 42
                    """,
                    """
                    @file:FileName(name = ALIASED_NUMBER)
                    package wrongconstant
                    import kotlin.js.JsFileName as FileName
                    import filenames.NUMBER as ALIASED_NUMBER
                    class WrongConstant
                    """,
                    """
                    @file:kotlin.js.JsFileName(name = false)
                    package wrongliteral
                    class WrongLiteral
                    """,
                    """
                    @file:kotlin.js.JsFileName("a", "b")
                    package wrongarity
                    class WrongArity
                    """,
                    """
                    @file:kotlin.js.ExperimentalJsFileName("unexpected")
                    package wrongmarker
                    class WrongMarker
                    """,
                    """
                    @file:kotlin.js.JsFileName(fileName())
                    package nonconstant
                    fun fileName(): String = "dynamic"
                    """,
                ],
                expecting: [
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", containing: "expected String, got Int."),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE", containing: "expected String."),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY", containing: "'JsFileName' requires"),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY", containing: "'ExperimentalJsFileName' does not accept"),
                    .error("KSWIFTK-SEMA-ANNOTATION-TARGET", containing: "'kotlin.js.ExperimentalJsFileName' is not applicable"),
                    .error("KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST", containing: "must be a compile-time constant."),
                ],
                bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
            ).errorDiagnostics

            #expect(Set(diagnostics.map(\.message)) == [
                "Argument type mismatch for 'JsFileName.name': expected String, got Int.",
                "Argument type mismatch for 'JsFileName.name': expected String.",
                "Annotation 'JsFileName' requires exactly one String argument.",
                "Annotation 'ExperimentalJsFileName' does not accept arguments.",
                "Annotation 'kotlin.js.ExperimentalJsFileName' is not applicable to the file.",
                "Annotation argument for 'JsFileName.name' must be a compile-time constant.",
            ])
        }

    }
#endif

@Suite
struct RequiresOptInArgumentsLeanTests {
    @Test
    func positionalLevelAndMessageReachWarning() throws {
        try checkOptInDiagnostic(
            annotation: #"@RequiresOptIn("positional message", RequiresOptIn.Level.WARNING)"#,
            severity: .warning,
            suffix: " positional message"
        )
    }

    @Test
    func namedMessageDecodesEscapesInWarning() throws {
        try checkOptInDiagnostic(
            annotation: #"@RequiresOptIn(level = RequiresOptIn.Level.WARNING, message = "say \"hi\"")"#,
            severity: .warning,
            suffix: #" say "hi""#
        )
    }

    @Test
    func namedRawMessagePreservesEscapesInError() throws {
        try checkOptInDiagnostic(
            annotation: ##"""
            @RequiresOptIn(message = $$"""raw\n雪""", level = RequiresOptIn.Level.ERROR)
            """##,
            severity: .error,
            suffix: #" raw\n雪"#
        )
    }

    @Test
    func invalidNamedLevelUsesError() throws {
        try checkOptInDiagnostic(
            annotation: #"@RequiresOptIn("discarded", RequiresOptIn.Level.WARNING, message = "unknown level", level = UNKNOWN)"#,
            severity: .error,
            suffix: " unknown level"
        )
    }

    @Test
    func missingLevelAndMessageUseErrorWithoutSuffix() throws {
        try checkOptInDiagnostic(
            annotation: "@RequiresOptIn",
            severity: .error,
            suffix: ""
        )
    }

    private func checkOptInDiagnostic(
        annotation: String,
        severity: DiagnosticSeverity,
        suffix: String
    ) throws {
        let ctx = try semaContext(
            from: """
            \(annotation)
            annotation class ExperimentalApi

            @ExperimentalApi
            fun unstable(): Int = 1

            fun caller(): Int = unstable()
            """,
            expecting: [ExpectedDiagnostic(severity: severity, code: "KSWIFTK-SEMA-OPT-IN")],
            includeStdlib: false
        )
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        try #require(diagnostics.count == 1)
        #expect(diagnostics[0].message ==
            "'ExperimentalApi' requires opt-in. Annotate the usage with '@ExperimentalApi' or '@OptIn(ExperimentalApi::class)'." + suffix)
    }
}

extension AnnotationSemanticTests {

    @Test(arguments: ["val", "var"])
    func testUntargetedAnnotationsAcceptConstructorPropertyParameters(propertyKind: String) throws {
        let source = """
        @Target(AnnotationTarget.PROPERTY)
        annotation class PropertyOnly
        @Target(AnnotationTarget.FIELD)
        annotation class FieldOnly
        @Target(AnnotationTarget.VALUE_PARAMETER)
        annotation class ParamOnly
        @Target(AnnotationTarget.VALUE_PARAMETER, AnnotationTarget.PROPERTY, AnnotationTarget.FIELD)
        annotation class ParamPropertyField

        sealed class PartData(
            @Deprecated("Use release instead", level = DeprecationLevel.WARNING)
            public \(propertyKind) dispose: () -> Unit,
        )
        class PropertyExample(@PropertyOnly \(propertyKind) x: Int)
        class FieldExample(@FieldOnly \(propertyKind) x: Int)
        class ParamExample(@ParamOnly \(propertyKind) x: Int)
        class MultiTargetExample(@ParamPropertyField \(propertyKind) x: Int)
        class ExplicitPropertyExample(@property:PropertyOnly \(propertyKind) x: Int)
        class ExplicitFieldExample(@field:FieldOnly \(propertyKind) x: Int)
        class ExplicitParamExample(@param:ParamOnly \(propertyKind) x: Int)
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter(isError)
        #expect(errors.isEmpty, "Constructor \(propertyKind) annotations should be accepted: \(errors)")
    }

    @Test func testConstructorPropertyParameterAnnotationsPreserveTargetRestrictions() throws {
        let sources = [
            "@PropertyOnly x: Int",
            "@FieldOnly x: Int",
            "@Deprecated(\"old\") x: Int",
            "@GetterOnly val x: Int",
            "@SetterOnly var x: Int",
            "@FunctionOnly val x: Int",
            "@param:Deprecated(\"old\") val x: Int",
            "@param:PropertyOnly var x: Int",
            "@property:ParamOnly val x: Int",
            "@field:PropertyOnly var x: Int",
        ].enumerated().map { index, parameter in
            """
            package sample\(index)
            @Target(AnnotationTarget.PROPERTY)
            annotation class PropertyOnly
            @Target(AnnotationTarget.FIELD)
            annotation class FieldOnly
            @Target(AnnotationTarget.VALUE_PARAMETER)
            annotation class ParamOnly
            @Target(AnnotationTarget.PROPERTY_GETTER)
            annotation class GetterOnly
            @Target(AnnotationTarget.PROPERTY_SETTER)
            annotation class SetterOnly
            @Target(AnnotationTarget.FUNCTION)
            annotation class FunctionOnly

            class Example(\(parameter))
            """
        }

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                let targetErrors = diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
                #expect(targetErrors.count == 1, "Expected one annotation-target error: \(diagnostics)")
                #expect(targetErrors.allSatisfy(isError))
            }
        }
    }

    @Test func testConstructorValueParamEnumEntrySema() throws {
        let sources: [String] = [
            """
            package sample0
                    @Target(AnnotationTarget.CONSTRUCTOR)
                    annotation class CtorOnly

                    class Foo @CtorOnly constructor()

            """,

            """
            package sample1
                    @Target(AnnotationTarget.CLASS)
                    annotation class ClassOnly

                    class Bad @ClassOnly constructor()

            """,

            """
            package sample2
                    @Target(AnnotationTarget.CONSTRUCTOR)
                    annotation class CtorOnly

                    class Foo(val x: Int) {
                        @CtorOnly
                        constructor() : this(0)
                    }

            """,

            """
            package sample3
                    @Target(AnnotationTarget.FUNCTION)
                    annotation class FunOnly

                    class Foo(val x: Int) {
                        @FunOnly
                        constructor() : this(0)
                    }

            """,

            """
            package sample4
                    @Target(AnnotationTarget.VALUE_PARAMETER)
                    annotation class ParamOnly

                    fun greet(@ParamOnly name: String) {}

            """,

            """
            package sample5
                    @Target(AnnotationTarget.CLASS)
                    annotation class ClassOnly

                    fun greet(@ClassOnly name: String) {}

            """,

            """
            package sample6
                    @Target(AnnotationTarget.VALUE_PARAMETER)
                    annotation class ParamOnly

                    class Foo(@ParamOnly val x: Int)

            """,

            """
            package sample7
                    @Target(AnnotationTarget.FIELD)
                    annotation class FieldMark

                    enum class Color {
                        @FieldMark RED,
                        GREEN
                    }

            """,

            """
            package sample8
                    @Target(AnnotationTarget.FUNCTION)
                    annotation class FunOnly

                    enum class Color {
                        @FunOnly RED,
                        GREEN
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)], includeStdlib: true)

        do {
            let samplePath = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.isEmpty,
                "Expected @Target(CONSTRUCTOR) annotation to be accepted on primary constructor, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.count == 1,
                "Expected @Target(CLASS) to be rejected on primary constructor, got: \(sampleDiags)")
            #expect(diags.allSatisfy(isError))
        }
        do {
            let samplePath = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.isEmpty,
                "Expected @Target(CONSTRUCTOR) annotation to be accepted on secondary constructor, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.count == 1,
                "Expected @Target(FUNCTION) to be rejected on secondary constructor, got: \(sampleDiags)")
            #expect(diags.allSatisfy(isError))
        }
        do {
            let samplePath = ctx.inputPath(4)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.isEmpty,
                "Expected @Target(VALUE_PARAMETER) to be accepted on function parameter, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(5)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.count == 1,
                "Expected @Target(CLASS) to be rejected on function parameter, got: \(sampleDiags)")
            #expect(diags.allSatisfy(isError))
        }
        do {
            let samplePath = ctx.inputPath(6)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.isEmpty,
                "Expected @Target(VALUE_PARAMETER) to be accepted on primary ctor parameter, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(7)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.isEmpty,
                "Expected @Target(FIELD) to be accepted on enum entry, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(8)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diags = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(diags.count == 1,
                "Expected @Target(FUNCTION) to be rejected on enum entry, got: \(sampleDiags)")
            #expect(diags.allSatisfy(isError))
        }
    }



    @Test func testSecondaryConstructorParameterAnnotationsKeepTheirTargets() throws {
        let sources = [
            """
            @Target(AnnotationTarget.VALUE_PARAMETER)
            annotation class ParamOnly
            @Target(AnnotationTarget.CONSTRUCTOR)
            annotation class CtorOnly

            class Good(@param:ParamOnly val name: String) {
                @CtorOnly
                constructor(
                    @ParamOnly value: String,
                    explicit: Boolean
                ) : this(value)
            }
            """,
            """
            @Target(AnnotationTarget.VALUE_PARAMETER)
            annotation class ParamOnly
            @Target(AnnotationTarget.CONSTRUCTOR)
            annotation class CtorOnly

            class BadParameter(val name: String) {
                constructor(@CtorOnly value: String, ignored: Boolean) : this(value)
            }
            """,
            """
            @Target(AnnotationTarget.VALUE_PARAMETER)
            annotation class ParamOnly
            @Target(AnnotationTarget.CONSTRUCTOR)
            annotation class CtorOnly

            class BadConstructor(val name: String) {
                @ParamOnly
                constructor(value: String, ignored: Boolean) : this(value)
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)

            let goodDiagnostics = diagnosticsForPath(paths[0], in: ctx)
            let goodTargetDiagnostics = goodDiagnostics.filter {
                $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET"
            }
            let goodUnterminatedGroups = goodDiagnostics.filter {
                $0.code == "KSWIFTK-PARSE-0004"
            }
            #expect(
                goodTargetDiagnostics.isEmpty,
                "Primary and secondary VALUE_PARAMETER annotations, including @param, should be accepted: \(goodDiagnostics)"
            )
            #expect(
                goodUnterminatedGroups.isEmpty,
                "A multiline secondary constructor parameter list must include parameter annotations: \(goodDiagnostics)"
            )

            let badParameterDiagnostics = diagnosticsForPath(paths[1], in: ctx)
                .filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(
                badParameterDiagnostics.count == 1,
                "@Target(CONSTRUCTOR) must not make the annotation valid on a secondary parameter: \(badParameterDiagnostics)"
            )
            #expect(badParameterDiagnostics.allSatisfy(isError))

            let badConstructorDiagnostics = diagnosticsForPath(paths[2], in: ctx)
                .filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }
            #expect(
                badConstructorDiagnostics.count == 1,
                "@Target(VALUE_PARAMETER) must not make the annotation valid on a secondary constructor: \(badConstructorDiagnostics)"
            )
            #expect(badConstructorDiagnostics.allSatisfy(isError))
        }
    }











}
