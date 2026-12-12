#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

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

struct JsFileNameAnnotationTests {
        @Test
        func fileNameAndMarkerContractIsSourceBacked() throws {
            let ctx = makeContextFromSources([
                """
                @file:kotlin.js.JsFileName("JsAnnotationsCase")
                package validfile
                class FileNamedDeclaration
                """,
                """
                @file:kotlin.js.JsFileName(FILE_NAME)
                package constfile
                const val FILE_NAME: String = "ConstFileName"
                class ConstNamedDeclaration
                """,
                """
                @file:kotlin.js.JsFileName(42)
                package badtype
                class WrongType
                """,
                """
                @file:kotlin.js.JsFileName(42.5)
                package badfloattype
                class WrongFloatType
                """,
                """
                @file:kotlin.js.JsFileName(fileName())
                package badconst
                fun fileName(): String = "dynamic"
                class NonConstant
                """,
                """
                @file:kotlin.js.JsFileName()
                package missingarg
                class MissingArgument
                """,
                """
                @file:kotlin.js.JsFileName("a", "b")
                package extraarg
                class ExtraArgument
                """,
                """
                @file:kotlin.js.ExperimentalJsFileName("JsAnnotationsCase")
                package badmarkerfile
                class FileMarkerUse
                """,
                """
                package baddeclaration
                @kotlin.js.JsFileName("WrongTarget")
                class DeclarationUse
                """,
                """
                package unopted
                @kotlin.js.ExperimentalJsFileName
                class ExperimentalApi
                fun use(value: ExperimentalApi) {}
                """,
                """
                @file:OptIn(kotlin.js.ExperimentalJsFileName::class)
                package opted
                @kotlin.js.ExperimentalJsFileName
                class ExperimentalApi
                fun use(value: ExperimentalApi) {}
                """,
            ], includeStdlib: true)
            try runSema(ctx)

            let diagnostics = ctx.diagnostics.diagnostics
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 2, "\(diagnostics)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-TYPE" }.count == 2, "\(diagnostics)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-CONST" }.count == 1, "\(diagnostics)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-ARGUMENT-ARITY" }.count == 3, "\(diagnostics)")
            #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning }.count == 1, "\(diagnostics)")
            #expect(!diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0022" && $0.message == "Unresolved reference 'kotlin'."
            }, "File annotation validation should not re-resolve the qualified package name: \(diagnostics)")

            let sema = try #require(ctx.sema)
            let jsFileName = try #require(ctx.symbol("kotlin.js.JsFileName"))
            #expect(sema.symbols.annotations(for: jsFileName).contains {
                $0.annotationFQName == "kotlin.annotation.Target" && $0.arguments.contains { $0.contains("FILE") }
            })
            #expect(sema.symbols.annotations(for: jsFileName).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("SOURCE") }
            })
            #expect(!sema.symbols.annotations(for: jsFileName).contains {
                $0.annotationFQName == "kotlin.js.ExperimentalJsFileName"
            })

            let sourceFile = try #require(ctx.ast?.files.first { $0.packageFQName.map { ctx.interner.resolve($0) } == ["validfile"] })
            #expect(sourceFile.annotations.contains {
                $0.name == "kotlin.js.JsFileName" && $0.arguments.contains { $0.contains("JsAnnotationsCase") }
            })
            let validPackage = ctx.symbol("validfile")
            #expect(validPackage.map { packageID in
                !sema.symbols.annotations(for: packageID).contains { $0.annotationFQName == "kotlin.js.JsFileName" }
            } ?? true)

            let marker = try #require(sema.symbols.lookup(fqName: ["kotlin", "js", "ExperimentalJsFileName"].map(ctx.interner.intern)))
            #expect(sema.symbols.annotations(for: marker).contains {
                $0.annotationFQName == "kotlin.RequiresOptIn" && $0.arguments.contains { $0.contains("WARNING") }
            })
            #expect(sema.symbols.annotations(for: marker).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("BINARY") }
            })
        }

        @Test
        func auditedAlternativeFixtureUsesJsFileNameOnTheFile() throws {
            // Kotlin 2.3.10 rejects the original marker-with-argument file use; this is the valid replacement.
            let ctx = try semaContext(from: """
                @file:OptIn(kotlin.js.ExperimentalJsFileName::class)
                @file:kotlin.js.JsFileName("JsAnnotationsCase")
                package jsannotations

                class FileNamedDeclaration
                """, includeStdlib: true)

            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" }, "\(ctx.diagnostics.diagnostics)")

            let file = try #require(ctx.ast?.files.first)
            #expect(file.annotations.contains {
                $0.name == "kotlin.js.JsFileName" && $0.arguments.contains { $0.contains("JsAnnotationsCase") }
            })
            let sema = try #require(ctx.sema)
            let marker = try #require(ctx.symbol("kotlin.js.ExperimentalJsFileName"))
            let fileName = try #require(ctx.symbol("kotlin.js.JsFileName"))
            #expect(sema.symbols.annotations(for: marker).contains { $0.annotationFQName == "kotlin.RequiresOptIn" })
            #expect(!sema.symbols.annotations(for: marker).contains { $0.annotationFQName == "kotlin.js.JsFileName" })
            #expect(!sema.symbols.annotations(for: fileName).contains { $0.annotationFQName == "kotlin.js.ExperimentalJsFileName" })
        }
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

    }
#endif
