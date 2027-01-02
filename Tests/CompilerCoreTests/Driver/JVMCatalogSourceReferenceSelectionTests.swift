#if canImport(Testing)
@testable import CompilerCore
import Foundation
import JVMFrontendSyntax
import Testing

struct JVMCatalogSourceReferenceSelectionTests {
    @Test
    func catalogEligibilityOwnsProducerConsumerOrderAndLazySourceObservations() throws {
        let fixture = """
            [
              {"path":"A.kt","virtualPath":"plain","excludeFromStdlibBuild":false},
              {"path":"B.kt","virtualPath":"producer","excludeFromStdlibBuild":false,"onlyForStdlibBuild":true},
              {"path":"C.kt","virtualPath":"consumer","excludeFromStdlibBuild":true},
              {"path":"D.kt","virtualPath":"optional","excludeFromStdlibBuild":false,"consumerIdentifiers":["A","B"]},
              {"path":"E.kt","virtualPath":"gated","excludeFromStdlibBuild":false,"consumerCapability":"kotlinPath"},
              {"path":"F.kt","virtualPath":"both","excludeFromStdlibBuild":true,"consumerIdentifiers":["B"],"consumerCapability":"kotlinPath"},
              {"path":"G.kt","virtualPath":"empty","excludeFromStdlibBuild":false,"consumerIdentifiers":[]}
            ]
            """
        let declarations = try JSONDecoder().decode(
            [JVMStdlibCatalog.Declaration].self, from: Data(fixture.utf8)
        )

        func select(
            _ declarations: [JVMStdlibCatalog.Declaration],
            producer: Bool, references: Set<String>, pathAvailable: Bool,
            expected: [String], expectedObservations: [String]
        ) {
            var observations: [String] = []
            let selected = JVMCatalogSourceSelection.select(
                declarations, stdlibOnly: producer,
                sourceReferences: { requested in
                    observations.append("refs")
                    #expect(requested == Set(declarations.flatMap { $0.consumerIdentifiers ?? [] }))
                    return references
                },
                usesKotlinPath: {
                    observations.append("path")
                    return pathAvailable
                }
            )
            #expect(selected.map(\.virtualPath) == expected)
            #expect(observations == expectedObservations)
        }

        select(declarations, producer: true, references: [], pathAvailable: false,
               expected: ["plain", "producer", "optional", "gated", "empty"], expectedObservations: [])
        select(declarations, producer: false, references: [], pathAvailable: false,
               expected: ["plain", "consumer"], expectedObservations: ["refs", "path"])
        select(declarations, producer: false, references: ["A"], pathAvailable: true,
               expected: ["plain", "consumer", "optional", "gated"], expectedObservations: ["refs", "path"])
        select(declarations, producer: false, references: ["B"], pathAvailable: true,
               expected: ["plain", "consumer", "optional", "gated", "both"], expectedObservations: ["refs", "path"])
        select(Array(declarations.prefix(2)), producer: false, references: [], pathAvailable: true,
               expected: ["plain"], expectedObservations: ["refs"])
    }

    @Test
    func optionalProgressionDeclarationsFollowUserSyntax() throws {
        let cases: [(String, SourceOrigin, Bool, Bool)] = [
            ("fun f() = listOf(1).reversed()", .user, false, false),
            ("fun f() = (5 downTo 1).reversed()", .user, true, false),
            ("fun f(r: IntRange) = r.contains(1)", .user, true, false),
            ("fun f(r: CharRange) = r", .user, false, true),
            ("fun f() = \"IntRange\"", .user, false, false),
            ("// IntRange\nfun f() = 1", .user, false, false),
            ("fun f() = (5 downTo 1).reversed()", .residualStdlib, false, false),
            ("fun f(r: CharRange) = r", .residualStdlib, false, false),
        ]
        for (source, origin, intProgression, charProgression) in cases {
            let sources = SourceManager()
            _ = sources.addFile(path: "Selection.kt", contents: Data(source.utf8), origin: origin)
            let options = CompilerOptions(
                moduleName: "CatalogSelection", inputs: ["Selection.kt"], outputPath: "probe.jar",
                emit: .jvmJar, target: .hostDefault(), includeStdlib: false
            )
            let context = CompilationContext(
                options: options, sourceManager: sources,
                diagnostics: DiagnosticEngine(), interner: StringInterner()
            )
            let paths = Set(try JVMStdlibCatalog.selectedDeclarations(in: context).map(\.virtualPath))
            #expect(paths.contains("<kswiftk-jvm>/int-progression-functions.kt") == intProgression, "\(source)")
            #expect(paths.contains("<kswiftk-jvm>/char-progression-functions.kt") == charProgression, "\(source)")
        }
    }
}
#endif
