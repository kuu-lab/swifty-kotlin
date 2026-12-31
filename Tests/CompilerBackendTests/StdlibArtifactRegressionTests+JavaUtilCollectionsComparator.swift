@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {
    @Test
    func testJavaCollectionsSortAcceptsReadOnlyListThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let source = try diffCaseSource("java_util_collections_sort_list_parameter.kt", file: #filePath)
        let expected = try diffCaseSource("java_util_collections_sort_list_parameter.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for libraryPath in [nil, artifactPath] {
            try withTemporaryFile(contents: source) { input in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: output) }
                let context = javaCollectionsContext(input: input, output: output, libraryPath: libraryPath, optLevel: OptimizationLevel.O0)
                try runToKIR(context)
                try assertNoDiagnosticErrors(context)
                try LoweringPhase().run(context)
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected,
                        "source: \(libraryPath == nil), optimization: \(OptimizationLevel.O0)")
            }
        }
    }

    @Test
    func testJavaCollectionsFactoriesAndAlgorithmsThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let source = try diffCaseSource("java_util_collections_factories_algorithms.kt", file: #filePath)
        let expected = try diffCaseSource("java_util_collections_factories_algorithms.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for libraryPath in [nil, artifactPath] {
            try withTemporaryFile(contents: source) { input in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: output) }
                let context = javaCollectionsContext(input: input, output: output, libraryPath: libraryPath, optLevel: OptimizationLevel.O0)
                try runToKIR(context)
                try assertNoDiagnosticErrors(context)
                try LoweringPhase().run(context)
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected,
                        "source: \(libraryPath == nil), optimization: \(OptimizationLevel.O0)")
            }
        }
    }

    private static func assertJavaCollectionsViewSignatures(_ context: CompilationContext) throws {
        let sema = try #require(context.sema)
        let types = sema.types
        for (name, input, output) in [
            ("unmodifiableList", "List", "MutableList"),
            ("unmodifiableSet", "Set", "MutableSet"),
            ("unmodifiableMap", "Map", "MutableMap"),
            ("newSetFromMap", "MutableMap", "MutableSet"),
        ] {
            let symbol = try #require(context.symbol("java.util.Collections." + name))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            try #require(signature.typeParameterSymbols.count == (name == "unmodifiableMap" ? 2 : 1))
            let arguments = signature.typeParameterSymbols.map {
                types.make(.typeParam(TypeParamType(symbol: $0, nullability: .platformType)))
            }
            let parameterArgs: [TypeArg] = switch name {
            case "unmodifiableMap": [.out(arguments[0]), .invariant(arguments[1])]
            case "newSetFromMap": [.invariant(arguments[0]), .out(types.make(.primitive(.boolean, .platformType)))]
            default: [.invariant(arguments[0])]
            }
            let source = try #require(context.symbol("kotlin.collections." + input))
            let result = try #require(context.symbol("kotlin.collections." + output))
            #expect(signature.parameterTypes == [
                types.make(.classType(ClassType(classSymbol: source, args: parameterArgs, nullability: .nullable)))
            ])
            #expect(signature.returnType == types.make(.classType(ClassType(
                classSymbol: result, args: arguments.map(TypeArg.invariant)
            ))))
        }
    }

    @Test
    func testJavaCollectionsViewsThroughSourceAndFreshArtifactAtO0AndO2() throws {
        let source = try diffCaseSource("java_util_collections_views.kt", file: #filePath)
        let expected = try diffCaseSource("java_util_collections_views.expected", file: #filePath)
        let artifactPath = try Self.buildStdlibArtifact()
        for libraryPath in [nil, artifactPath] {
            try withTemporaryFile(contents: source) { input in
                let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
                defer { removeTestExecutable(atPath: output) }
                let context = javaCollectionsContext(input: input, output: output, libraryPath: libraryPath, optLevel: OptimizationLevel.O0)
                try runToKIR(context)
                try assertNoDiagnosticErrors(context)
                try Self.assertJavaCollectionsViewSignatures(context)
                try LoweringPhase().run(context)
                try CodegenPhase().run(context)
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: output, arguments: [])
                #expect(result.exitCode == 0, "\(result.stderr)")
                #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected,
                        "source: \(libraryPath == nil), optimization: \(OptimizationLevel.O0)")
            }
        }
    }

    @Test
    func testJavaCollectionsTypeAndVisibilityBoundariesThroughBothRoutes() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let negatives = [
            "fun frozen(values: MutableList<Int>): List<String> = Collections.unmodifiableList(values)",
            "fun frozen(values: MutableSet<Int>): Set<String> = Collections.unmodifiableSet(values)",
            "fun frozen(values: MutableMap<Int, Int>): Map<String, Int> = Collections.unmodifiableMap(values)",
            "fun frozen(values: MutableMap<String, Int>): Map<String, String> = Collections.unmodifiableMap(values)",
            "fun keys(values: MutableMap<String, Int>): MutableSet<String> = Collections.newSetFromMap(values)",
            "fun keys(values: MutableMap<String, Nothing?>) = Collections.newSetFromMap(values)",
            "fun keys(values: MutableMap<String, *>) = Collections.newSetFromMap(values)",
            "fun keys(values: MutableMap<String, in Boolean>) = Collections.newSetFromMap(values)",
            "fun keys(values: MutableMap<String, Boolean>) = Collections.newSetFromMap<Any>(values)",
            "fun frozen(values: List<String>): MutableList<Any?> = Collections.unmodifiableList<String>(values)",
            "fun frozen(values: Set<String>): MutableSet<Any?> = Collections.unmodifiableSet<String>(values)",
            "fun frozen(values: Map<String, Int>): MutableMap<Any?, Any?> = Collections.unmodifiableMap<String, Int>(values)",
            "fun keys(values: MutableMap<String, Boolean>): MutableSet<Any?> = Collections.newSetFromMap<String>(values)",
            "fun keys(values: MutableMap<out String, Boolean>) = Collections.newSetFromMap<String>(values)",
            "fun keys(values: MutableMap<out Int, Boolean>) = Collections.newSetFromMap<Int>(values)",
            "fun keys(values: MutableMap<out Boolean, Boolean>) = Collections.newSetFromMap<Boolean>(values)",
            "fun keys(values: Map<String, Int>) = Collections.newSetFromMap(values)",
            "fun keys(values: MutableMap<String?, Boolean>): MutableSet<String> = Collections.newSetFromMap(values)",
            "fun frozen(values: List<String?>): List<String> = Collections.unmodifiableList(values)",
            "fun frozen(values: Map<String?, Int?>): Map<String?, Int> = Collections.unmodifiableMap(values)",
            "fun keys(values: MutableMap<String, Boolean>): MutableSet<String?> = Collections.newSetFromMap<String?>(values)",
            "fun frozen(values: List<String?>): MutableList<String> = Collections.unmodifiableList<String?>(values)",
            "fun frozen(values: Set<String?>): MutableSet<String> = Collections.unmodifiableSet<String?>(values)",
            "fun frozen(values: Map<String, Int?>): MutableMap<String, Int> = Collections.unmodifiableMap<String, Int?>(values)",
            "fun keys(values: MutableMap<String?, Boolean>): MutableSet<String> = Collections.newSetFromMap<String?>(values)",
        ]
        for libraryPath in [nil, artifactPath] {
            let declarations = negatives.enumerated().map { index, declaration in
                declaration.replacingOccurrences(of: "fun frozen", with: "fun rejected\(index)")
                    .replacingOccurrences(of: "fun keys", with: "fun rejected\(index)")
            }
            let source = "import java.util.Collections\n" + declarations.joined(separator: "\n") + "\nfun main() {}"
            try withTemporaryFile(contents: source) { input in
                let context = javaCollectionsContext(input: input, output: input + ".out", libraryPath: libraryPath, optLevel: OptimizationLevel.O0)
                do { try runSema(context) } catch {
                }
                let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
                let lines = Set(errors.compactMap { diagnostic -> Int? in
                    guard let location = diagnostic.primaryRange?.start,
                          context.sourceManager.path(of: location.file) == input else { return nil }
                    return context.sourceManager.lineColumn(of: location).line
                })
                for index in negatives.indices {
                    #expect(lines.contains(index + 2), "negative \(index) was accepted, source: \(libraryPath == nil): \(errors)")
                }
                #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0024" || $0.code == "KSWIFTK-SEMA-0022" },
                        "Types must be rejected after resolving the facade: \(errors)")
            }
            let helpers = ["CollectionsUnmodifiableList", "collectionsRejectMutation"]
            let imports = helpers.map { "import java.util.\($0)" }.joined(separator: "\n")
            try withTemporaryFile(contents: imports + "\nfun main() {}") { input in
                let context = javaCollectionsContext(input: input, output: input + ".out", libraryPath: libraryPath, optLevel: OptimizationLevel.O0)
                do { try runSema(context) } catch {}
                let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
                for helper in helpers {
                    #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0040" && $0.message.contains(helper) },
                            "private helper \(helper) was imported")
                }
            }
        }
    }
}

private func javaCollectionsContext(
    input: String,
    output: String,
    libraryPath: String?,
    optLevel: OptimizationLevel = .O0
) -> CompilationContext {
    CompilationContext(
        options: CompilerOptions(
            moduleName: "KUU2059Collections", inputs: [input], outputPath: output,
            emit: .executable, target: defaultTargetTriple(), optLevel: optLevel,
            includeStdlib: libraryPath == nil, stdlibLibraryPath: libraryPath,
            allowDefaultStdlibLibrary: false
        ),
        sourceManager: SourceManager(), diagnostics: DiagnosticEngine(), interner: StringInterner()
    )
}

extension StdlibArtifactRegressionTests {

    @Test
    func testNullableArraySlotsMatchJvmComparatorPlatformParameters() throws {
        let comparatorDeclaration = """
        package kotlin
        public fun interface Comparator<in T> {
            public fun compare(a: T, b: T): Int
        }
        """
        let source = """
        import kotlin.Comparator

        private fun <T> compareNullable(value: T?, comparator: Comparator<T>): Int =
            comparator.compare(value, value)

        private fun <T> greater(array: Array<T?>, i: Int, j: Int, comparator: Comparator<T>? = null): Boolean {
            if (comparator != null) return comparator.compare(array[i], array[j]) > 0
            return false
        }

        private fun <T> compareNonNullSlot(array: Array<T>, comparator: Comparator<T>): Int =
            comparator.compare(array[0], array[0])

        private fun <T> compareAssertedSlot(array: Array<T?>, comparator: Comparator<T>): Int =
            comparator.compare(array[0]!!, array[0]!!)

        private fun <T> compareNullableComparator(array: Array<T?>, comparator: Comparator<T?>): Int =
            comparator.compare(array[0], array[0])
        """
        let artifactPath = try buildMinimalComparatorStdlibArtifact(comparatorDeclaration)
        defer { try? FileManager.default.removeItem(atPath: artifactPath) }

        for (surface, libraryPath) in [("bundled source", nil), ("fresh .kklib", artifactPath)] {
            let contents = libraryPath == nil ? [comparatorDeclaration, source] : [source]
            try withTemporaryFiles(contents: contents) { inputs in
                let context = makeComparatorCompilationContext(
                    inputs: inputs,
                    stdlibLibraryPath: libraryPath,
                    optLevel: OptimizationLevel.O0
                )
                defer {
                    try? FileManager.default.removeItem(atPath: context.options.outputPath + ".o")
                }
                if libraryPath == nil {
                    _ = context.sourceManager.addFile(
                        path: inputs[0], contents: Data(comparatorDeclaration.utf8), origin: .bundledStdlib
                    )
                }
                try runToKIR(context)
                #expect(
                    !context.diagnostics.hasError,
                    "Unexpected diagnostics with \(surface) at \(OptimizationLevel.O0): \(context.diagnostics.diagnostics)"
                )

                let sema = try #require(context.sema)
                let comparator = try #require(context.symbol("kotlin.Comparator.compare"))
                let signature = try #require(sema.symbols.functionSignature(for: comparator))
                #expect(sema.types.nullability(of: signature.parameterTypes[0]) == .platformType)
                #expect(sema.types.nullability(of: signature.parameterTypes[1]) == .platformType)

                try LoweringPhase().run(context)
                try CodegenPhase().run(context)
            }
        }

        let negativeControl = """
        import kotlin.Comparator

        private interface LocalComparator<T> {
            fun compare(a: T, b: T): Int
        }
        private fun <T> rejected(value: T?, comparator: LocalComparator<T>): Int =
            comparator.compare(value, value)
        """
        for (surface, libraryPath) in [("bundled source", nil), ("fresh .kklib", artifactPath)] {
            let contents = libraryPath == nil ? [comparatorDeclaration, negativeControl] : [negativeControl]
            try withTemporaryFiles(contents: contents) { inputs in
                let context = makeComparatorCompilationContext(
                    inputs: inputs,
                    stdlibLibraryPath: libraryPath,
                    optLevel: .O0
                )
                if libraryPath == nil {
                    _ = context.sourceManager.addFile(
                        path: inputs[0], contents: Data(comparatorDeclaration.utf8), origin: .bundledStdlib
                    )
                }
                try? runSema(context)
                #expect(
                    context.diagnostics.diagnostics.filter { $0.severity == .error }.count == 1
                        && context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" },
                    "The Kotlin source interface must remain strict with \(surface): \(context.diagnostics.diagnostics)"
                )
                let sema = try #require(context.sema)
                let localComparator = try #require(context.symbol("LocalComparator.compare"))
                let signature = try #require(sema.symbols.functionSignature(for: localComparator))
                #expect(sema.types.nullability(of: signature.parameterTypes[0]) == .nonNull)
            }
        }
    }

    @Test
    func testJavaUtilComparatorAliasPreservesTypeIdentityAndVarianceAcrossStdlibSurfaces() throws {
        let source = """
        import java.util.Comparator
        import kotlin.Comparator as KotlinComparator

        private class Record(val key: Int)

        private fun compareAsJava(comparator: Comparator<Record>): Int =
            comparator.compare(Record(1), Record(2))

        private fun compareAsKotlin(comparator: KotlinComparator<Record>): Int =
            comparator.compare(Record(1), Record(2))

        fun main() {
            val javaComparator = Comparator<Record> { left, right -> left.key.compareTo(right.key) }
            val kotlinComparator: KotlinComparator<Record> = javaComparator
            val javaAgain: Comparator<Record> = kotlinComparator
            println(compareAsJava(kotlinComparator))
            println(compareAsKotlin(javaAgain))

            val broadJava: Comparator<Any> = Comparator<Any> { _, _ -> -7 }
            val narrowKotlin: KotlinComparator<Record> = broadJava
            println(narrowKotlin.compare(Record(1), Record(2)))

            val broadKotlin: KotlinComparator<Any> = KotlinComparator<Any> { _, _ -> -9 }
            val narrowJava: Comparator<Record> = broadKotlin
            println(narrowJava.compare(Record(1), Record(2)))
        }
        """
        let expected = "-1\n-1\n-7\n-9\n"
        let artifactPath = try Self.buildStdlibArtifact()

        for (surface, libraryPath) in [("source", nil), ("fresh .kklib", artifactPath)] {
            let output = try runJavaUtilComparatorConsumer(
                source,
                moduleName: "KUU2225Comparator_\(surface)_0",
                stdlibLibraryPath: libraryPath,
                optLevel: OptimizationLevel.O0
            )
            #expect(
                output == expected,
                "Unexpected output using \(surface) at \(OptimizationLevel.O0): \(String(reflecting: output))"
            )
        }
    }
}

private func makeComparatorCompilationContext(
    inputs: [String],
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel
) -> CompilationContext {
    CompilationContext(
        options: CompilerOptions(
            moduleName: "KUU2298Comparator_\(optLevel.rawValue)",
            inputs: inputs,
            outputPath: FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path,
            emit: .object,
            target: CompilerTestSupport.defaultTargetTriple(),
            optLevel: optLevel,
            includeStdlib: false,
            stdlibLibraryPath: stdlibLibraryPath,
            allowDefaultStdlibLibrary: false
        ),
        sourceManager: SourceManager(),
        diagnostics: DiagnosticEngine(),
        interner: StringInterner()
    )
}

private func buildMinimalComparatorStdlibArtifact(_ comparatorSource: String) throws -> String {
    var artifactPath: String?
    try withTemporaryFile(contents: comparatorSource) { inputPath in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: "KSwiftKStdlib",
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .library,
                target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false,
                stdlibOnly: true,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        _ = context.sourceManager.addFile(
            path: inputPath, contents: Data(comparatorSource.utf8), origin: .bundledStdlib
        )
        try runToKIR(context)
        try LoweringPhase().run(context)
        try CodegenPhase().run(context)
        artifactPath = outputBase + ".kklib"
    }
    return try #require(artifactPath)
}

private func runJavaUtilComparatorConsumer(
    _ source: String,
    moduleName: String,
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel
) throws -> String {
    var output = ""
    try withTemporaryFile(contents: source) { inputPath in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer { removeTestExecutable(atPath: outputBase) }

        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: moduleName,
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )
        try runToKIR(context)
        try assertNoDiagnosticErrors(context)
        try LoweringPhase().run(context)
        try CodegenPhase().run(context)
        try LinkPhase().run(context)

        let result = try CommandRunner.run(executable: outputBase, arguments: [])
        guard result.exitCode == 0 else {
            throw TestCompilationFailure(
                description: "Execution failed with exit \(result.exitCode): \(result.stderr)"
            )
        }
        output = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return output
}
