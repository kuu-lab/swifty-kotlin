#if canImport(Testing)
    @testable import CompilerCore
    import Foundation
    import Testing
@testable import CompilerTestSupport

    struct JsExportAnnotationTests {
        // These tests cover native Sema acceptance and metadata only, not Kotlin/JS export emission.
        private func makeNoStdlibContext(_ sources: [String]) -> CompilationContext {
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
            let paths = sources.indices.map { directory.appendingPathComponent("input\($0).kt").path }
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            for (path, source) in zip(paths, sources) {
                _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
            }
            return context
        }

        private func makeJsExportNoStdlibContext(_ source: String) -> CompilationContext {
            makeNoStdlibContext([
                "package kotlin.js\nannotation class JsExport",
                "package jscontract\nimport kotlin.js.JsExport\n" + source,
            ])
        }
        @Test
        func sourceBackedDeclarationsPreserveExportIntentAndOptInMetadata() throws {
            let ctx = makeContextFromSource("""
            package jscontract

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            class ExportedBox(val value: Int = 7)
            """)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-JS-EXPORT-WRONG-DECLARATION" })
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE" })

            let sema = try #require(ctx.sema)
            let exportedBox = try #require(sema.symbols.lookup(fqName: ["jscontract", "ExportedBox"].map(ctx.interner.intern)))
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
            let ctx = makeContextFromSource(
                """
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
                """
            )
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" }, "\(ctx.diagnostics.diagnostics)")
            let file = try #require(ctx.ast?.files.first)
            #expect(file.annotations.contains { $0.name == "kotlin.js.JsExport" })
            let sema = try #require(ctx.sema)
            let explicit = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "ExplicitlyExported"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.annotations(for: explicit).contains { $0.annotationFQName == "kotlin.js.JsExport" })
            let exportedFunction = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "exportedFunction"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.annotations(for: exportedFunction).contains { $0.annotationFQName == "kotlin.js.JsExport" })
            let exportedProperty = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "exportedProperty"].map(ctx.interner.intern)
            ))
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
            ])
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
            let ctx = makeContextFromSource("""
            package jscontract

            @kotlin.js.ExperimentalJsExport
            class MarkerOnly

            @kotlin.js.JsExport
            class ExportedWithoutOptIn

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            fun useMarkerWithOptIn(value: MarkerOnly) {}

            fun useMarkerWithoutOptIn(value: MarkerOnly) {}

            fun useExportedWithoutOptIn(value: ExportedWithoutOptIn) {}
            """)
            try runSema(ctx)

            let optInWarnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(optInWarnings.count == 2, "Expected a warning for @JsExport itself and the unopted marker-only API use: \(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let markerOnly = try #require(sema.symbols.lookup(fqName: ["jscontract", "MarkerOnly"].map(ctx.interner.intern)))
            let exportedWithoutOptIn = try #require(sema.symbols.lookup(fqName: ["jscontract", "ExportedWithoutOptIn"].map(ctx.interner.intern)))
            #expect(sema.symbols.annotations(for: markerOnly).contains { $0.annotationFQName == "kotlin.js.ExperimentalJsExport" })
            #expect(!sema.symbols.annotations(for: markerOnly).contains { $0.annotationFQName == "kotlin.js.JsExport" })
            #expect(sema.symbols.annotations(for: exportedWithoutOptIn).contains { $0.annotationFQName == "kotlin.js.JsExport" })
        }

        @Test
        func fileOptInCoversMarkerUsesThroughoutTheFile() throws {
            let ctx = makeContextFromSource(
                """
                @file:OptIn(kotlin.js.ExperimentalJsExport::class)
                package optedfile

                @kotlin.js.ExperimentalJsExport
                class ExperimentalApi

                fun use(value: ExperimentalApi) {}
                """
            )
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }, "\(ctx.diagnostics.diagnostics)")
        }

        @Test
        func classOptInMarkerAlsoAppliesToMemberPropertyAccess() throws {
            let ctx = makeContextFromSource("""
            package jscontract

            @kotlin.js.ExperimentalJsExport
            class ExportedBox(val value: Int = 7)

            fun readExportedValue(): Int = ExportedBox().value
            """)
            try runSema(ctx)

            let warnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
            }
            #expect(warnings.count == 2, "Expected opt-in warnings for both the constructor and member property: \(ctx.diagnostics.diagnostics)")
        }

        @Test
        func markerWithoutExplicitTargetCannotAnnotateFile() throws {
            let ctx = makeContextFromSource("""
            @file:kotlin.js.ExperimentalJsExport
            package jscontract

            class FileMarkerUse
            """)
            try runSema(ctx)

            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" && $0.severity == .error
            }, "\(ctx.diagnostics.diagnostics)")
        }

        // Regression for KUU-4085: the bundled kotlin.js.JsExport lacked its
        // nested Ignore/Default annotations, breaking @JsExport.Ignore and
        // `import kotlin.js.JsExport.Ignore` (e.g. pbandk commonMain).
        @Test
        func nestedIgnoreAndDefaultAnnotationsResolve() throws {
            let ctx = makeContextFromSource("""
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
            """)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

            let sema = try #require(ctx.sema)
            let hidden = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "ExportedBox", "hidden"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.annotations(for: hidden).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Ignore"
            })
            let hiddenBox = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "HiddenBox"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.annotations(for: hiddenBox).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Ignore"
            })
            let defaultExported = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "defaultExported"].map(ctx.interner.intern)
            ))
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
            let ctx = makeContextFromSource("""
            package jscontract
            import kotlin.js.JsExport.Ignore

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            class ExportedBox {
                @Ignore
                fun hidden(): Int = 0
            }
            """)
            try runSema(ctx)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let hidden = try #require(sema.symbols.lookup(
                fqName: ["jscontract", "ExportedBox", "hidden"].map(ctx.interner.intern)
            ))
            #expect(sema.symbols.annotations(for: hidden).contains {
                $0.annotationFQName == "kotlin.js.JsExport.Ignore"
            })
        }

        @Test
        func unitIsAllowedOnlyInFunctionReturnPosition() throws {
            let ctx = makeJsExportNoStdlibContext("""
            @JsExport
            fun takesUnit(value: Unit) {}

            @JsExport
            fun returnsUnit(): Unit {}
            """)
            try runSema(ctx)

            let warnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE"
            }
            #expect(warnings.count == 1, "\(ctx.diagnostics.diagnostics)")
            #expect(warnings.first?.message.contains("parameter 1 of 'takesUnit'") == true)
        }

        @Test
        func nestedArraysAreCheckedRecursivelyAndStarIsRejected() throws {
            let ctx = makeJsExportNoStdlibContext("""
            @JsExport
            fun nestedArray(value: Array<Array<String>>) {}

            @JsExport
            fun nestedStarArray(value: Array<Array<*>>) {}

            @JsExport
            fun directStarArray(value: Array<*>) {}
            """)
            try runSema(ctx)

            let warnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE"
            }
            #expect(warnings.count == 2, "\(ctx.diagnostics.diagnostics)")
            #expect(warnings.contains { $0.message.contains("nestedStarArray") })
            #expect(warnings.contains { $0.message.contains("directStarArray") })
        }

        @Test
        func externalClassesAndFunctionTypeResultsFollowExportRules() throws {
            let ctx = makeJsExportNoStdlibContext("""
            external class ExternalBox

            @JsExport
            fun acceptsExternal(value: ExternalBox) {}

            @JsExport
            fun acceptsFunctionReturningUnit(value: () -> Unit) {}

            @JsExport
            fun acceptsFunctionTakingUnit(value: (Unit) -> Int) {}
            """)
            try runSema(ctx)

            let warnings = ctx.diagnostics.diagnostics.filter {
                $0.code == "KSWIFTK-SEMA-JS-EXPORT-NON-EXPORTABLE-TYPE"
            }
            #expect(warnings.count == 1, "\(ctx.diagnostics.diagnostics)")
            #expect(warnings.first?.message.contains("acceptsFunctionTakingUnit") == true)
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
            """)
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
