#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

final class AnnotationRepeatabilityLeanTests {
    private let repeated = "KSWIFTK-SEMA-ANNOTATION-NOT-REPEATABLE"
    private let unresolved = "KSWIFTK-SEMA-0022"

    @Test func fileDuplicatesUseResolvedSymbolsAndKeepTheirRanges() throws {
        let ctx = try semaContext(
            from: """
            @file:First
            @file:Second
            @file:UnknownFileMark
            @file:renamed
            @file:Second
            @file:First
            @file:UnknownFileMark
            @file:FileTag
            @file:FileTag
            package example
            import example.First as renamed

            @Target(AnnotationTarget.FILE)
            annotation class First
            @Target(AnnotationTarget.FILE)
            annotation class Second
            @Target(AnnotationTarget.FILE)
            @Repeatable
            annotation class FileTag
            """,
            expecting: [
                .error(repeated, containing: "This annotation is not repeatable.", count: 3),
                .error(unresolved, containing: "UnknownFileMark", count: 2),
            ],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
        )

        #expect(ctx.errorDiagnostics.map(\.code) == [repeated, repeated, repeated, unresolved, unresolved])
        try expectRanges(in: ctx, code: repeated, lines: [4, 5, 6], columns: [7, 7, 7], tokens: ["renamed", "Second", "First"])
        try expectRanges(in: ctx, code: unresolved, lines: [3, 7], columns: [7, 7], tokens: ["UnknownFileMark", "UnknownFileMark"])
    }

    @Test func propertyDuplicatesRespectUseSitesAndJvmRepeatable() throws {
        let ctx = try semaContext(
            from: [
                """
                import kotlin.jvm.JvmRepeatable

                @Target(AnnotationTarget.PROPERTY, AnnotationTarget.FIELD, AnnotationTarget.PROPERTY_GETTER)
                annotation class Mark
                typealias Alias = Mark

                @Target(AnnotationTarget.FIELD)
                @JvmRepeatable
                annotation class JvmTag

                @field:Mark
                @get:Mark
                @property:Mark
                @field:Alias
                @Mark
                @get:Alias
                @field:JvmTag
                @field:JvmTag
                val annotated = 1

                @field:Mark
                val another = 2
                """,
                """
                package kotlin.jvm
                annotation class JvmRepeatable
                """,
            ],
            expecting: [.error(repeated, count: 2)],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
        )

        try expectRanges(in: ctx, code: repeated, lines: [14, 16], columns: [8, 6], tokens: ["Alias", "Alias"])
    }

    @Test func fixedAnnotationGroupsReportDuplicatesBeforeTargetDiagnostics() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let arena = ASTArena()
        let fileID = FileID(rawValue: 0)
        let fileRange = makeRange(file: fileID, start: 0, end: 100)
        let classRange = makeRange(file: fileID, start: 10, end: 50)
        let propertyRange = makeRange(file: fileID, start: 51, end: 90)
        let getterRange = makeRange(file: fileID, start: 60, end: 70)
        let setterRange = makeRange(file: fileID, start: 75, end: 85)

        func pair(_ name: String, offset: Int) -> [AnnotationNode] {
            let spelling = interner.intern(name)
            let symbol = symbols.define(kind: .annotationClass, name: spelling, fqName: [spelling],
                                        declSite: nil, visibility: .public)
            symbols.setAnnotations([
                MetadataAnnotationRecord(annotationFQName: "kotlin.annotation.Target",
                                         arguments: ["AnnotationTarget.FUNCTION"]),
            ], for: symbol)
            return [offset, offset + 1].map {
                AnnotationNode(name: name, constructionTokens: [
                    Token(kind: .identifier(spelling), range: makeRange(file: fileID, start: $0, end: $0 + 1)),
                ])
            }
        }

        let fileAnnotations = pair("FileMark", offset: 1)
        let typeParam = TypeParamDecl(name: interner.intern("T"), annotations: pair("TypeParamMark", offset: 11))
        let root = arena.appendDecl(.classDecl(ClassDecl(
            range: classRange, name: interner.intern("Owner"), modifiers: [],
            typeParams: [typeParam], primaryConstructorAnnotations: pair("PrimaryMark", offset: 15),
            enumEntries: [EnumEntryDecl(range: classRange, name: interner.intern("Entry"),
                                       annotations: pair("EntryMark", offset: 30))],
            secondaryConstructors: [ConstructorDecl(range: classRange, annotations: pair("SecondaryMark", offset: 25))]
        )))
        let property = arena.appendDecl(.propertyDecl(PropertyDecl(
            range: propertyRange, name: interner.intern("value"), modifiers: [], type: nil, isVar: true,
            getter: PropertyAccessorDecl(range: getterRange, kind: .getter, annotations: pair("GetterMark", offset: 61)),
            setter: PropertyAccessorDecl(range: setterRange, kind: .setter, annotations: pair("SetterMark", offset: 76))
        )))
        let file = ASTFile(fileID: fileID, packageFQName: [], imports: [], topLevelDecls: [root, property],
                           scriptBody: [], annotations: fileAnnotations, range: fileRange)
        let ast = ASTModule(files: [file], arena: arena, declarationCount: 2, tokenCount: 0)
        let diagnostics = DiagnosticEngine()
        DataFlowSemaPhase().validateAnnotationTargets(
            ast: ast, symbols: symbols, types: sema.types, bindings: sema.bindings,
            diagnostics: diagnostics, interner: interner
        )

        let target = "KSWIFTK-SEMA-ANNOTATION-TARGET"
        let groups: [(String, Int, SourceRange)] = [
            ("FileMark", 2, fileRange), ("TypeParamMark", 12, classRange),
            ("PrimaryMark", 16, classRange), ("SecondaryMark", 26, classRange), ("EntryMark", 31, classRange),
            ("GetterMark", 62, getterRange), ("SetterMark", 77, setterRange),
        ]
        // The second identical target diagnostic is deduplicated by DiagnosticEngine;
        // the duplicate annotation itself is reported first at its own token range.
        #expect(diagnostics.diagnostics.map(\.code) == groups.flatMap { _ in [repeated, target] })
        #expect(diagnostics.diagnostics.compactMap(\.primaryRange) == groups.flatMap {
            [makeRange(file: fileID, start: $0.1, end: $0.1 + 1), $0.2]
        })
        #expect(diagnostics.diagnostics.filter { $0.code == target }.map(\.message) == [
            "Annotation 'FileMark' is not applicable to the file.",
            "Annotation 'TypeParamMark' is not applicable to a type parameter.",
            "Annotation 'PrimaryMark' is not applicable to a constructor.",
            "Annotation 'SecondaryMark' is not applicable to a constructor.",
            "Annotation 'EntryMark' is not applicable to an enum entry.",
            "Annotation 'GetterMark' is not applicable to a property getter.",
            "Annotation 'SetterMark' is not applicable to a property setter.",
        ])
    }

    private func expectRanges(
        in ctx: CompilationContext,
        code: String,
        lines: [Int],
        columns: [Int],
        tokens: [String]
    ) throws {
        let ranges = try ctx.diagnosticsWithCode(code, severity: .error).map { try #require($0.primaryRange) }
        let positions = ranges.map { ctx.sourceManager.lineColumn(of: $0.start) }
        #expect(positions.map(\.line) == lines)
        #expect(positions.map(\.column) == columns)
        #expect(ranges.map { String(ctx.sourceManager.slice($0)) } == tokens)
    }
}

@Suite
struct AnnotationContextDiagnosticsTests {}

extension AnnotationContextDiagnosticsTests {
    @Test
    func nestedTypeAnnotationDiagnosticsKeepDeclarationAndExpressionOrder() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let arena = ASTArena()
        let fileID = FileID(rawValue: 0)
        let classRange = makeRange(file: fileID, start: 1, end: 10)
        let functionRange = makeRange(file: fileID, start: 11, end: 20)
        let expressionRange = makeRange(file: fileID, start: 21, end: 30)
        let plain = arena.appendTypeRef(.named(path: [interner.intern("Base")], args: [], nullable: false))
        func marked(_ name: String, base: TypeRefID? = nil) -> TypeRefID {
            arena.appendTypeRef(.annotated(base: base ?? plain, annotations: [AnnotationNode(name: name)]))
        }
        func param(_ name: String, _ type: TypeRefID?) -> ValueParamDecl {
            ValueParamDecl(name: interner.intern(name), type: type)
        }

        let projected = arena.appendTypeRef(.qualifiedNamed(segments: [
            NamedTypeSegment(name: interner.intern("Outer"), args: [.out(marked("MissingOuter"))]),
            NamedTypeSegment(name: interner.intern("Inner"), args: [.star, .in(marked("MissingInner"))]),
        ], nullable: false))
        let named = arena.appendTypeRef(.named(path: [interner.intern("Box")],
                                               args: [.invariant(marked("MissingInvariant"))], nullable: false))
        let intersection = arena.appendTypeRef(.intersection(parts: [plain, marked("MissingPart")]))
        let nested = arena.appendTypeRef(.functionType(
            contextReceivers: [], receiver: projected, params: [intersection, named],
            returnType: marked("MissingResult", base: marked("MissingNested")), isSuspend: false, nullable: false
        ))
        let root = arena.appendDecl(.classDecl(ClassDecl(
            range: classRange, name: interner.intern("Owner"), modifiers: [],
            primaryConstructorParams: [param("primary", marked("MissingPrimary")), param("untyped", nil)],
            superTypeEntries: [SuperTypeEntry(typeRef: nested)],
            secondaryConstructors: [
                ConstructorDecl(range: classRange, valueParams: [param("secondary", marked("MissingSecondary"))]),
            ]
        )))
        let fun = arena.appendDecl(.funDecl(FunDecl(
            range: functionRange, name: interner.intern("call"), modifiers: [],
            receiverType: marked("MissingReceiver"),
            valueParams: [param("arg", marked("MissingArgument")), param("untyped", nil)],
            returnType: marked("MissingReturn")
        )))
        let operand = arena.appendExpr(.intLiteral(1, expressionRange))
        _ = arena.appendExpr(.isCheck(expr: operand, type: plain, negated: false, range: expressionRange))
        _ = arena.appendExpr(.isCheck(expr: operand, type: nested, negated: false, range: expressionRange))
        let file = ASTFile(fileID: fileID, packageFQName: [], imports: [],
                           topLevelDecls: [root, fun], scriptBody: [])
        let ast = ASTModule(files: [file], arena: arena, declarationCount: 2, tokenCount: 0)
        let diagnostics = DiagnosticEngine()
        DataFlowSemaPhase().validateAnnotationTargets(
            ast: ast, symbols: symbols, types: sema.types, bindings: sema.bindings,
            diagnostics: diagnostics, interner: interner
        )
        let nestedNames = ["MissingOuter", "MissingInner", "MissingPart", "MissingInvariant", "MissingResult", "MissingNested"]
        let classNames = nestedNames + ["MissingPrimary", "MissingSecondary"]
        let functionNames = ["MissingReceiver", "MissingArgument", "MissingReturn"]
        let expected = classNames + functionNames + nestedNames
        #expect(diagnostics.diagnostics.map(\.message) == expected.map { "Unresolved reference '\($0)'." })
        #expect(diagnostics.diagnostics.compactMap(\.primaryRange) ==
            Array(repeating: classRange, count: classNames.count)
                + Array(repeating: functionRange, count: functionNames.count)
                + Array(repeating: expressionRange, count: nestedNames.count))
        #expect(diagnostics.diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0022" && $0.severity == .error })
    }
}

extension AnnotationContextDiagnosticsTests {
    @Test
    func multipleMarkersKeepRequiredOrderAndFilterCurrentOptIn() {
        let ctx = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun unconsented() {}

        @OptIn(WarningMarker::class)
        @JsExport
        fun currentWarningOptIn() {}

        @OptIn(ErrorMarker::class)
        @JsExport
        fun currentErrorOptIn() {}
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error, .warning], "\(diagnostics)")
        #expect(diagnostics.map(\.message).map { $0.contains("WarningMarker") } == [true, false, false, true])
        #expect(diagnostics.map(\.message).map { $0.contains("ErrorMarker") } == [false, true, true, false])
    }

    @Test
    func fileAndGlobalOptInsSuppressOnlyTheirMarkers() {
        let fileOptIn = makeContext("""
        @file:OptIn(kotlin.js.WarningMarker::class)
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun fileOpted() {}
        """)
        let fileDiagnostics = optInDiagnostics(in: fileOptIn)
        #expect(fileDiagnostics.count == 1, "\(fileDiagnostics)")
        #expect(fileDiagnostics.first?.severity == .error)
        #expect(fileDiagnostics.first?.message.contains("ErrorMarker") == true)

        let globalOptIn = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun globallyOpted() {}
        """, frontendFlags: ["opt-in=kotlin.js.WarningMarker"])
        let globalDiagnostics = optInDiagnostics(in: globalOptIn)
        #expect(globalDiagnostics.count == 1, "\(globalDiagnostics)")
        #expect(globalDiagnostics.first?.severity == .error)
        #expect(globalDiagnostics.first?.message.contains("ErrorMarker") == true)
    }

    @Test
    func enclosingScopeOptInAppliesToNestedJsExport() {
        let ctx = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @OptIn(WarningMarker::class)
        class Enclosing {
            @JsExport
            fun nested() {}
        }
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.count == 1, "\(diagnostics)")
        #expect(diagnostics.first?.severity == .error)
        #expect(diagnostics.first?.message.contains("ErrorMarker") == true)
    }

    @Test
    func moreThan4096RequiredMarkerEntriesKeepFirstOccurrenceOrder() throws {
        let markerEntries = Array(repeating: "@WarningMarker @ErrorMarker", count: 2_049).joined(separator: "\n")
        let ctx = try semaContext(from: """
        package kotlin

        @Repeatable
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @Repeatable
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        object js {
            \(markerEntries)
            annotation class JsExport
        }

        @js.JsExport
        fun unconsented() {}
        """, expecting: [.warning("KSWIFTK-SEMA-OPT-IN"), .error("KSWIFTK-SEMA-OPT-IN")],
            bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.map(\.severity) == [.warning, .error], "\(diagnostics)")
        #expect(diagnostics.map(\.message).map { $0.contains("WarningMarker") } == [true, false])
        #expect(diagnostics.allSatisfy { $0.message.hasSuffix("::class).'") }, "\(diagnostics)")
    }

    private func makeContext(
        _ source: String,
        frontendFlags: [String] = []
    ) -> CompilationContext {
        let ctx = makeContextFromSource(source, frontendFlags: frontendFlags, includeStdlib: false)
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    private func optInDiagnostics(in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
    }
}

extension AnnotationContextDiagnosticsTests {
        @Test
        func diagnosticsUseTheSelectedSiteAndPreserveTheirOrder() throws {
            let receiver = "KSWIFTK-SEMA-JS-STATIC-NOT-IN-CLASS-COMPANION"
            let visibility = "KSWIFTK-SEMA-JS-STATIC-ON-NON-PUBLIC-MEMBER"
            let constProperty = "KSWIFTK-SEMA-JS-STATIC-ON-CONST"
            let ctx = try semaContext(
                from: [
                    """
                    package kotlin.js
                    @Target(AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY,
                        AnnotationTarget.PROPERTY_GETTER, AnnotationTarget.PROPERTY_SETTER)
                    annotation class JsStatic
                    """,
                    """
                    package samples
                    import kotlin.js.JsStatic as Static

                    @Static
                    fun topLevel() {}

                    object Other {
                        @Static
                        private const val invalid: Int = 1
                    }

                    class Host {
                        companion object {
                            @get:Static
                            var visibleGetter: Int = 1
                                private set

                            @set:Static
                            var hiddenSetter: Int = 1
                                private set

                            @property:Static
                            var wholeProperty: Int = 1
                                private set

                            @get:Static
                            private val implicitGetter: Int = 1

                            private var directSetter: Int = 1
                                @Static
                                set(value) { field = value }
                        }
                    }
                    """,
                ],
                expecting: [
                    .error(receiver, containing: "Only members of class companion objects"),
                    .error(visibility, containing: "Only public members of class companion objects", count: 5),
                    .error(constProperty, containing: "'@JsStatic' annotation is useless for const."),
                ],
                bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"]
            )
            let ast = try #require(ctx.ast)
            let properties = ast.arena.declarations().compactMap { declaration -> PropertyDecl? in
                guard case let .propertyDecl(property) = declaration else { return nil }
                return property
            }
            func property(_ name: String) throws -> PropertyDecl {
                try #require(properties.first { ctx.interner.resolve($0.name) == name })
            }

            let invalid = try property("invalid")
            let hiddenSetter = try property("hiddenSetter")
            let wholeProperty = try property("wholeProperty")
            let implicitGetter = try property("implicitGetter")
            let directSetter = try property("directSetter")

            let invalidDiagnostics = ctx.errorDiagnostics.filter { $0.primaryRange == invalid.range }
            #expect(invalidDiagnostics.map(\.code) == [receiver, visibility, constProperty])
            #expect(ctx.diagnosticsWithCode(visibility, severity: .error).compactMap(\.primaryRange) == [
                invalid.range,
                try #require(hiddenSetter.setter).range,
                wholeProperty.range,
                implicitGetter.range,
                try #require(directSetter.setter).range,
            ])
        }
    }

extension AnnotationContextDiagnosticsTests {
    private var composeRuntimeStubs: String {
        """
        package androidx.compose.runtime

        annotation class Composable
        annotation class ReadOnlyComposable
        annotation class DisallowComposableCalls
        """
    }

    @Test
    func composableValidationDiagnosticsKeepCallExpressionRanges() throws {
        let userSource = """
        package com.example

        import androidx.compose.runtime.Composable
        import androidx.compose.runtime.DisallowComposableCalls
        import androidx.compose.runtime.ReadOnlyComposable

        @Composable
        fun Greeting() {}

        fun nonComposableCaller() {
            Greeting() // nonComposableCall
        }

        @Composable
        @ReadOnlyComposable
        fun readOnlyCaller() {
            Greeting() // readOnlyCall
        }

        @Composable
        inline fun nonComposableSlot(block: @DisallowComposableCalls () -> Unit) {
            block()
        }

        @Composable
        fun disallowedUsage() {
            nonComposableSlot {
                Greeting() // disallowedCall
            }
        }
        """

        let ctx = try compile(userSource)
        let invocationDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0493")
        let readOnlyDiagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-0494")
        #expect(invocationDiagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
        #expect(readOnlyDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")

        let nonComposableOffset = try utf8Offset(in: userSource, of: "Greeting() // nonComposableCall")
        let disallowedOffset = try utf8Offset(in: userSource, of: "Greeting() // disallowedCall")
        let readOnlyOffset = try utf8Offset(in: userSource, of: "Greeting() // readOnlyCall")

        try assertGreetingRange(
            invocationDiagnostics.first { $0.primaryRange?.start.offset == nonComposableOffset },
            offset: nonComposableOffset,
            ctx: ctx
        )
        try assertGreetingRange(
            invocationDiagnostics.first { $0.primaryRange?.start.offset == disallowedOffset },
            offset: disallowedOffset,
            ctx: ctx
        )
        try assertGreetingRange(readOnlyDiagnostics.first, offset: readOnlyOffset, ctx: ctx)
    }

    @Test
    func suppressionAndInlineAnonymousFunctionsAllowComposition() throws {
        let userSource = """
        package com.example

        import androidx.compose.runtime.Composable

        @Composable
        fun Greeting() {}

        @Suppress("COMPOSABLE_INVOCATION")
        fun suppressedCaller() {
            Greeting()
        }

        inline fun inlineSlot(block: () -> Unit) {
            block()
        }

        @Composable
        fun anonymousUsage() {
            inlineSlot(fun() {
                Greeting()
            })
        }
        """

        let ctx = try semaContext(
            from: [composeRuntimeStubs, userSource],
            bundledStdlibFiles: ["kotlin/Suppress.kt"]
        )
        #expect(ctx.sema?.composePluginEnabled == true)
    }

    @Test
    func composeSuppressionRequiresAStandardLibraryDeclaration() throws {
        _ = try semaContext(from: [composeRuntimeStubs, """
        package kotlin
        import androidx.compose.runtime.Composable
        annotation class Suppress(vararg val names: String)
        @Composable fun Greeting() {}
        @kotlin.Suppress("COMPOSABLE_INVOCATION") fun spoofed() { Greeting() }
        """], expecting: [.error("KSWIFTK-SEMA-0493")])
    }

    @Test
    func composeSuppressionUsesTheResolvedAnnotationAndEnclosingFunction() throws {
        let foreign = """
        package foreign
        annotation class Suppress(vararg val names: String)
        """
        let userSource = """
        package sample
        import androidx.compose.runtime.Composable
        import foreign.Suppress
        import foreign.Suppress as Foreign
        import kotlin.Suppress as Quiet
        @Composable fun Greeting() {}
        @Quiet("COMPOSABLE_INVOCATION") fun allowedAlias() { Greeting() }
        @kotlin.Suppress("UNUSED_PARAMETER", "COMPOSABLE_INVOCATION") fun allowedQualified() { Greeting() }
        @Suppress("COMPOSABLE_INVOCATION") fun fakeImport() { Greeting() }
        @Foreign("COMPOSABLE_INVOCATION") fun fakeAlias() { Greeting() }
        @foreign.Suppress("COMPOSABLE_INVOCATION") fun fakeQualified() { Greeting() }
        @Quiet("UNUSED_PARAMETER") fun unrelated() { Greeting() }
        """
        let ctx = try semaContext(
            from: [composeRuntimeStubs, foreign, userSource],
            expecting: [.error("KSWIFTK-SEMA-0493", count: 4)],
            bundledStdlibFiles: ["kotlin/Suppress.kt"]
        )
        let sema = try #require(ctx.sema)
        #expect(sema.composePluginEnabled)
        for function in ["fakeImport", "fakeAlias", "fakeQualified", "unrelated"] {
            let body = try #require(userSource.range(of: "fun \(function)() { "))
            let offset = userSource[..<body.upperBound].utf8.count
            let diagnostic = ctx.diagnostics.diagnostics.first { $0.primaryRange?.start.offset == offset }
            try assertGreetingRange(diagnostic, offset: offset, ctx: ctx)
        }
    }

    private func compile(_ userSource: String) throws -> CompilationContext {
        var compiled: CompilationContext?
        try withTemporaryFiles(contents: [composeRuntimeStubs, userSource]) { paths in
            let ctx = try makeCompilationContext(
                inputs: paths,
                bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt", "kotlin/Suppress.kt"]
            )
            try runSema(ctx)
            compiled = ctx
        }
        return try #require(compiled)
    }

    private func utf8Offset(in source: String, of needle: String) throws -> Int {
        let range = try #require(source.range(of: needle))
        return source[..<range.lowerBound].utf8.count
    }

    private func assertGreetingRange(_ diagnostic: Diagnostic?, offset: Int, ctx: CompilationContext) throws {
        let range = try #require(diagnostic?.primaryRange)
        #expect(range.start.file == range.end.file)
        #expect(range.start.offset == offset)
        #expect(range.end.offset == offset + "Greeting()".utf8.count)
        let bytes = [UInt8](ctx.sourceManager.contents(of: range.start.file))
        #expect(range.end.offset <= bytes.count)
        if range.end.offset <= bytes.count {
            #expect(String(decoding: bytes[range.start.offset ..< range.end.offset], as: UTF8.self) == "Greeting()")
        }
    }
}
#endif
