#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension AnnotationSemanticTests {

    @Test func metadataVersionAndHiddenArgumentSelectionKeepsFirstMatch() {
        let fixture = makeHelpersFixture()
        let name = fixture.interner.intern("metadataTarget")
        let symbol = fixture.symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil, visibility: .public
        )
        func annotation(_ name: String, _ arguments: [String]) -> MetadataAnnotationRecord {
            MetadataAnnotationRecord(annotationFQName: name, arguments: arguments)
        }
        let deprecated = annotation("kotlin.Deprecated", ["message", "replaceWith", "DeprecationLevel.WARNING"])
        func hidden(_ annotations: [MetadataAnnotationRecord]) -> Bool {
            fixture.symbols.setAnnotations(annotations, for: symbol)
            return isHiddenByDeprecationOrVersionAnnotation(symbol, symbols: fixture.symbols)
        }

        #expect(hidden([annotation("kotlin.SinceKotlin", ["unused=1.0", "VERSION = '2.5'"])]))
        #expect(!hidden([annotation("kotlin.SinceKotlin", ["invalid", "version=2.5"])]))
        #expect(hidden([deprecated, annotation("kotlin.DeprecatedSinceKotlin", ["bad", "bad", "2.4"])]))
        #expect(hidden([deprecated, annotation("kotlin.DeprecatedSinceKotlin", ["hiddenSince=bad", "hiddenSince=2.3"])]))
        #expect(!hidden([deprecated, annotation("kotlin.DeprecatedSinceKotlin", ["HiddenSince=2.3"])]))
        #expect(!hidden([annotation("kotlin.DeprecatedSinceKotlin", ["hiddenSince=2.3"])]))
        let hiddenLevel = annotation("kotlin.Deprecated", ["message", "replaceWith", "DeprecationLevel.HIDDEN"])
        #expect(hidden([hiddenLevel, deprecated]))
        #expect(!hidden([deprecated, hiddenLevel]))
        #expect(hidden([annotation("kotlin.Deprecated", ["level=WARNING", "level=HIDDEN"])]))
        #expect(!hidden([annotation("kotlin.Deprecated", ["Level=HIDDEN"])]))
    }

    @Test func testVersionAndVisibilitySema() throws {
        let sources: [String] = [
            """
            package sample0
                    @SinceKotlin("1.0")
                    class Stable {
                        @SinceKotlin(version = "1.1")
                        val value: Int = 1

                        @SinceKotlin("1.2")
                        fun expose(): Int = value
                    }

                    @SinceKotlin("1.3")
                    typealias StableAlias = Stable

            """,

            """
            package sample1
                    @file:SinceKotlin("1.0")


            """,

            """
            package sample2
                    @DslMarker
                    annotation class HtmlDsl

            """,

            """
            package sample3
                    @DslMarker
                    class BadMarker

            """,

            """
            package sample4
                    fun sample(@IntroducedAt("1.1") value: Int = 0): Int = value

            """,

            """
            package sample5
                    @IntroducedAt("1.1")
                    class Bad

            """,

            """
            package sample6
                    @OptionalExpectation
                    annotation class PlatformMarker

            """,

            """
            package sample7
                    @OptIn(ExperimentalMultiplatform::class)
                    @OptionalExpectation
                    fun bad() {}

            """,

            """
            package sample8
                    class Host @Throws(Throwable::class) constructor() {
                        @get:Throws(Throwable::class)
                        val readonly: Int = 1

                        @set:Throws(Throwable::class)
                        var value: Int = 0

                        @Throws(Throwable::class)
                        fun expose(): Int = value
                    }

            """,

            """
            package sample9
                    @Throws(Throwable::class)
                    class Bad

            """,

            """
            package sample10
                    @Target(AnnotationTarget.CLASS)
                    class BadTarget

            """,

            """
            package sample11
                    @Target(AnnotationTarget.CLASS)
                    annotation class ClassOnly

                    @ClassOnly
                    class Good

                    @ClassOnly
                    fun bad() {}

            """,

            """
            package sample12
                    annotation class MyAnnotation

            """,

            """
            package sample13
                    import kotlin.contracts.ExperimentalExtendedContracts

                    @ExperimentalExtendedContracts
                    fun extendedApi(): Int = 1

                    fun caller(): Int = extendedApi()

            """,

            """
            package sample14
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.OptIn
                    import kotlin.experimental.ExperimentalTypeInference

                    @Target(AnnotationTarget.CLASS)
                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    class Bad

            """,

            """
            package sample15
                    import kotlin.experimental.ExperimentalTypeInference

                    @ExperimentalTypeInference
                    fun bad() {}

            """,

            """
            package sample16
                    import kotlin.OverloadResolutionByLambdaReturnType

                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: () -> Int): Int = block()

            """,

            """
            package sample17
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: () -> Int): Int = block()

            """,

            """
            package sample18
                    @Target(value = [AnnotationTarget.FIELD])
                    annotation class FieldOnly

                    class Storage {
                        @field:FieldOnly val stored: String = ""
                    }

                    class Missing {
                        @field:FieldOnly val missing: String
                            get() = "x"
                    }

            """,

            """
            package sample19
                    @Target(value = [AnnotationTarget.FIELD])
                    annotation class FieldOnly

                    @field:FieldOnly
                    val String.ext: Int
                        get() = length

            """,

            """
            package sample20
                    @Suppress("ANNOTATION_TARGET")
                    @Target(AnnotationTarget.CLASS)
                    class BadTarget

            """,

            """
            package sample21
                    annotation class ExperimentalApi

                    @WasExperimental(markerClass = ExperimentalApi::class)
                    fun stabilizedApi(): Int = 42

            """,

            """
            package sample22
                    interface Host {
                        val invalid: @ExtensionFunctionType Function0<Unit>
                    }

            """,

            """
            package sample23
                    interface Host {
                        val invalid: @ExtensionFunctionType List<String>
                    }

            """,

            """
            package sample24
                    @Target(AnnotationTarget.CLASS)
                    annotation class ClassOnly

                    interface Host {
                        val invalid: @ClassOnly String
                    }

            """,

            """
            package sample25
                    interface Host {
                        val invalid: @field:ExtensionFunctionType Function1<String, Unit>
                    }

            """,

            """
            package sample26
                    class Plain
                    interface Face
                    object Singleton
                    enum class Color { RED }
                    annotation class Marker

            """,

            """
            package sample27
                    @OptIn(ExperimentalStdlibApi::class)
                    fun hex(): String = experimentalApi()

                    @ExperimentalStdlibApi
                    fun experimentalApi(): String = "ff"

            """,

            """
            package sample28
                    fun hex(): String = 255.toHexString()

            """,

            """
            package sample29
                    fun hex(): String = 42.toHexString(HexFormat.Default)

            """,

            """
            package sample30
                    import kotlin.ExperimentalVersionOverloading

                    @ExperimentalVersionOverloading
                    annotation class Versioned

                    @Versioned
                    fun api() {}

            """,

            """
            package sample31
                    import kotlin.ExperimentalVersionOverloading

                    @ExperimentalVersionOverloading
                    annotation class Versioned

                    @OptIn(ExperimentalVersionOverloading::class)
                    @Versioned
                    fun api() {}

            """,

            """
            package sample32
                    import kotlin.ExperimentalContextParameters

                    @ExperimentalContextParameters
                    fun contextApi(): Int = 1

                    fun caller(): Int = contextApi()

            """,

            """
            package sample33
                    import kotlin.ExperimentalContextParameters

                    @ExperimentalContextParameters
                    fun contextApi(): Int = 1

                    @OptIn(ExperimentalContextParameters::class)
                    fun caller(): Int = contextApi()

            """,

            """
            package sample34
                    @RequiresOptIn
                    annotation class ExperimentalBase

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Base

                    class Child : Base()

            """,

            """
            package sample35
                    @RequiresOptIn
                    annotation class ExperimentalBase

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Base

                    @OptIn(ExperimentalBase::class)
                    class Child : Base()

            """,

            """
            package sample36
                    @RequiresOptIn
                    annotation class ExperimentalBase

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Base

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Middle : Base()

                    class Child : Middle()

            """,

            """
            package sample37
                    annotation class PlainMarker

                    @SubclassOptInRequired(PlainMarker::class)
                    open class Base

                    class Child : Base()

            """,

            """
            package sample38
                    @file:OptIn(ExperimentalStdlibApi::class)

                    fun hex(): Int = experimentalApi()

                    @ExperimentalStdlibApi
                    fun experimentalApi(): Int = 255

            """,

            """
            package sample39
                    import kotlin.reflect.ExperimentalAssociatedObjects

                    @ExperimentalAssociatedObjects
                    fun associatedObjectsApi(): Int = 1

                    fun caller(): Int = associatedObjectsApi()

            """,

            """
            package sample40
                    import kotlin.reflect.ExperimentalAssociatedObjects

                    @ExperimentalAssociatedObjects
                    fun associatedObjectsApi(): Int = 1

                    @OptIn(ExperimentalAssociatedObjects::class)
                    fun caller(): Int = associatedObjectsApi()

            """,

            """
            package sample41
                    @Suppress("OPT_IN_USAGE")
                    fun hex(): String = experimentalApi()

                    @ExperimentalStdlibApi
                    fun experimentalApi(): String = "ff"

            """,

            """
            package sample42
                    @RequiresOptIn
                    annotation class ExperimentalBase

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Base

                    @OptIn(ExperimentalBase::class)
                    open class Middle : Base()

                    class Child : Middle()

            """,

            """
            package sample43
                    @RequiresOptIn
                    annotation class ExperimentalBase

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Base

                    @SubclassOptInRequired(ExperimentalBase::class)
                    class Child : Base()

            """,

            """
            package sample44
                    @RequiresOptIn
                    annotation class ExperimentalBase

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Base

                    @SubclassOptInRequired(ExperimentalBase::class)
                    open class Outer : Base() {
                        class Inner : Base()
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)], includeStdlib: true)

        do {
            let samplePath = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "Expected SinceKotlin declaration targets to be accepted, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected SinceKotlin to reject file target, got: \(sampleDiags)")
            let v1 = diagnostics.allSatisfy(isError)
            #expect(v1, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "Expected DslMarker to be accepted on annotation classes, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected annotation-class-only target diagnostic, got: \(sampleDiags)")
            let v6 = diagnostics.allSatisfy(isError)
            #expect(v6, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(4)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "Expected IntroducedAt value-parameter target to be accepted, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(5)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected IntroducedAt to reject class target, got: \(sampleDiags)")
            let v10 = diagnostics.allSatisfy(isError)
            #expect(v10, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(6)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "Expected OptionalExpectation annotation-class target to be accepted, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(7)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected OptionalExpectation to reject function target, got: \(sampleDiags)")
            let v13 = diagnostics.allSatisfy(isError)
            #expect(v13, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(8)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "Expected Throws declaration targets to be accepted, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(9)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected Throws to reject class target, got: \(sampleDiags)")
            let v15 = diagnostics.allSatisfy(isError)
            #expect(v15, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(10)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected one annotation-target diagnostic, got: \(sampleDiags)")
            let v16 = diagnostics.allSatisfy(isError)
            #expect(v16, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(11)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected exactly one annotation-target diagnostic, got: \(sampleDiags)")
            let v17 = diagnostics.allSatisfy(isError)
            #expect(v17, "Annotation-target diagnostics should be errors")
        }
        do {


            let sema = try #require(ctx.sema)
            let kotlinAnnotationSymbol = try #require(
                ctx.symbol("kotlin.Annotation")
            )
            let myAnnotationSymbol = try #require(
                ctx.symbol("sample12.MyAnnotation")
            )

            #expect(sema.symbols.symbol(myAnnotationSymbol)?.kind == .annotationClass)
            let v19 = sema.symbols.directSupertypes(for: myAnnotationSymbol).contains(kotlinAnnotationSymbol)
            #expect(
                v19,
                "Annotation classes should implicitly inherit kotlin.Annotation"
            )
        }
        do {
            let samplePath = ctx.inputPath(13)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.count == 1, "Expected one ExperimentalExtendedContracts opt-in diagnostic, got: \(sampleDiags)")
            let v25 = diagnostics.allSatisfy(isError)
            #expect(v25, "ExperimentalExtendedContracts opt-in diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(14)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 2, "Expected target diagnostics for both @Target and @OverloadResolutionByLambdaReturnType misuse, got: \(sampleDiags)")
            let v26 = diagnostics.allSatisfy(isError)
            #expect(v26, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(15)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "ExperimentalTypeInference should be accepted on functions, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(16)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPTIN" }

            #expect(diagnostics.count == 1, "Expected one opt-in diagnostic, got: \(sampleDiags)")
            let v27 = diagnostics.allSatisfy(isError)
            #expect(v27, "Opt-in diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(17)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPTIN" }

            #expect(diagnostics.isEmpty, "Expected opt-in diagnostic to be suppressed by @OptIn, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(18)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected exactly one annotation-target diagnostic for the missing backing field, got: \(sampleDiags)")
            let v28 = diagnostics.allSatisfy(isError)
            #expect(v28, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(19)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected one annotation-target diagnostic for the extension property, got: \(sampleDiags)")
            let v29 = diagnostics.allSatisfy(isError)
            #expect(v29, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(20)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.isEmpty, "Expected ANNOTATION_TARGET suppression alias to suppress annotation-target diagnostics, got: \(sampleDiags)")
        }
        do {


            let sema = try #require(ctx.sema)
            let symbolID = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("sample21"), ctx.interner.intern("stabilizedApi")]).first)
            let annotations = sema.symbols.annotations(for: symbolID)
            let annotation = try #require(annotations.first(where: {
                KnownCompilerAnnotation.wasExperimental.matches($0.annotationFQName)
            }))

            #expect(annotation.arguments == ["markerClass=ExperimentalApi::class"])
        }
        do {
            let samplePath = ctx.inputPath(22)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-EXTFN-TYPE" }

            #expect(diagnostics.count == 1, "Expected one extension-function-type diagnostic, got: \(sampleDiags)")
            let v30 = diagnostics.allSatisfy(isError)
            #expect(v30, "Extension-function-type diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(23)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-EXTFN-TYPE" }

            #expect(diagnostics.count == 1, "Expected one extension-function-type diagnostic, got: \(sampleDiags)")
            let v31 = diagnostics.allSatisfy(isError)
            #expect(v31, "Extension-function-type diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(24)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }

            #expect(diagnostics.count == 1, "Expected one annotation-target diagnostic for type usage, got: \(sampleDiags)")
            let v32 = diagnostics.allSatisfy(isError)
            #expect(v32, "Annotation-target diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(25)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-PARSE-TYPE-ANNOTATION" }

            #expect(diagnostics.count == 1, "Expected one parse diagnostic for type annotation use-site target, got: \(sampleDiags)")
            let v33 = diagnostics.allSatisfy(isError)
            #expect(v33, "Type-annotation parse diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(26)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected metadata attachment smoke test to compile cleanly, got: \(sampleDiags)")

            let sema = try #require(ctx.sema)
            let interner = ctx.interner

            // Native keeps compiler-generated metadata records without a nominal
            // kotlin.Metadata; that actual declaration belongs to the JVM stdlib.
            #expect(sema.symbols.lookupNominal(fqName: [interner.intern("kotlin"), interner.intern("Metadata")]) == nil)

            let sample26 = interner.intern("sample26")
            for name in ["Plain", "Face", "Singleton", "Color", "Marker"] {
                let symbol = try #require(sema.symbols.lookup(fqName: [sample26, interner.intern(name)]))
                let annotations = sema.symbols.annotations(for: symbol)
                let record = try #require(
                    annotations.first(where: { $0.annotationFQName == KnownCompilerAnnotation.metadata.qualifiedName }),
                    "Expected \(name) to receive compiler metadata annotation, got: \(annotations)"
                )
                #expect(record.factorySymbol == nil)
            }
        }
        do {
            let samplePath = ctx.inputPath(27)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected opt-in annotated function to use experimental API without diagnostics, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(28)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected stable toHexString() to need no opt-in, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(29)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected stable HexFormat.Default to need no opt-in, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(30)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.count == 1, "Expected one ExperimentalVersionOverloading opt-in diagnostic, got: \(sampleDiags)")
            let v37 = diagnostics.allSatisfy(isError)
            #expect(v37, "ExperimentalVersionOverloading opt-in diagnostics should be errors")
        }
        do {
            let samplePath = ctx.inputPath(31)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected @OptIn to suppress ExperimentalVersionOverloading diagnostics, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(32)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.count == 1, "Expected one ExperimentalContextParameters opt-in diagnostic, got: \(sampleDiags)")
            let v38 = diagnostics.allSatisfy(isError)
            #expect(v38, "ExperimentalContextParameters opt-in diagnostics should be errors")
            #expect(
                diagnostics.first?.message.contains("context parameters") == true,
                "Expected diagnostic to include the ExperimentalContextParameters message, got: \(diagnostics)"
            )
        }
        do {
            let samplePath = ctx.inputPath(33)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected @OptIn to suppress ExperimentalContextParameters diagnostics, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(34)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.count == 1, "Expected one subclass opt-in diagnostic, got: \(sampleDiags)")
            let v39 = diagnostics.contains(where: isError)
            #expect(v39, "Subclass opt-in diagnostic should follow ERROR marker severity")
        }
        do {
            let samplePath = ctx.inputPath(35)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected @OptIn to satisfy subclass opt-in requirement, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(36)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.count == 1, "Expected inherited subclass opt-in requirement to reach Child, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(37)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.count == 1, "Expected misuse diagnostic for non opt-in marker, got: \(sampleDiags)")
            #expect(diagnostics.first?.message.contains("markerClass") == true)
        }
        do {
            let samplePath = ctx.inputPath(38)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected file-level opt-in to suppress experimental API diagnostics, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(39)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            let v40 = diagnostics.contains(where: isError)
            #expect(v40, "Expected ExperimentalAssociatedObjects opt-in error, got: \(sampleDiags)")
            #expect(
                diagnostics.first?.message.contains("ExperimentalAssociatedObjects") == true,
                "Expected diagnostic to mention ExperimentalAssociatedObjects, got: \(diagnostics)"
            )
        }
        do {
            let samplePath = ctx.inputPath(40)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected @OptIn to suppress ExperimentalAssociatedObjects diagnostics, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(41)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected OPT_IN_USAGE suppression alias to suppress opt-in diagnostics, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(42)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected an '@OptIn'-consenting supertype to consume the requirement instead of propagating it, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(43)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected '@SubclassOptInRequired' on the subclass to consent to its supertypes, got: \(sampleDiags)")
        }
        do {
            let samplePath = ctx.inputPath(44)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            let diagnostics = sampleDiags.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }

            #expect(diagnostics.isEmpty, "Expected enclosing '@SubclassOptInRequired' to consent to the nested subclass, got: \(sampleDiags)")
        }
    }




    @Test func testAnnotationSemanticVersionAndVisibilitySurfaceRegistrations() throws {
        let sources: [String] = [
            """
            package sample0
            class Host
            """,
            """
            package sample1
            fun noop() {}
            """,
            """
            package sample2
            class Host
            """,
            """
            package sample3
            class Host
            """,
            """
            package sample4
            class Host
            """,
            """
            package sample5
            annotation class ExperimentalApi
            """,
            """
            package sample6
            annotation class ExperimentalApi
            """,
            """
            package sample7
            fun noop() {}
            """
        ]

        let ctx = try semaContext(from: sources, includeStdlib: true)

        let sema = try #require(ctx.sema)

        do {
        let sinceKotlinFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("SinceKotlin"),
        ]
        let symbolID = try #require(
            sema.symbols.lookup(fqName: sinceKotlinFQName),
            "kotlin.SinceKotlin must be registered"
        )
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(symbol.declSite != nil, "SinceKotlin should be source-backed")
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.kind == .annotationClass)

        let annotations = sema.symbols.annotations(for: symbolID)
        let v0 = annotations.contains {
            $0.annotationFQName == KnownCompilerAnnotation.target.qualifiedName
                && $0.arguments == [
                    "AnnotationTarget.CLASS",
                    "AnnotationTarget.PROPERTY",
                    "AnnotationTarget.FIELD",
                    "AnnotationTarget.CONSTRUCTOR",
                    "AnnotationTarget.FUNCTION",
                    "AnnotationTarget.PROPERTY_GETTER",
                    "AnnotationTarget.PROPERTY_SETTER",
                    "AnnotationTarget.TYPEALIAS",
                ]
        }
        #expect(
            v0,
            "SinceKotlin should carry declaration target metadata, got: \(annotations)"
        )

        let versionFQName = sinceKotlinFQName + [ctx.interner.intern("version")]
        let versionSymbol = try #require(
            sema.symbols.lookup(fqName: versionFQName),
            "SinceKotlin.version property must be registered"
        )
        #expect(sema.symbols.propertyType(for: versionSymbol) == sema.types.stringType)

        let constructors = sema.symbols.lookupAll(fqName: sinceKotlinFQName + [ctx.interner.intern("<init>")])
        let constructorSignature = try #require(
            constructors.lazy.compactMap { sema.symbols.functionSignature(for: $0) }.first { signature in
                signature.parameterTypes == [sema.types.stringType]
            },
            "SinceKotlin(version: String) constructor must be registered"
        )
        #expect(constructorSignature.valueParameterSymbols.count == 1)
        let parameter = try #require(sema.symbols.symbol(constructorSignature.valueParameterSymbols[0]))
        #expect(parameter.name == versionFQName.last)

        }
        do {
        let dslMarkerFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("DslMarker"),
        ]
        let symbolID = try #require(
            sema.symbols.lookup(fqName: dslMarkerFQName),
            "kotlin.DslMarker must be registered"
        )
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.kind == .annotationClass)

        let annotations = sema.symbols.annotations(for: symbolID)
        let v2 = annotations.contains {
            $0.annotationFQName == KnownCompilerAnnotation.target.qualifiedName
                && $0.arguments == ["AnnotationTarget.ANNOTATION_CLASS"]
        }
        #expect(
            v2,
            "DslMarker should target annotation classes, got: \(annotations)"
        )
        let v3 = annotations.contains {
            $0.annotationFQName == "kotlin.annotation.Retention"
                && $0.arguments == ["AnnotationRetention.BINARY"]
        }
        #expect(
            v3,
            "DslMarker should carry binary retention, got: \(annotations)"
        )
        let v4 = annotations.contains { $0.annotationFQName == "kotlin.annotation.MustBeDocumented" }
        #expect(
            v4,
            "DslMarker should carry MustBeDocumented, got: \(annotations)"
        )
        let v5 = annotations.contains { ann in
            guard KnownCompilerAnnotation.sinceKotlin.matches(ann.annotationFQName) else {
                return false
            }
            return ann.arguments.first?.trimmingCharacters(in: CharacterSet(charactersIn: "\"")) == "1.1"
        }
        #expect(
            v5,
            "DslMarker should carry SinceKotlin(1.1), got: \(annotations)"
        )

        }
        do {
        let introducedAtFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("IntroducedAt"),
        ]
        let symbolID = try #require(
            sema.symbols.lookup(fqName: introducedAtFQName),
            "kotlin.IntroducedAt must be registered"
        )
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.kind == .annotationClass)
        #expect(sema.symbols.lookupAll(fqName: introducedAtFQName) == [symbolID])
        let sourceFile = try #require(sema.symbols.sourceFileID(for: symbolID))
        #expect(ctx.sourceManager.origin(of: sourceFile) == .bundledStdlib)
        #expect(ctx.sourceManager.path(of: sourceFile) == "__bundled_kotlin/IntroducedAt.kt")

        let annotations = sema.symbols.annotations(for: symbolID)
        let v7 = annotations.contains {
            $0.annotationFQName == KnownCompilerAnnotation.target.qualifiedName
                && $0.arguments == ["AnnotationTarget.VALUE_PARAMETER"]
        }
        #expect(
            v7,
            "IntroducedAt should target value parameters, got: \(annotations)"
        )
        let v8 = annotations.contains { $0.annotationFQName == "kotlin.annotation.MustBeDocumented" }
        #expect(
            v8,
            "IntroducedAt should be documented in the public API, got: \(annotations)"
        )
        let v9 = annotations.contains {
            KnownCompilerAnnotation.experimentalVersionOverloading.matches($0.annotationFQName)
        }
        #expect(
            v9,
            "IntroducedAt should require ExperimentalVersionOverloading opt-in, got: \(annotations)"
        )

        let versionFQName = introducedAtFQName + [ctx.interner.intern("version")]
        let versionSymbol = try #require(
            sema.symbols.lookup(fqName: versionFQName),
            "IntroducedAt.version property must be registered"
        )
        #expect(sema.symbols.propertyType(for: versionSymbol) == sema.types.stringType)

        let constructors = sema.symbols.lookupAll(fqName: introducedAtFQName + [ctx.interner.intern("<init>")])
        let constructorSignature = try #require(
            constructors.lazy.compactMap { sema.symbols.functionSignature(for: $0) }.first { signature in
                signature.parameterTypes == [sema.types.stringType]
            },
            "IntroducedAt(version: String) constructor must be registered"
        )
        #expect(constructorSignature.valueParameterSymbols.count == 1)
        let parameter = try #require(sema.symbols.symbol(constructorSignature.valueParameterSymbols[0]))
        #expect(parameter.name == versionFQName.last)

        }
        do {
        let optionalExpectationFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("OptionalExpectation"),
        ]
        let symbolID = try #require(
            sema.symbols.lookup(fqName: optionalExpectationFQName),
            "kotlin.OptionalExpectation must be registered"
        )
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.kind == .annotationClass)

        let constructorSymbol = try #require(
            sema.symbols.lookupAll(fqName: optionalExpectationFQName + [ctx.interner.intern("<init>")])
                .first(where: { sema.symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true }),
            "kotlin.OptionalExpectation() constructor must be registered"
        )
        #expect(
            sema.symbols.functionSignature(for: constructorSymbol)?.returnType == sema.types.make(.classType(ClassType(
                classSymbol: symbolID,
                args: [],
                nullability: .nonNull
            )))
        )

        let annotations = sema.symbols.annotations(for: symbolID)
        let v11 = annotations.contains {
            $0.annotationFQName == KnownCompilerAnnotation.target.qualifiedName
                && $0.arguments == ["AnnotationTarget.ANNOTATION_CLASS"]
        }
        #expect(
            v11,
            "OptionalExpectation should target annotation classes, got: \(annotations)"
        )
        let v12 = annotations.contains { $0.annotationFQName == "kotlin.ExperimentalMultiplatform" }
        #expect(
            v12,
            "OptionalExpectation should require ExperimentalMultiplatform opt-in, got: \(annotations)"
        )

        }
        do {
        let throwsFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("Throws"),
        ]
        let symbolID = try #require(
            sema.symbols.lookup(fqName: throwsFQName),
            "kotlin.Throws must be registered"
        )
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.kind == .annotationClass)

        let annotations = sema.symbols.annotations(for: symbolID)
        let v14 = annotations.contains {
            $0.annotationFQName == KnownCompilerAnnotation.target.qualifiedName
                && $0.arguments == [
                    "AnnotationTarget.FUNCTION",
                    "AnnotationTarget.PROPERTY_GETTER",
                    "AnnotationTarget.PROPERTY_SETTER",
                    "AnnotationTarget.CONSTRUCTOR",
                ]
        }
        #expect(
            v14,
            "Throws should carry function/getter/setter/constructor target metadata, got: \(annotations)"
        )

        let exceptionClassesFQName = throwsFQName + [ctx.interner.intern("exceptionClasses")]
        let exceptionClassesSymbol = try #require(
            sema.symbols.lookup(fqName: exceptionClassesFQName),
            "Throws.exceptionClasses property must be registered"
        )
        let exceptionClassesType = try #require(sema.symbols.propertyType(for: exceptionClassesSymbol))
        try assertArrayOfOutThrowableKClass(exceptionClassesType, in: sema, interner: ctx.interner)

        let constructors = sema.symbols.lookupAll(fqName: throwsFQName + [ctx.interner.intern("<init>")])
        let constructorSignature = try #require(
            constructors.lazy.compactMap { sema.symbols.functionSignature(for: $0) }.first { signature in
                signature.valueParameterIsVararg == [true]
                    && signature.valueParameterSymbols.count == 1
            },
            "Throws(vararg exceptionClasses: KClass<out Throwable>) constructor must be registered"
        )
        try assertThrowableKClass(constructorSignature.parameterTypes[0], in: sema, interner: ctx.interner)
        let parameter = try #require(sema.symbols.symbol(constructorSignature.valueParameterSymbols[0]))
        #expect(parameter.name == exceptionClassesFQName.last)

        }
        do {
        let mustBeDocumentedFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("annotation"),
            ctx.interner.intern("MustBeDocumented"),
        ]
        let symbolID = try #require(sema.symbols.lookup(fqName: mustBeDocumentedFQName))
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.declSite != nil)
        #expect(symbol.kind == .annotationClass)

        let annotations = sema.symbols.annotations(for: symbol.id)
        let v18 = annotations.contains(
            where: {
                ($0.annotationFQName == "kotlin.annotation.Target" || $0.annotationFQName == "Target")
                    && $0.arguments == ["AnnotationTarget.ANNOTATION_CLASS"]
            }
        )
        #expect(
            v18,
            "Expected MustBeDocumented to carry @Target(AnnotationTarget.ANNOTATION_CLASS), got: \(annotations)"
        )

        }
        do {
        let fqName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("contracts"),
            ctx.interner.intern("ExperimentalContracts"),
        ]
        let symbolID = try #require(sema.symbols.lookup(fqName: fqName))
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.declSite != nil)
        #expect(symbol.kind == .annotationClass)

        let annotations = sema.symbols.annotations(for: symbol.id)
        let v20 = annotations.contains(
            where: {
                $0.annotationFQName == "kotlin.annotation.Target"
                    && $0.arguments == [
                        "AnnotationTarget.CLASS",
                        "AnnotationTarget.FUNCTION",
                        "AnnotationTarget.PROPERTY",
                        "AnnotationTarget.TYPEALIAS",
                    ]
            }
        )
        #expect(
            v20,
            "Expected ExperimentalContracts to carry @Target for class/function/property/typealias, got: \(annotations)"
        )
        let v21 = annotations.contains(
            where: {
                $0.annotationFQName == "kotlin.annotation.Retention"
                    && $0.arguments == ["AnnotationRetention.BINARY"]
            }
        )
        #expect(
            v21,
            "Expected ExperimentalContracts to carry @Retention(AnnotationRetention.BINARY), got: \(annotations)"
        )

        let constructorFQName = fqName + [ctx.interner.intern("<init>")]
        let constructorID = try #require(
            sema.symbols.lookupAll(fqName: constructorFQName).first(where: { id in
                guard let constructor = sema.symbols.symbol(id) else {
                    return false
                }
                return constructor.kind == .constructor
                    && constructor.visibility == .public
                    && !constructor.flags.contains(.synthetic)
                    && constructor.declSite != nil
                    && sema.symbols.functionSignature(for: id)?.parameterTypes.isEmpty == true
            }),
            "Expected ExperimentalContracts to expose a source-backed public implicit no-arg constructor"
        )
        #expect(
            sema.symbols.functionSignature(for: constructorID)?.parameterTypes.isEmpty == true,
            "Expected ExperimentalContracts.<init> to have no value parameters"
        )

        }
        do {
        let fqName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("contracts"),
            ctx.interner.intern("ExperimentalExtendedContracts"),
        ]
        let symbolID = try #require(sema.symbols.lookup(fqName: fqName))
        let symbol = try #require(sema.symbols.symbol(symbolID))

        #expect(symbol.visibility == .public)
        #expect(!symbol.flags.contains(.synthetic))
        #expect(symbol.declSite != nil)
        #expect(symbol.kind == .annotationClass)

        let annotations = sema.symbols.annotations(for: symbol.id)
        let v22 = annotations.contains { $0.annotationFQName == "kotlin.RequiresOptIn" }
        #expect(
            v22,
            "Expected ExperimentalExtendedContracts to carry @RequiresOptIn, got: \(annotations)"
        )
        let v23 = annotations.contains(
            where: {
                $0.annotationFQName == "kotlin.annotation.Target"
                    && $0.arguments == [
                        "AnnotationTarget.CLASS",
                        "AnnotationTarget.FUNCTION",
                        "AnnotationTarget.PROPERTY",
                        "AnnotationTarget.TYPEALIAS",
                    ]
            }
        )
        #expect(
            v23,
            "Expected ExperimentalExtendedContracts to carry @Target for class/function/property/typealias, got: \(annotations)"
        )
        let v24 = annotations.contains(
            where: {
                $0.annotationFQName == "kotlin.annotation.Retention"
                    && $0.arguments == ["AnnotationRetention.BINARY"]
            }
        )
        #expect(
            v24,
            "Expected ExperimentalExtendedContracts to carry @Retention(AnnotationRetention.BINARY), got: \(annotations)"
        )

        }
    }


    @Test func testExtensionFunctionTypeResolvesInterfacePropertyAndTypeAlias() throws {
        let source = """
        interface Host {
            val receiverAction: @ExtensionFunctionType Function1<String, Unit>
        }

        typealias Action = @ExtensionFunctionType Function2<String, Int, Unit>
        """

        let ctx = try semaContext(
            from: source, bundledStdlibFiles: ["kotlin/ExtensionFunctionType.kt"]
        )
        #expect(ctx.diagnostics.diagnostics.isEmpty, "Expected extension function type source to compile cleanly, got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let marker = try #require(ctx.symbol("kotlin.ExtensionFunctionType"))
        let markerSymbol = try #require(sema.symbols.symbol(marker))
        let markerFile = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(markerSymbol.kind == .annotationClass)
        #expect(!markerSymbol.flags.contains(.synthetic))
        #expect(ctx.sourceManager.origin(of: markerFile) == .bundledStdlib)
        #expect(ctx.sourceManager.path(of: markerFile) == "__bundled_kotlin/ExtensionFunctionType.kt")
        #expect(ctx.sourceManager.fileCount == 2)
        #expect(ctx.stdlibSemaSnapshot == nil)
        let file = try #require(ast.files.first { ctx.sourceManager.origin(of: $0.fileID) == .user })

        let interfaceDeclID = try #require(
            file.topLevelDecls.first(where: {
                if case .interfaceDecl = ast.arena.decl($0) {
                    return true
                }
                return false
            })
        )
        guard case let .interfaceDecl(interfaceDecl) = ast.arena.decl(interfaceDeclID) else {
            Issue.record("Expected interface declaration")
            return
        }
        let propertyDeclID = try #require(interfaceDecl.memberProperties.first)
        let propertySymbol = try #require(sema.bindings.declSymbol(for: propertyDeclID))
        let propertyType = try #require(sema.symbols.propertyType(for: propertySymbol))

        if case let .functionType(functionType) = sema.types.kind(of: propertyType) {
            #expect(functionType.receiver == sema.types.stringType)
            #expect(functionType.params.isEmpty)
            #expect(functionType.returnType == sema.types.unitType)
            #expect(!functionType.isSuspend)
        } else {
            Issue.record("Expected interface property type to resolve as functionType")
        }

        let actionSymbol = try #require(ctx.symbol("Action"))
        let actionUnderlyingType = try #require(sema.symbols.typeAliasUnderlyingType(for: actionSymbol))

        if case let .functionType(functionType) = sema.types.kind(of: actionUnderlyingType) {
            #expect(functionType.receiver == sema.types.stringType)
            #expect(functionType.params == [sema.types.intType])
            #expect(functionType.returnType == sema.types.unitType)
            #expect(!functionType.isSuspend)
        } else {
            Issue.record("Expected typealias underlying type to resolve as functionType")
        }
    }


    @Test func testStableHexUnsignedArrayStillRequiresUnsignedOptIn() {
        let ctx = runSemaCollectingDiagnostics(
            """
            fun decode() = "ff".hexToUByteArray()
            """
        )
        let optInDiagnostics = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)
        #expect(!optInDiagnostics.isEmpty)
        #expect(optInDiagnostics.allSatisfy { $0.message.contains("ExperimentalUnsignedTypes") })
    }

    @Test func testExperimentalStdlibApiStillRequiresOptIn() throws {
        let ctx = try scopedExperimentalStdlibApiContext(
            """
            @ExperimentalStdlibApi
            fun experimentalApi(): String = "ff"
            fun caller(): String = experimentalApi()
            """,
            expecting: [.error("KSWIFTK-SEMA-OPT-IN")]
        )
        let optInDiagnostics = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)
        #expect(optInDiagnostics.count == 1)
        #expect(optInDiagnostics.first?.message.contains("ExperimentalStdlibApi") == true)
    }

    @Test func testUnboundJsCreateInstanceCallableReferenceRequiresReceiver() {
        let ctx = runSemaCollectingDiagnostics(
            """
            @file:OptIn(kotlin.js.ExperimentalJsReflectionCreateInstance::class)
            import kotlin.reflect.createInstance

            fun invalidReferenceName() = (::createInstance).name
            """
        )
        let errors = ctx.diagnostics.diagnostics.filter {
            if case .error = $0.severity { return true }
            return false
        }

        #expect(
            errors.contains { $0.message.contains("createInstance") }
                && errors.contains { $0.message.contains("name") },
            "Reject the unbound reference and keep the unresolved member diagnostic: \(errors)"
        )
        #expect(errors.count == 2, "Expected both unresolved references: \(errors)")
    }

    @Test func testCompilerOptInFlagAllowsExperimentalStdlibApiUsage() throws {
        let source = """
        @ExperimentalStdlibApi
        fun experimentalApi(): String = "ff"
        fun hex(): String = experimentalApi()
        """

        let ctx = try scopedExperimentalStdlibApiContext(
            source,
            frontendFlags: ["opt-in=kotlin.ExperimentalStdlibApi"]
        )
        let diagnostics = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)

        #expect(diagnostics.isEmpty, "Expected compiler -opt-in flag to suppress stdlib opt-in diagnostics, got: \(ctx.diagnostics.diagnostics)")
    }

    private func scopedExperimentalStdlibApiContext(
        _ source: String,
        frontendFlags: [String] = [],
        expecting: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        let markers = ["ExperimentalStdlibApi", "RequiresOptIn", "SinceKotlin"]
        let ctx = try semaContext(
            from: source, expecting: expecting, frontendFlags: frontendFlags,
            bundledStdlibFiles: markers.map { "kotlin/\($0).kt" }
        )
        let sema = try #require(ctx.sema)
        for marker in markers {
            let id = try #require(ctx.symbol("kotlin.\(marker)"))
            let symbol = try #require(sema.symbols.symbol(id))
            let file = try #require(sema.symbols.sourceFileID(for: id))
            #expect(symbol.kind == .annotationClass)
            #expect(!symbol.flags.contains(.synthetic))
            #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
            #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/\(marker).kt")
        }
        #expect(ctx.sourceManager.fileCount == markers.count + 1)
        #expect(ctx.stdlibSemaSnapshot == nil)
        return ctx
    }

    @Test func testApiVersionAnnotationsRestrictCalls() {
        let source = """
        package sample

        @Deprecated("Use replacement")
        @DeprecatedSinceKotlin(warningSince = "1.0", errorSince = "2.0")
        fun old(): Int = 1

        @SinceKotlin("3.0")
        fun newer(): Int = 2

        @SinceKotlin(version = "2.0")
        fun available(): Int = 3

        fun caller(): Int = old() + newer() + available()
        """

        let ctx = runSemaCollectingDiagnostics(source)
        let deprecations = diagnostics(withCode: "KSWIFTK-SEMA-DEPRECATED", in: ctx)
        #expect(deprecations.count == 1, "Expected errorSince to deprecate old(), got: \(ctx.diagnostics.diagnostics)")
        #expect(deprecations.allSatisfy(isError))
        #expect(deprecations.first?.message.contains("old") == true)

        let unavailableApi = diagnostics(withCode: "KSWIFTK-SEMA-API-VERSION", in: ctx)
        #expect(unavailableApi.count == 1, "Expected SinceKotlin(3.0) to make newer() unavailable, got: \(ctx.diagnostics.diagnostics)")
        #expect(unavailableApi.allSatisfy(isError))
        #expect(unavailableApi.first?.message.contains("newer") == true)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.message.contains("'sample.available'") }, "SinceKotlin(2.0) should remain available in API version 2.4")
    }


    @Test(arguments: [false, true])
    func testExperimentalVersionOverloadingAnnotationAcceptsCompilerOptInFlag(
        passesOptInFlag: Bool
    ) throws {
        let ctx = try semaContext(
            from: """
            import kotlin.ExperimentalVersionOverloading

            @ExperimentalVersionOverloading
            annotation class Versioned

            @Versioned
            fun api() {}
            """,
            expecting: passesOptInFlag ? [] : [.error("KSWIFTK-SEMA-OPT-IN")],
            frontendFlags: passesOptInFlag ? ["opt-in=kotlin.ExperimentalVersionOverloading"] : [],
            bundledStdlibFiles: ["kotlin/ExperimentalVersionOverloading.kt"]
        )
        let errors = ctx.diagnostics.diagnostics.filter(isError)
        #expect(errors.map(\.code) == (passesOptInFlag ? [] : ["KSWIFTK-SEMA-OPT-IN"]))
        let sema = try #require(ctx.sema)
        let markers = sema.symbols.lookupAll(fqName: ["kotlin", "ExperimentalVersionOverloading"].map(ctx.interner.intern))
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        let decl = try #require(sema.symbols.symbol(marker))
        #expect(decl.kind == .annotationClass)
        #expect(!sema.symbols.isSyntheticStubSymbol(marker))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/ExperimentalVersionOverloading.kt")
        #expect(ctx.sourceManager.fileCount == 2)
        #expect(ctx.stdlibSemaSnapshot == nil)
        let records = sema.symbols.annotations(for: marker)
        #expect(records.contains {
            $0.annotationFQName == "kotlin.RequiresOptIn" &&
                $0.arguments.map { $0.filter { !$0.isWhitespace } } == ["level=RequiresOptIn.Level.ERROR"]
        })
        #expect(records.contains {
            $0.annotationFQName == "kotlin.annotation.Target" && $0.arguments == ["AnnotationTarget.ANNOTATION_CLASS"]
        })
        #expect(records.contains {
            $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments == ["AnnotationRetention.BINARY"]
        })
    }

    @Test
    func experimentalVersionOverloadingRequiresADeclarationWithoutStdlib() throws {
        let ctx = try semaContext(
            from: """
            import kotlin.ExperimentalVersionOverloading
            fun marker(value: ExperimentalVersionOverloading) = value
            """,
            expecting: [
                .error("KSWIFTK-SEMA-UNRESOLVED-IMPORT"),
                .error("KSWIFTK-SEMA-0025", containing: "ExperimentalVersionOverloading"),
            ],
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        #expect(ctx.symbol("kotlin.ExperimentalVersionOverloading") == nil)
    }


    @Test(arguments: [
        "fun use(): Any = Mode.LATER",
        "fun use(): Any = Host.Nested.LATER",
        "fun use(): Any = sample.Mode.LATER",
        "typealias Alias = Mode; fun use(): Any = Alias.LATER",
        "import sample.Mode.LATER\nfun use(): Any = LATER",
        "fun use(): Any = ClassLevel.NOW",
    ])
    func qualifiedEnumFieldRequiresOnlyItsActualDeclaredOptIn(_ use: String) throws {
        let declarations = """
        package sample
        @RequiresOptIn(message = "Experimental mode entry")
        @Retention(AnnotationRetention.BINARY)
        annotation class ExperimentalMode
        enum class Mode { NOW, @ExperimentalMode LATER }
        class Host { enum class Nested { NOW, @ExperimentalMode LATER } }
        @ExperimentalMode enum class ClassLevel { NOW }
        """
        let ctx = try semaContext(
            from: [declarations, "package sample\n" + use],
            expecting: [.error("KSWIFTK-SEMA-OPT-IN", containing: "Experimental mode entry")],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
        )
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }.count == 1)
    }

    @Test func qualifiedEnumFieldRetainsDeclaredWarningSeverity() throws {
        let ctx = try semaContext(from: """
        @RequiresOptIn(message = "Future mode entry", level = RequiresOptIn.Level.WARNING)
        @Retention(AnnotationRetention.BINARY)
        annotation class FutureMode
        enum class Mode { NOW, @FutureMode LATER }
        fun use(): Mode = Mode.LATER
        """, expecting: [.warning("KSWIFTK-SEMA-OPT-IN", containing: "Future mode entry")],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }.count == 1)
    }

    @Test func qualifiedEnumFieldKeepsOrdinaryOptInAndUnmarkedReads() throws {
        _ = try semaContext(from: """
        @RequiresOptIn(message = "Experimental mode entry")
        @Retention(AnnotationRetention.BINARY)
        annotation class ExperimentalMode
        enum class Mode { NOW, @ExperimentalMode LATER }
        @OptIn(ExperimentalMode::class)
        fun allowed(): Mode = Mode.LATER
        fun plain(): Mode = Mode.NOW
        """, bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])
    }

    @Test func testExperimentalContextParametersMarkerAcceptsCompilerOptInFlag() {
        let source = """
        import kotlin.ExperimentalContextParameters

        @ExperimentalContextParameters
        fun contextApi(): Int = 1

        fun caller(): Int = contextApi()
        """

        let ctx = runSemaCollectingDiagnostics(
            source,
            frontendFlags: ["opt-in=kotlin.ExperimentalContextParameters"]
        )
        let diagnostics = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)

        #expect(diagnostics.isEmpty, "Expected compiler -opt-in flag to suppress ExperimentalContextParameters diagnostics, got: \(ctx.diagnostics.diagnostics)")
    }



    func propertyType(
        named name: String,
        in interfaceDecl: InterfaceDecl,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner
    ) throws -> TypeID {
        let expectedName = interner.intern(name)
        let propertyDeclID = try #require(interfaceDecl.memberProperties.first(where: { declID in
            guard case let .propertyDecl(propertyDecl) = ast.arena.decl(declID) else {
                return false
            }
            return propertyDecl.name == expectedName
        }))
        let propertySymbol = try #require(sema.bindings.declSymbol(for: propertyDeclID))
        return try #require(sema.symbols.propertyType(for: propertySymbol))
    }

    func runSemaCollectingDiagnostics(
        _ source: String,
        frontendFlags: [String] = []
    ) -> CompilationContext {
        let ctx = makeAnnotationSemanticContext(source, frontendFlags: frontendFlags)
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    private func makeAnnotationSemanticContext(
        _ source: String,
        frontendFlags: [String]
    ) -> CompilationContext {
        let fakePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [fakePath], frontendFlags: frontendFlags, includeStdlib: true)
        _ = ctx.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
        return ctx
    }

    func diagnostics(withCode code: String, in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnostics.diagnostics.filter { $0.code == code }
    }

    func isError(_ diagnostic: Diagnostic) -> Bool {
        if case .error = diagnostic.severity {
            return true
        }
        return false
    }

    func isWarning(_ diagnostic: Diagnostic) -> Bool {
        if case .warning = diagnostic.severity {
            return true
        }
        return false
    }

    func symbolVisibility(_ path: [String], in ctx: CompilationContext) throws -> Visibility {
        let sema = try #require(ctx.sema)
        let fqName = path.map(ctx.interner.intern)
        let symbolID = try #require(sema.symbols.lookup(fqName: fqName))
        let symbol = try #require(sema.symbols.symbol(symbolID))
        return symbol.visibility
    }

    private func assertArrayOfOutThrowableKClass(
        _ type: TypeID,
        in sema: SemaModule,
        interner: StringInterner
    ) throws {
        guard case let .classType(arrayType) = sema.types.kind(of: type) else {
            Issue.record("Expected Array<out KClass<Throwable>>, got \(sema.types.renderType(type))")
            return
        }
        let arraySymbol = try #require(
            sema.symbols.lookup(fqName: [interner.intern("kotlin"), interner.intern("Array")])
        )
        #expect(arrayType.classSymbol == arraySymbol)
        #expect(arrayType.args.count == 1)
        guard case let .out(elementType) = arrayType.args[0] else {
            Issue.record("Expected covariant Array element, got \(arrayType.args[0])")
            return
        }
        try assertThrowableKClass(elementType, in: sema, interner: interner)
    }

    @Test func experimentalOptInValidatorsKeepFileAndUnboundAncestorOrder() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let arena = ASTArena()
        let firstFile = FileID(rawValue: 0)
        let secondFile = FileID(rawValue: 1)
        let firstPackage = interner.intern("first")
        let secondPackage = interner.intern("second")
        let rootRange = makeRange(file: firstFile, start: 1, end: 2)
        let nestedRange = makeRange(file: firstFile, start: 3, end: 4)
        let otherRange = makeRange(file: secondFile, start: 1, end: 2)
        let markerName = interner.intern("ExperimentalVersionOverloading")
        let marker = symbols.define(kind: .annotationClass, name: markerName,
                                    fqName: [interner.intern("kotlin"), markerName], declSite: nil, visibility: .public)
        let versioned = interner.intern("Versioned")
        let annotated = symbols.define(kind: .annotationClass, name: versioned,
                                       fqName: [firstPackage, versioned], declSite: nil, visibility: .public)
        symbols.setAnnotations([MetadataAnnotationRecord(annotationFQName: "kotlin.ExperimentalVersionOverloading")], for: annotated)
        _ = symbols.define(kind: .annotationClass, name: versioned,
                           fqName: [secondPackage, versioned], declSite: nil, visibility: .public)

        func function(_ spelling: String, range: SourceRange, packageName: InternedString) -> DeclID {
            let name = interner.intern(spelling)
            let decl = arena.appendDecl(.funDecl(FunDecl(range: range, name: name, modifiers: [])))
            let symbol = symbols.define(kind: .function, name: name, fqName: [packageName, name],
                                        declSite: range, visibility: .public)
            sema.bindings.bindDecl(decl, symbol: symbol)
            symbols.setAnnotations([
                MetadataAnnotationRecord(annotationFQName: "kotlin.OverloadResolutionByLambdaReturnType"),
                MetadataAnnotationRecord(annotationFQName: "Versioned", usageID: spelling),
            ], for: symbol)
            return decl
        }
        let root = function("root", range: rootRange, packageName: firstPackage)
        let nested = function("nested", range: nestedRange, packageName: firstPackage)
        let unboundParent = arena.appendDecl(.classDecl(ClassDecl(
            range: nestedRange, name: interner.intern("Unbound"), modifiers: [],
            memberFunctions: [nested]
        )))
        let other = function("other", range: otherRange, packageName: secondPackage)
        let ast = ASTModule(files: [
            ASTFile(fileID: secondFile, packageFQName: [secondPackage], imports: [],
                    topLevelDecls: [other], scriptBody: []),
            ASTFile(fileID: firstFile, packageFQName: [firstPackage], imports: [],
                    topLevelDecls: [root, unboundParent], scriptBody: []),
        ], arena: arena, declarationCount: 4, tokenCount: 0)

        let phase = DataFlowSemaPhase()
        let typeDiagnostics = DiagnosticEngine()
        phase.validateExperimentalTypeInferenceOptIn(
            ast: ast, symbols: symbols, bindings: sema.bindings, diagnostics: typeDiagnostics
        )
        #expect(typeDiagnostics.diagnostics.map(\.primaryRange) == [rootRange, nestedRange, otherRange])
        #expect(typeDiagnostics.diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPTIN" && $0.severity == .error })

        let versionDiagnostics = DiagnosticEngine()
        let options = CompilerOptions(moduleName: "test", inputs: [], outputPath: "", emit: .executable,
                                      target: .hostDefault(), includeStdlib: false, allowDefaultStdlibLibrary: false)
        phase.validateExperimentalVersionOverloadingOptIn(
            ast: ast, symbols: symbols, bindings: sema.bindings, diagnostics: versionDiagnostics,
            interner: interner, options: options
        )
        #expect(versionDiagnostics.diagnostics.map(\.primaryRange) == [rootRange, nestedRange])
        #expect(versionDiagnostics.diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error })
        #expect(sema.bindings.validatedAnnotationOptInMarkers["root"] == [marker])
        #expect(sema.bindings.validatedAnnotationOptInMarkers["nested"] == [marker])
        #expect(sema.bindings.validatedAnnotationOptInMarkers["other"] == nil)
    }

    private func assertThrowableKClass(
        _ type: TypeID,
        in sema: SemaModule,
        interner: StringInterner
    ) throws {
        guard case let .classType(kClassType) = sema.types.kind(of: type) else {
            Issue.record("Expected KClass<out Throwable>, got \(sema.types.renderType(type))")
            return
        }
        let kClassSymbol = try #require(
            sema.symbols.lookup(fqName: [
                interner.intern("kotlin"),
                interner.intern("reflect"),
                interner.intern("KClass"),
            ])
        )
        #expect(kClassType.classSymbol == kClassSymbol)
        #expect(kClassType.args.count == 1)
        guard case let .out(argument) = kClassType.args[0],
              case let .classType(argumentType) = sema.types.kind(of: argument)
        else {
            Issue.record("Expected KClass argument to be out Throwable, got \(kClassType.args)")
            return
        }
        let throwableSymbol = try #require(
            sema.symbols.lookup(fqName: [interner.intern("kotlin"), interner.intern("Throwable")])
        )
        #expect(argumentType.classSymbol == throwableSymbol)
    }


}
#endif
