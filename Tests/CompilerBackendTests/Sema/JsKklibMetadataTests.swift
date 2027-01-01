#if canImport(Testing)
    @testable import CompilerBackend
    @testable import CompilerCore
    @testable import CompilerTestSupport
    import Foundation
    import Testing

    private func checkOptInWarning(
        in context: CompilationContext, marker: String, usage: String
    ) throws {
        #expect(context.errorDiagnostics.isEmpty, "\(context.errorDiagnostics)")
        let diagnostics = context.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        #expect(diagnostics.count == 1, "\(diagnostics)")
        let warning = try #require(diagnostics.first)
        #expect(warning.severity == .warning)
        #expect(warning.message.contains(marker))
        let range = try #require(warning.primaryRange)
        #expect(context.sourceManager.slice(range).contains(usage))
    }

    struct JsExportKklibMetadataTests {
        @Test
        func exportIntentAndOptInDiagnosticSurviveKklibImport() throws {
            let librarySource = """
            package jscontract

            @kotlin.OptIn(kotlin.js.ExperimentalJsExport::class)
            @kotlin.js.JsExport
            class ExportedBox(val value: Int = 7)

            @kotlin.js.ExperimentalJsExport
            class MarkedBox
            """
            // Opting in at the export declaration does not propagate the
            // requirement to clients. An explicit marker on an API does.
            let usage = """
            fun accept(box: ExportedBox) {}
            fun gated(box: MarkedBox) {}
            """
            let sourceInjected = try semaContext(
                from: librarySource + "\n" + usage,
                expecting: [.warning("KSWIFTK-SEMA-OPT-IN", containing: "ExperimentalJsExport")],
                includeStdlib: true
            )
            try checkOptInWarning(in: sourceInjected, marker: "ExperimentalJsExport", usage: "MarkedBox")

            try withCompiledLibrary(source: librarySource, moduleName: "JsExportMetadata") { libraryPath in
                let metadataText = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
                let records = MetadataDecoder().decode(metadataText)
                let exportedRecord = try #require(records.first { $0.fqName == "jscontract.ExportedBox" })
                #expect(exportedRecord.annotations.contains { $0.annotationFQName == "kotlin.js.JsExport" })
                #expect(!exportedRecord.annotations.contains { $0.annotationFQName == "kotlin.js.ExperimentalJsExport" })

                try withTemporaryFile(contents: """
                package client
                import jscontract.ExportedBox
                import jscontract.MarkedBox
                \(usage)
                """) { appPath in
                    let imported = makeCompilationContext(
                        inputs: [appPath],
                        moduleName: "JsExportMetadataClient",
                        emit: .kirDump,
                        searchPaths: [libraryPath],
                        includeStdlib: true
                    )
                    try runSema(imported)

                    try checkOptInWarning(in: imported, marker: "ExperimentalJsExport", usage: "MarkedBox")

                    let sema = try #require(imported.sema)
                    let importedBox = try #require(imported.symbol("jscontract.ExportedBox"))
                    #expect(sema.symbols.annotations(for: importedBox).contains { $0.annotationFQName == "kotlin.js.JsExport" })
                }
            }
        }
    }

    struct JsFileNameKklibMetadataTests {
        @Test
        func declarationMetadataAndOptInDiagnosticsSurviveKklibImport() throws {
            let librarySource = """
            @file:kotlin.js.JsFileName("LibraryOutput")
            package jscontract

            @kotlin.js.ExperimentalJsFileName
            class ExperimentalApi
            """
            let sourceInjected = try semaContext(from: """
            package jscontract

            @kotlin.js.ExperimentalJsFileName
            class ExperimentalApi
            fun use(value: ExperimentalApi) {}
            """, expecting: [.warning("KSWIFTK-SEMA-OPT-IN", containing: "ExperimentalJsFileName")], includeStdlib: true)
            try checkOptInWarning(in: sourceInjected, marker: "ExperimentalJsFileName", usage: "ExperimentalApi")

            let sourceSema = try #require(sourceInjected.sema)
            let sourceApi = try #require(sourceSema.symbols.lookup(fqName: ["jscontract", "ExperimentalApi"].map(sourceInjected.interner.intern)))
            let sourceApiMarkerAnnotations = sourceSema.symbols.annotations(for: sourceApi).filter {
                $0.annotationFQName == "kotlin.js.ExperimentalJsFileName"
            }
            #expect(sourceApiMarkerAnnotations.count == 1)
            let sourceAnnotation = try #require(sourceApiMarkerAnnotations.first)
            // The encoder resolves BINARY retention and drops source-local
            // annotation usage IDs when writing a library.
            let encodedMarker = MetadataAnnotationRecord(
                annotationFQName: sourceAnnotation.annotationFQName,
                arguments: sourceAnnotation.arguments,
                useSiteTarget: sourceAnnotation.useSiteTarget,
                retention: .binary
            )

            let sourceMarker = try #require(sourceSema.symbols.lookup(fqName: ["kotlin", "js", "ExperimentalJsFileName"].map(sourceInjected.interner.intern)))
            #expect(sourceSema.symbols.annotations(for: sourceMarker).contains {
                $0.annotationFQName == "kotlin.RequiresOptIn" && $0.arguments.contains { $0.contains("WARNING") }
            })
            #expect(sourceSema.symbols.annotations(for: sourceMarker).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("BINARY") }
            })

            let sourceFileName = try #require(sourceSema.symbols.lookup(fqName: ["kotlin", "js", "JsFileName"].map(sourceInjected.interner.intern)))
            #expect(sourceSema.symbols.annotations(for: sourceFileName).contains {
                $0.annotationFQName == "kotlin.annotation.Target" && $0.arguments.contains { $0.contains("FILE") }
            })
            #expect(sourceSema.symbols.annotations(for: sourceFileName).contains {
                $0.annotationFQName == "kotlin.annotation.Retention" && $0.arguments.contains { $0.contains("SOURCE") }
            })

            try withCompiledLibrary(source: librarySource, moduleName: "JsFileNameMetadata") { libraryPath in
                let metadataText = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
                let records = MetadataDecoder().decode(metadataText)
                let apiRecord = try #require(records.first { $0.fqName == "jscontract.ExperimentalApi" })
                #expect(apiRecord.annotations.filter { $0.annotationFQName == "kotlin.js.ExperimentalJsFileName" } == [encodedMarker])
                let packageRecord = records.first { $0.fqName == "jscontract" && $0.kind == .package }
                #expect(!(packageRecord?.annotations.contains { $0.annotationFQName == "kotlin.js.JsFileName" } ?? false))

                try withTemporaryFile(contents: """
                package client
                import jscontract.ExperimentalApi
                fun use(value: ExperimentalApi) {}
                """) { appPath in
                    let imported = makeCompilationContext(
                        inputs: [appPath],
                        moduleName: "JsFileNameMetadataClient",
                        emit: .kirDump,
                        searchPaths: [libraryPath],
                        includeStdlib: true
                    )
                    try runSema(imported)

                    try checkOptInWarning(in: imported, marker: "ExperimentalJsFileName", usage: "ExperimentalApi")

                    let sema = try #require(imported.sema)
                    let importedApi = try #require(imported.symbol("jscontract.ExperimentalApi"))
                    #expect(sema.symbols.annotations(for: importedApi).filter {
                        $0.annotationFQName == "kotlin.js.ExperimentalJsFileName"
                    } == [encodedMarker])
                }
            }
        }
    }

    struct JsStaticKklibMetadataTests {
        @Test
        func memberIntentAndOptInDiagnosticSurviveKklibImport() throws {
            let librarySource = """
            package jscontract

            @kotlin.OptIn(kotlin.js.ExperimentalJsStatic::class)
            class StaticHolder {
                companion object {
                    @kotlin.js.JsStatic
                    fun message(): String = "static"

                    @kotlin.js.ExperimentalJsStatic
                    @kotlin.js.JsStatic
                    fun gated(): String = "marked"

                    @get:kotlin.js.JsStatic
                    val computed: Int get() = 7

                    @set:kotlin.js.JsStatic
                    var mutable: Int = 1
                }
            }
            """
            let usage = """
            fun use(): String = StaticHolder.message() + StaticHolder.computed
            fun gated(): String = StaticHolder.gated()
            """
            let sourceInjected = try semaContext(
                from: librarySource + "\n" + usage,
                expecting: [.warning("KSWIFTK-SEMA-OPT-IN", containing: "ExperimentalJsStatic")],
                includeStdlib: true
            )
            try checkOptInWarning(in: sourceInjected, marker: "ExperimentalJsStatic", usage: "gated")

            try withCompiledLibrary(source: librarySource, moduleName: "JsStaticMetadata") { libraryPath in
                let metadataText = try Data(contentsOf: URL(fileURLWithPath: libraryPath + "/metadata.bin"))
                let records = MetadataDecoder().decode(metadataText)
                let functionRecord = try #require(records.first { $0.fqName.hasSuffix(".message") })
                #expect(functionRecord.annotations.contains { $0.annotationFQName == "kotlin.js.JsStatic" })
                let propertyRecord = try #require(records.first { $0.fqName.hasSuffix(".computed") })
                #expect(propertyRecord.annotations.contains {
                    $0.annotationFQName == "kotlin.js.JsStatic" && $0.useSiteTarget == "get"
                })
                let setterRecord = try #require(records.first { $0.fqName.hasSuffix(".mutable") })
                #expect(setterRecord.annotations.contains {
                    $0.annotationFQName == "kotlin.js.JsStatic" && $0.useSiteTarget == "set"
                })

                try withTemporaryFile(contents: """
                package client
                import jscontract.StaticHolder
                \(usage)
                """) { appPath in
                    let imported = makeCompilationContext(
                        inputs: [appPath],
                        moduleName: "JsStaticMetadataClient",
                        emit: .kirDump,
                        searchPaths: [libraryPath],
                        includeStdlib: true
                    )
                    try runSema(imported)

                    try checkOptInWarning(in: imported, marker: "ExperimentalJsStatic", usage: "gated")

                    let sema = try #require(imported.sema)
                    let holder = try #require(imported.symbol("jscontract.StaticHolder"))
                    let companion = try #require(sema.symbols.companionObjectSymbol(for: holder))
                    let companionFQName = try #require(sema.symbols.symbol(companion)?.fqName)
                    let message = try #require(sema.symbols.lookup(
                        fqName: companionFQName + [imported.interner.intern("message")]
                    ))
                    let computed = try #require(sema.symbols.lookup(
                        fqName: companionFQName + [imported.interner.intern("computed")]
                    ))
                    let mutable = try #require(sema.symbols.lookup(
                        fqName: companionFQName + [imported.interner.intern("mutable")]
                    ))
                    #expect(sema.symbols.annotations(for: message).contains {
                        $0.annotationFQName == "kotlin.js.JsStatic"
                    })
                    #expect(sema.symbols.annotations(for: computed).contains {
                        $0.annotationFQName == "kotlin.js.JsStatic" && $0.useSiteTarget == "get"
                    })
                    #expect(sema.symbols.annotations(for: mutable).contains {
                        $0.annotationFQName == "kotlin.js.JsStatic" && $0.useSiteTarget == "set"
                    })
                }
            }
        }
    }
#endif
