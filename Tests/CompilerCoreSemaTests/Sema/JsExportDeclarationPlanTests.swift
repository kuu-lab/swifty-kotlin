@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct JsExportDeclarationPlanTests {
    private static let annotationSource = """
    package kotlin.js

    @Target(AnnotationTarget.FILE, AnnotationTarget.CLASS, AnnotationTarget.FUNCTION, AnnotationTarget.PROPERTY)
    annotation class JsExport
    """

    @Test
    func longSignaturesSupportCallbacksNullableValuesAndNestedArrays() throws {
        let ctx = try semaContext(from: [Self.annotationSource, """
        package jsplan
        import kotlin.js.JsExport

        @JsExport fun scalar(x: Long): Long = x
        @JsExport fun nullable(x: Long?): Long? = x
        @JsExport fun callback(f: (Long) -> Long): Long = f(1L)
        @JsExport val value: Long = 1L
        @JsExport class Box(val value: Long)
        @JsExport fun nested(x: Array<Array<Long>>): Array<Array<Long>> = x
        @JsExport fun mixed(f: (Long) -> Char): Long = 1L
        @JsExport fun rejected(x: Array<Char>): Array<Char> = x
        @JsExport fun unsigned(x: ULong): ULong = x
        """], bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])

        let mixed = try declarationRange(["jsplan", "mixed"], in: ctx)
        let rejected = try declarationRange(["jsplan", "rejected"], in: ctx)
        let unsigned = try declarationRange(["jsplan", "unsigned"], in: ctx)
        let warnings = ctx.diagnosticsWithCode("KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE", severity: .warning)
        #expect(warnings.map(\.message) == [
            "The parameter 1 of 'mixed' type 'function type' is not exportable to JavaScript.",
            "The parameter 1 of 'rejected' type 'kotlin.Array' is not exportable to JavaScript.",
            "The return type of 'rejected' type 'kotlin.Array' is not exportable to JavaScript.",
            "The parameter 1 of 'unsigned' type 'ULong' is not exportable to JavaScript.",
            "The return type of 'unsigned' type 'ULong' is not exportable to JavaScript.",
        ])
        #expect(warnings.map(\.primaryRange) == [mixed, rejected, rejected, unsigned, unsigned])
    }

    @Test(arguments: ["Long", "UInt"])
    func fileExportChecksSuspendThenParametersThenResultAtFunctionDeclaration(_ type: String) throws {
        let ctx = try semaContext(from: [Self.annotationSource, """
        @file:kotlin.js.JsExport
        package jsplan

        class Hidden

        private suspend fun Hidden.fileExported(first: \(type), second: Hidden): Hidden = this
        """], expecting: [
            .error("KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION", containing: "'fileExported'"),
        ], bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])

        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION" ||
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE"
        }
        let range = try declarationRange(["jsplan", "fileExported"], in: ctx)
        if type == "Long" {
            #expect(diagnostics.map(\.severity) == [.error, .warning, .warning])
            #expect(diagnostics.map(\.message) == [
                "Suspend function 'fileExported' cannot be exported to JavaScript.",
                "The parameter 2 of 'fileExported' type 'jsplan.Hidden' is not exportable to JavaScript.",
                "The return type of 'fileExported' type 'jsplan.Hidden' is not exportable to JavaScript.",
            ])
            #expect(diagnostics.map(\.primaryRange) == [range, range, range])
            return
        }
        #expect(diagnostics.map(\.severity) == [.error, .warning, .warning, .warning])
        #expect(diagnostics.map(\.message) == [
            "Suspend function 'fileExported' cannot be exported to JavaScript.",
            "The parameter 1 of 'fileExported' type 'UInt' is not exportable to JavaScript.",
            "The parameter 2 of 'fileExported' type 'jsplan.Hidden' is not exportable to JavaScript.",
            "The return type of 'fileExported' type 'jsplan.Hidden' is not exportable to JavaScript.",
        ])
        #expect(diagnostics.map(\.primaryRange) == [range, range, range, range])
    }

    @Test(arguments: ["Long", "UInt"])
    func fileExportChecksPublicMembersAndExplicitNestedDeclarationsInOrder(_ type: String) throws {
        let zero = type == "Long" ? "0L" : "0u"
        let ctx = try semaContext(from: [Self.annotationSource, """
        @file:kotlin.js.JsExport
        package jsplan

        class Api(first: \(type), second: Char) {
            private val privateProperty: \(type) = \(zero)
            internal fun internalMember(value: \(type)) {}
            protected fun protectedMember(value: \(type)) {}

            fun publicMember(first: \(type), second: Char): \(type) = first
            val publicProperty: \(type) = \(zero)

            class ImplicitNested(value: \(type))

            @kotlin.js.JsExport
            class ExplicitNested(value: \(type))
        }

        interface Face {
            fun interfaceMember(value: \(type))
        }

        object Singleton {
            val objectProperty: \(type) = \(zero)
        }

        typealias Alias = \(type)
        val topLevelProperty: \(type) = \(zero)
        """], bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])

        let apiConstructor = try declarationRange(["jsplan", "Api", "<init>"], in: ctx)
        let publicMember = try declarationRange(["jsplan", "Api", "publicMember"], in: ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE", severity: .warning)
        if type == "Long" {
            #expect(diagnostics.map(\.message) == [
                "The constructor parameter 2 of 'Api' type 'Char' is not exportable to JavaScript.",
                "The parameter 2 of 'publicMember' type 'Char' is not exportable to JavaScript.",
            ])
            #expect(diagnostics.map(\.primaryRange) == [apiConstructor, publicMember])
            return
        }
        let publicProperty = try declarationRange(["jsplan", "Api", "publicProperty"], in: ctx)
        let nestedConstructor = try declarationRange(["jsplan", "Api", "ExplicitNested", "<init>"], in: ctx)
        let interfaceMember = try declarationRange(["jsplan", "Face", "interfaceMember"], in: ctx)
        let objectProperty = try declarationRange(["jsplan", "Singleton", "objectProperty"], in: ctx)
        let topLevelProperty = try declarationRange(["jsplan", "topLevelProperty"], in: ctx)
        #expect(diagnostics.map(\.message) == [
            "The constructor parameter 1 of 'Api' type 'UInt' is not exportable to JavaScript.",
            "The constructor parameter 2 of 'Api' type 'Char' is not exportable to JavaScript.",
            "The parameter 1 of 'publicMember' type 'UInt' is not exportable to JavaScript.",
            "The parameter 2 of 'publicMember' type 'Char' is not exportable to JavaScript.",
            "The return type of 'publicMember' type 'UInt' is not exportable to JavaScript.",
            "The property 'publicProperty' type 'UInt' is not exportable to JavaScript.",
            "The constructor parameter 1 of 'ExplicitNested' type 'UInt' is not exportable to JavaScript.",
            "The parameter 1 of 'interfaceMember' type 'UInt' is not exportable to JavaScript.",
            "The property 'objectProperty' type 'UInt' is not exportable to JavaScript.",
            "The property 'topLevelProperty' type 'UInt' is not exportable to JavaScript.",
        ])
        #expect(diagnostics.map(\.primaryRange) == [
            apiConstructor, apiConstructor, publicMember, publicMember, publicMember, publicProperty,
            nestedConstructor, interfaceMember, objectProperty, topLevelProperty,
        ])
    }

    @Test
    func typedListsUseTheCanonicalDeclarationAndCheckNestedArguments() throws {
        let ctx = try semaContext(from: [Self.annotationSource, """
        package kotlin.collections
        interface Set<out E>
        """, """
        package jsplan
        import kotlin.collections.List as ReadOnlyList
        import kotlin.js.JsExport

        class Hidden
        class List<E>

        @JsExport fun input(x: ReadOnlyList<Int>): ReadOnlyList<Int> = x
        @JsExport fun nested(x: ReadOnlyList<ReadOnlyList<Int>>): ReadOnlyList<ReadOnlyList<Int>> = x
        @JsExport fun direct(x: Hidden): Hidden = x
        @JsExport fun rejected(x: ReadOnlyList<Hidden>): ReadOnlyList<Hidden> = x
        @JsExport fun deep(x: ReadOnlyList<ReadOnlyList<Hidden>>) {}
        @JsExport fun namesake(x: List<Int>) {}
        @JsExport fun mutable(x: kotlin.collections.MutableList<Int>) {}
        @JsExport fun other(x: kotlin.collections.Set<Int>) {}
        """], bundledStdlibFiles: ["kotlin/Annotation.kt", "kotlin/annotation/Annotations.kt"])

        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let canonical = try #require(sema.symbols.lookupNominal(fqName: names.kotlinCollectionsListFQName))
        let input = try #require(sema.symbols.lookup(fqName: ["jsplan", "input"].map(ctx.interner.intern)))
        let parameter = try #require(sema.symbols.functionSignature(for: input)?.parameterTypes.first)
        guard case let .classType(list) = sema.types.kind(of: parameter) else {
            Issue.record("Expected a resolved List parameter")
            return
        }
        #expect(list.classSymbol == canonical)

        let warnings = ctx.diagnosticsWithCode("KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE", severity: .warning)
        #expect(warnings.map(\.message) == [
            "The parameter 1 of 'direct' type 'jsplan.Hidden' is not exportable to JavaScript.",
            "The return type of 'direct' type 'jsplan.Hidden' is not exportable to JavaScript.",
            "The parameter 1 of 'rejected' type 'kotlin.collections.List' is not exportable to JavaScript.",
            "The return type of 'rejected' type 'kotlin.collections.List' is not exportable to JavaScript.",
            "The parameter 1 of 'deep' type 'kotlin.collections.List' is not exportable to JavaScript.",
            "The parameter 1 of 'namesake' type 'jsplan.List' is not exportable to JavaScript.",
            "The parameter 1 of 'mutable' type 'kotlin.collections.MutableList' is not exportable to JavaScript.",
            "The parameter 1 of 'other' type 'kotlin.collections.Set' is not exportable to JavaScript.",
        ])
        let ranges = try ["direct", "direct", "rejected", "rejected", "deep", "namesake", "mutable", "other"]
            .map { try declarationRange(["jsplan", $0], in: ctx) }
        #expect(warnings.map(\.primaryRange) == ranges)
    }

    private func declarationRange(_ name: [String], in ctx: CompilationContext) throws -> SourceRange {
        let symbols = try #require(ctx.sema?.symbols)
        let fqName = name.map(ctx.interner.intern)
        let symbol = try #require(symbols.lookup(fqName: fqName))
        return try #require(symbols.symbol(symbol)?.declSite)
    }
}

#if canImport(Testing)
import Foundation

struct JsExportAnnotationTests {
        // These tests cover native Sema acceptance and metadata only, not Kotlin/JS export emission.
        @Test
        func sourceBackedDeclarationsPreserveExportIntentAndOptInMetadata() throws {
            let ctx = makeContextFromSource("""
            package jscontract

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            class ExportedBox(val value: Int = 7)
            """, includeStdlib: true)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION" })
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE" })

            let sema = try #require(ctx.sema)
            let exportedBox = try #require(ctx.symbol("jscontract.ExportedBox"))
            #expect(sema.symbols.annotations(for: exportedBox).contains { $0.annotationFQName == "kotlin.js.JsExport" })

            let jsExport = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "js", "JsExport"].map(ctx.interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .annotationClass
            })
            #expect(sema.symbols.annotations(for: jsExport).contains { $0.annotationFQName == "kotlin.js.ExperimentalJsExport" })
            #expect(sema.symbols.annotations(for: jsExport).contains { annotation in
                annotation.annotationFQName == "kotlin.annotation.Target"
                    && ["CLASS", "PROPERTY", "FUNCTION", "FILE"].allSatisfy { target in
                        annotation.arguments.contains { $0.contains(target) }
                    }
            })
            #expect(sema.symbols.annotations(for: jsExport).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("BINARY") }
            })

            let marker = try #require(sema.symbols.lookupAll(fqName: ["kotlin", "js", "ExperimentalJsExport"].map(ctx.interner.intern)).first {
                sema.symbols.symbol($0)?.kind == .annotationClass
            })
            #expect(sema.symbols.annotations(for: marker).contains {
                $0.annotationFQName == "kotlin.RequiresOptIn" && $0.arguments.contains { $0.contains("WARNING") }
            })
            #expect(sema.symbols.annotations(for: marker).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("BINARY") }
            })
        }

        @Test
        func fileAndDeclarationExportTargetsAreAccepted() throws {
            let ctx = try semaContext(from: """
                @file:OptIn(kotlin.js.ExperimentalJsExport::class)
                @file:kotlin.js.JsExport
                package jscontract

                @kotlin.js.JsExport
                class ExplicitlyExported

                @kotlin.js.JsExport
                fun exportedFunction(): Int = 1

                @kotlin.js.JsExport
                val exportedProperty: Int = 2

                class ExportedByFile
                """, includeStdlib: true)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" }, "\(ctx.diagnostics.diagnostics)")
            let file = try #require(ctx.ast?.files.first)
            #expect(file.annotations.contains { $0.name == "kotlin.js.JsExport" })
            let sema = try #require(ctx.sema)
            let explicit = try #require(ctx.symbol("jscontract.ExplicitlyExported"))
            #expect(sema.symbols.annotations(for: explicit).contains { $0.annotationFQName == "kotlin.js.JsExport" })
            let exportedFunction = try #require(ctx.symbol("jscontract.exportedFunction"))
            #expect(sema.symbols.annotations(for: exportedFunction).contains { $0.annotationFQName == "kotlin.js.JsExport" })
            let exportedProperty = try #require(ctx.symbol("jscontract.exportedProperty"))
            #expect(sema.symbols.annotations(for: exportedProperty).contains { $0.annotationFQName == "kotlin.js.JsExport" })
        }

        @Test
        func exportArgumentCountAndGetterTargetAreRejected() throws {
            let ctx = makeContextFromSources([
                """
                @file:OptIn(kotlin.js.ExperimentalJsExport::class)
                package badarity

                @kotlin.js.JsExport("unexpected")
                class BadArity

                @kotlin.js.ExperimentalJsExport("unexpected")
                class BadMarkerArity
                """,
                """
                @file:OptIn(kotlin.js.ExperimentalJsExport::class)
                package badtarget

                class Holder {
                    @get:kotlin.js.JsExport
                    val value: Int get() = 1
                }
                """,
            ], includeStdlib: true)
            try runSema(ctx)

            let diagnostics = ctx.diagnostics.diagnostics
            #expect(diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-ANNOTATION-TOO-MANY-ARGUMENTS" && $0.severity == .error
            }.count == 2, "JsExport and its marker take no arguments: \(diagnostics)")
            #expect(!diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0022" && $0.message == "Unresolved reference 'kotlin'."
            }, "Annotation construction should not re-resolve the qualified package name: \(diagnostics)")
            #expect(diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" && $0.severity == .error
            }, "\(diagnostics)")
        }

        @Test
        func markerUsageAndExportAnnotationHaveSeparateEffects() throws {
            let ctx = try semaContext(from: """
            package jscontract

            @kotlin.js.ExperimentalJsExport
            class MarkerOnly

            @kotlin.js.JsExport
            class ExportedWithoutOptIn

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            fun useMarkerWithOptIn(value: MarkerOnly) {}

            fun useMarkerWithoutOptIn(value: MarkerOnly) {}

            fun useExportedWithoutOptIn(value: ExportedWithoutOptIn) {}
            """, expecting: [.warning("KSWIFTK-SEMA-OPT-IN", count: 2)], includeStdlib: true)

            let optInWarnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(optInWarnings.count == 2, "Expected a warning for @JsExport itself and the unopted marker-only API use: \(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let markerOnly = try #require(ctx.symbol("jscontract.MarkerOnly"))
            let exportedWithoutOptIn = try #require(ctx.symbol("jscontract.ExportedWithoutOptIn"))
            #expect(sema.symbols.annotations(for: markerOnly).contains { $0.annotationFQName == "kotlin.js.ExperimentalJsExport" })
            #expect(!sema.symbols.annotations(for: markerOnly).contains { $0.annotationFQName == "kotlin.js.JsExport" })
            #expect(sema.symbols.annotations(for: exportedWithoutOptIn).contains { $0.annotationFQName == "kotlin.js.JsExport" })
        }

        @Test
        func fileOptInCoversMarkerUsesThroughoutTheFile() throws {
            let ctx = try semaContext(from: """
                @file:OptIn(kotlin.js.ExperimentalJsExport::class)
                package optedfile

                @kotlin.js.ExperimentalJsExport
                class ExperimentalApi

                fun use(value: ExperimentalApi) {}
                """, includeStdlib: true)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }, "\(ctx.diagnostics.diagnostics)")
        }

        @Test
        func classOptInMarkerAlsoAppliesToMemberPropertyAccess() throws {
            let ctx = try semaContext(from: """
            package jscontract

            @kotlin.js.ExperimentalJsExport
            class ExportedBox(val value: Int = 7)

            fun readExportedValue(): Int = ExportedBox().value
            """, expecting: [.warning("KSWIFTK-SEMA-OPT-IN", count: 2)], includeStdlib: true)

            let warnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }
            #expect(warnings.count == 2, "Expected opt-in warnings for both the constructor and member property: \(ctx.diagnostics.diagnostics)")
        }

        @Test
        func markerWithoutExplicitTargetCannotAnnotateFile() throws {
            let ctx = try semaContext(from: """
            @file:kotlin.js.ExperimentalJsExport
            package jscontract

            class FileMarkerUse
            """, expecting: [.anySeverity("KSWIFTK-SEMA-ANNOTATION-TARGET", atLeast: true)], includeStdlib: true)

            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" && $0.severity == .error
            }, "\(ctx.diagnostics.diagnostics)")
        }

        // Regression for KUU-4085: the bundled kotlin.js.JsExport lacked its
        // nested Ignore/Default annotations, breaking @JsExport.Ignore and
        // `import kotlin.js.JsExport.Ignore` (e.g. pbandk commonMain).
        @Test
        func nestedIgnoreAndDefaultAnnotationsResolve() throws {
            let ctx = try semaContext(from: """
            package jscontract
            import kotlin.js.JsExport

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @JsExport
            class ExportedBox {
                @JsExport.Ignore
                fun hidden(): Int = 0

                fun shown(): Int = 1
            }

            @JsExport.Ignore
            class HiddenBox

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @JsExport.Default
            fun defaultExported(): Int = 2
            """, includeStdlib: true)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let hidden = try #require(ctx.symbol("jscontract.ExportedBox.hidden"))
            #expect(sema.symbols.annotations(for: hidden).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Ignore"
            })
            let hiddenBox = try #require(ctx.symbol("jscontract.HiddenBox"))
            #expect(sema.symbols.annotations(for: hiddenBox).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Ignore"
            })
            let defaultExported = try #require(ctx.symbol("jscontract.defaultExported"))
            #expect(sema.symbols.annotations(for: defaultExported).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Default"
            })

            let ignoreClass = try #require(sema.symbols.lookupAll(
                fqName: ["kotlin", "js", "JsExport", "Ignore"].map(ctx.interner.intern)
            ).first {
                sema.symbols.symbol($0)?.kind == .annotationClass
            })
            #expect(sema.symbols.annotations(for: ignoreClass).contains { annotation in
                annotation.annotationFQName == "kotlin.annotation.Target"
                    && ["CLASS", "PROPERTY", "FUNCTION", "CONSTRUCTOR"].allSatisfy { target in
                        annotation.arguments.contains { $0.contains(target) }
                    }
            })
            let defaultClass = try #require(sema.symbols.lookupAll(
                fqName: ["kotlin", "js", "JsExport", "Default"].map(ctx.interner.intern)
            ).first {
                sema.symbols.symbol($0)?.kind == .annotationClass
            })
            #expect(sema.symbols.annotations(for: defaultClass).contains { annotation in
                annotation.annotationFQName == "kotlin.annotation.Target"
                    && ["CLASS", "PROPERTY", "FUNCTION"].allSatisfy { target in
                        annotation.arguments.contains { $0.contains(target) }
                    }
            })
        }

        @Test
        func nestedIgnoreResolvesViaImport() throws {
            let ctx = try semaContext(from: """
            package jscontract
            import kotlin.js.JsExport.Ignore

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            class ExportedBox {
                @Ignore
                fun hidden(): Int = 0
            }
            """, includeStdlib: true)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let hidden = try #require(ctx.symbol("jscontract.ExportedBox.hidden"))
            #expect(sema.symbols.annotations(for: hidden).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Ignore"
            })
        }

        @Test
        func unsupportedExportDeclarationsAndTypesMatchAuditedSeverity() throws {
            let ctx = makeContextFromSource("""
            package jscontract

            class InternalBox

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            suspend fun suspended(): Int = 1

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            fun exposesInternalType(): InternalBox = InternalBox()
            """, includeStdlib: true)
            try runSema(ctx)

            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION" && $0.severity == .error
            }, "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE" && $0.severity == .warning
            }, "\(ctx.diagnostics.diagnostics)")
        }
    }
#endif
