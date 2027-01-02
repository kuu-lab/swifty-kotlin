#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func bundledContractMarkersRequireTheirIndependentOptIns() {
        let source = """
        import kotlin.contracts.ExperimentalContracts
        import kotlin.contracts.ExperimentalExtendedContracts

        @ExperimentalContracts fun one() = 1
        @ExperimentalExtendedContracts fun two() = 2

        @OptIn(ExperimentalContracts::class)
        fun partiallyOptedIn() = one() + two()

        fun noOptIn() = one()
        """
        let path = "MarkerNegative.kt"
        let options = CompilerOptions(
            moduleName: "ContractMarkerDiagnostics", inputs: [path], outputPath: "/dev/null",
            emit: .jvmClass, target: .hostDefault(), includeStdlib: false
        )
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        let errors = frontend.diagnostics.filter { $0.severity == .error }
        #expect(errors.count == 2)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" })
        #expect(errors.contains { $0.message.contains("'kotlin.contracts.ExperimentalContracts'") })
        #expect(errors.contains { $0.message.contains("'kotlin.contracts.ExperimentalExtendedContracts'") })
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func bundledUuidMarkerRetainsItsOptInContract(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        let classpath = runtime.components(separatedBy: ":")
        let declarations = """
            import kotlin.uuid.ExperimentalUuidApi

            @ExperimentalUuidApi fun marked(): Int = 7
            """
        try withWorkspace { root in
            let (status, diagnostics) = try compile(declarations + "\nfun main() { println(marked()) }",
                                                   root: root, mode: mode, classpath: classpath)
            #expect(status != 0)
            let errors = diagnostics.filter { $0.severity == .error }
            #expect(errors.count == 1)
            #expect(errors.first?.code == "KSWIFTK-SEMA-OPT-IN")
            #expect(errors.first?.message.contains("'kotlin.uuid.ExperimentalUuidApi'") == true)
        }
        try withWorkspace { root in
            let source = declarations + """

                @OptIn(ExperimentalUuidApi::class)
                fun main() { println(marked()); println(local.ordinary()) }
                """
            let (status, diagnostics) = try compile(source, root: root, mode: mode, classpath: classpath,
                                                     additionalSources: [("Local.kt", """
                package local
                annotation class ExperimentalUuidApi
                @ExperimentalUuidApi fun ordinary(): Int = 8
                """)])
            try #require(status == 0, "\(diagnostics)")
            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let result = try java(["-cp", output.path + ":" + runtime, "HelloKt"])
            #expect(result.stdout == "7\n8\n")
            #expect(result.stderr.isEmpty)
            let marker = try javap(["-v", "-classpath", output.path, "HelloKt"])
            #expect(marker.stdout.contains("Lkotlin/uuid/ExperimentalUuidApi;"))
            #expect(marker.stdout.contains("RuntimeInvisibleAnnotations:"))
            if mode == .jvmJar {
                let archive = try ZipArchive(data: Data(contentsOf: output))
                #expect(!archive.entries.contains { $0.name == "kotlin/uuid/ExperimentalUuidApi.class" })
            } else {
                #expect(!FileManager.default.fileExists(atPath: output.appendingPathComponent("kotlin/uuid/ExperimentalUuidApi.class").path))
            }
        }
    }

    @Test
    func mapNullAwareLookupKeepsOptInAndInlineContracts() {
        let scenarios: [(source: String, code: String, count: Int)] = [
            ("""
            fun main() {
                val values = mutableMapOf<String, Int?>()
                values.getOrElseIfNull("x") { 1 }
                values.getOrElseIfMissing("x") { 2 }
                values.getOrPutIfNull("x") { 3 }
                values.getOrPutIfMissing("x") { 4 }
            }
            """, "KSWIFTK-SEMA-OPT-IN", 4),
            ("""
            @file:OptIn(ExperimentalStdlibApi::class)
            fun badNull(values: MutableMap<String, Int?>): Int {
                values.getOrPutIfNull("x") { return 1 }
                return 2
            }
            fun badMissing(values: MutableMap<String, Int?>): Int {
                values.getOrPutIfMissing("x") { return 3 }
                return 4
            }
            """, "KSWIFTK-SEMA-0042", 2),
            ("""
            @file:OptIn(ExperimentalStdlibApi::class)
            fun bad(values: Map<String, Int?>): Int {
                val assigned: Int
                values.getOrElseIfMissing("x") { assigned = 1; 2 }
                return assigned
            }
            """, "KSWIFTK-SEMA-0031", 1)
        ]
        for (index, scenario) in scenarios.enumerated() {
            let path = "MapNullAwareDiagnostic\(index).kt"
            let options = CompilerOptions(
                moduleName: "MapNullAwareDiagnostics", inputs: [path], outputPath: "/dev/null",
                emit: .jvmClass, target: .hostDefault(), includeStdlib: false
            )
            let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(scenario.source.utf8)])
            let errors = frontend.diagnostics.filter { $0.severity == .error }
            #expect(errors.count == scenario.count)
            #expect(errors.allSatisfy { $0.code == scenario.code })
        }
    }


    @Test
    func fileOptInIsLimitedToItsFileAndMarkers() throws {
        try withWorkspace { root in
            let (exitCode, diagnostics) = try compile("""
            @file:OptIn(ExampleExperimental::class)
            @RequiresOptIn annotation class ExampleExperimental
            @RequiresOptIn annotation class OtherExperimental
            @ExampleExperimental fun checked(): Int = 42
            @OtherExperimental fun other(): Int = 7
            fun acceptedInThisFile(): Int = checked()
            fun requiresAnotherMarker(): Int = other()
            """, root: root, mode: .jvmClass, additionalSources: [
                ("Unopted.kt", """
                fun requiresOptIn(): Int = checked()
                fun acceptedOutside(): Int = acceptedInThisFile()
                """)
            ])

            #expect(exitCode != 0)
            assertExpectedDiagnostics([
                .error("KSWIFTK-SEMA-OPT-IN", containing: "'ExampleExperimental'"),
                .error("KSWIFTK-SEMA-OPT-IN", containing: "'OtherExperimental'"),
            ], in: diagnostics)

            let files = Set(diagnostics.filter {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-OPT-IN"
            }.compactMap { $0.primaryRange?.start.file })
            #expect(files.count == 2)
        }
    }

    @Test
    func declarationOptInStillEnablesExperimentalCalls() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            try runM4("""
            @RequiresOptIn(message = "Experimental example", level = RequiresOptIn.Level.ERROR)
            annotation class ExampleExperimental
            @ExampleExperimental fun checked(): Int = 42

            @OptIn(ExampleExperimental::class)
            fun fromFunction(): Int = checked()

            @OptIn(ExampleExperimental::class)
            class Caller {
                fun fromClass(): Int = checked()
            }

            fun main() {
                println(fromFunction())
                println(Caller().fromClass())
            }
            """, expected: "42\n42\n", mode: .jvmClass, root: root)

            let output = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            let marker = try javap(["-v", "-classpath", output.path, "ExampleExperimental"])
            try #require(marker.exitCode == 0, "\(marker.stderr)")
            let binaryAnnotations = try #require(marker.stdout.range(of: "RuntimeInvisibleAnnotations:"))
            #expect(marker.stdout[binaryAnnotations.upperBound...].contains("kotlin.RequiresOptIn("))
            #expect(marker.stdout[binaryAnnotations.upperBound...].contains(#"message="Experimental example""#))
        }
    }

    @Test
    func optInRejectsBackingFieldTarget() throws {
        try withWorkspace { root in
            let (exitCode, diagnostics) = try compile("""
            @RequiresOptIn annotation class ExampleExperimental
            @field:OptIn(ExampleExperimental::class)
            val invalid = 42
            """, root: root, mode: .jvmClass)

            #expect(exitCode != 0)
            assertExpectedDiagnostics([
                .error("KSWIFTK-SEMA-ANNOTATION-TARGET", containing: "Annotation 'OptIn' is not applicable to a backing field.")
            ], in: diagnostics)
        }
    }
}

extension JVMBackendTests {
    @Test
    func ownedStdlibExportsExperimentalContextParametersMarker() throws {
        let library = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            let inspection = try javap(["-v", "-classpath", library.path, "kotlin.ExperimentalContextParameters"])
            try #require(inspection.exitCode == 0, "\(inspection.stderr)")
            let binary = try #require(inspection.stdout.range(of: "RuntimeInvisibleAnnotations:"))
            let invisible = inspection.stdout[binary.upperBound...]
            #expect(invisible.contains("kotlin.RequiresOptIn("))
            #expect(invisible.contains("KEEP-367"))
            #expect(invisible.contains("level=Lkotlin/RequiresOptIn$Level;.ERROR"))
            #expect(invisible.contains("kotlin.SinceKotlin("))
            #expect(invisible.contains(#"version="2.2""#))
            #expect(inspection.stdout.contains("value=Ljava/lang/annotation/RetentionPolicy;.CLASS"))
            #expect(inspection.stdout.contains("kotlin.annotation.MustBeDocumented"))
            #expect(inspection.stdout.contains("java.lang.annotation.Documented"))
            let declaration = """
            @ExperimentalContextParameters
            fun contextExperiment() = 42
            """
            let accepted = """
            @OptIn(ExperimentalContextParameters::class)
            fun main() { println(contextExperiment()) }
            """
            let rejected = """
            fun missingOptIn() = contextExperiment()
            """
            for (file, source) in [("Marker.kt", declaration), ("Accepted.kt", accepted), ("Rejected.kt", rejected)] {
                try source.write(to: root.appendingPathComponent(file), atomically: true, encoding: .utf8)
            }
            // Compare the marker's real use-site opt-in contract against pinned Kotlin.
            for (name, runtime) in [("official", official), ("owned", library.path)] {
                let acceptedJar = name + "-accepted.jar"
                let positive = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", runtime,
                    "Marker.kt", "Accepted.kt", "-d", acceptedJar], root: root)
                try #require(positive.exitCode == 0, "\(positive.stderr)")
                let execution = try java(["-Xverify:all", "-cp", root.appendingPathComponent(acceptedJar).path + ":" + runtime, "AcceptedKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "42\n")
                #expect(execution.stderr.isEmpty)
                let negative = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", runtime,
                    "Marker.kt", "Rejected.kt", "-d", name + "-rejected.jar"], root: root)
                #expect(negative.exitCode != 0)
                #expect(negative.stderr.contains("KEEP-367"))
            }
            for explicitImport in [false, true] {
                let prefix = explicitImport ? "import kotlin.ExperimentalContextParameters\n" : ""
                let candidate = try compile(prefix + declaration, root: root, mode: .jvmClass, inputName: "Marker.kt",
                    classpath: [library.path], additionalSources: [("Accepted.kt", prefix + accepted)])
                try #require(candidate.0 == 0, "\(candidate.1.map(\.message))")
                let classes = root.appendingPathComponent("classes")
                #expect(!FileManager.default.fileExists(atPath: classes.appendingPathComponent("kotlin/ExperimentalContextParameters.class").path))
                let execution = try java(["-Xverify:all", "-cp", classes.path + ":" + library.path, "AcceptedKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "42\n")
                #expect(execution.stderr.isEmpty)
            }
            let candidateNegative = try compile(declaration, root: root, mode: .jvmClass, inputName: "Marker.kt",
                classpath: [library.path], additionalSources: [("Rejected.kt", rejected)])
            #expect(candidateNegative.0 != 0)
            #expect(candidateNegative.1.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("ExperimentalContextParameters") })
        }
    }

    @Test
    func ownedStdlibExportsPublicOptInAnnotationForJavaAndKotlinConsumers() throws {
        let library = try ownStdlibLibrary()
        let official = try m11Runtime()
        try withWorkspace { root in
            // This is a public annotation ABI contract, not a callee-name pin.
            try """
            import java.util.Arrays;
            import java.util.stream.Collectors;
            public class OptInConsumer {
                public static void main(String[] args) throws Exception {
                    Class<?> marker = kotlin.OptIn.class;
                    System.out.println(marker.isAnnotation());
                    System.out.println(marker.getDeclaredMethod("markerClass").getGenericReturnType().getTypeName());
                    System.out.println(marker.getDeclaredMethods().length);
                    System.out.println(marker.getAnnotation(java.lang.annotation.Retention.class).value());
                    System.out.println(Arrays.stream(marker.getAnnotation(java.lang.annotation.Target.class).value()).map(Enum::name).sorted().collect(Collectors.joining(",")));
                    System.out.println(marker.getAnnotation(kotlin.annotation.Retention.class).value());
                    System.out.println(Arrays.stream(marker.getAnnotation(kotlin.annotation.Target.class).allowedTargets()).map(Enum::name).sorted().collect(Collectors.joining(",")));
                }
            }
            """.write(to: root.appendingPathComponent("OptInConsumer.java"), atomically: true, encoding: .utf8)
            let javaCompile = try jvmTool("javac", ["--release", "8", "-cp", library.path, "OptInConsumer.java"], root: root)
            try #require(javaCompile.exitCode == 0, "\(javaCompile.stderr)")
            let reference = try java(["-cp", root.path + ":" + official, "OptInConsumer"])
            let owned = try java(["-cp", root.path + ":" + library.path, "OptInConsumer"])
            #expect(reference.exitCode == 0, "\(reference.stderr)")
            #expect(owned.exitCode == 0, "\(owned.stderr)")
            #expect(reference.stderr.isEmpty)
            #expect(owned.stderr.isEmpty)
            #expect(owned.stdout == reference.stdout)
            #expect(owned.stdout == """
            true
            java.lang.Class<? extends java.lang.annotation.Annotation>[]
            1
            SOURCE
            CONSTRUCTOR,LOCAL_VARIABLE,METHOD,PARAMETER,TYPE
            SOURCE
            CLASS,CONSTRUCTOR,EXPRESSION,FILE,FUNCTION,LOCAL_VARIABLE,PROPERTY,PROPERTY_GETTER,PROPERTY_SETTER,TYPEALIAS,VALUE_PARAMETER

            """)

            let annotation = try javap(["-v", "-classpath", library.path, "kotlin.OptIn"])
            try #require(annotation.exitCode == 0, "\(annotation.stderr)")
            #expect(annotation.stdout.contains("kotlin.SinceKotlin("))
            #expect(annotation.stdout.contains(#"version="1.3""#))

            let fileSource = """
            @file:OptIn(MarkerOne::class, MarkerTwo::class)
            @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
            @Retention(AnnotationRetention.BINARY)
            annotation class MarkerOne
            @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
            @Retention(AnnotationRetention.BINARY)
            annotation class MarkerTwo
            @MarkerOne @MarkerTwo fun experimentalBoth() = 42
            fun fromFile() = experimentalBoth()
            """
            let declarationSource = """
            @OptIn(MarkerOne::class, MarkerTwo::class)
            fun fromPositional() = experimentalBoth()
            @OptIn(markerClass = [MarkerOne::class, MarkerTwo::class])
            fun fromNamed() = experimentalBoth()
            fun main() { println(fromFile()); println(fromPositional()); println(fromNamed()) }
            """
            try fileSource.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            try declarationSource.write(to: root.appendingPathComponent("Declaration.kt"), atomically: true, encoding: .utf8)
            let candidate = try compile(fileSource, root: root, mode: .jvmClass, inputName: "Consumer.kt", classpath: [library.path], additionalSources: [("Declaration.kt", declarationSource)])
            try #require(candidate.0 == 0, "\(candidate.1.map(\.message))")
            let stock = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Consumer.kt", "Declaration.kt", "-d", "stock.jar"], root: root)
            try #require(stock.exitCode == 0, "\(stock.stderr)")
            let classes = root.appendingPathComponent("classes")
            #expect(!FileManager.default.fileExists(atPath: classes.appendingPathComponent("kotlin/OptIn.class").path))
            for artifact in [classes.path, root.appendingPathComponent("stock.jar").path] {
                let execution = try java(["-cp", artifact + ":" + library.path, "DeclarationKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "42\n42\n42\n")
                #expect(execution.stderr.isEmpty)
                for facade in ["ConsumerKt", "DeclarationKt"] {
                    let inspection = try javap(["-v", "-classpath", artifact, facade])
                    try #require(inspection.exitCode == 0, "\(inspection.stderr)")
                    #expect(!inspection.stdout.contains("kotlin.OptIn("))
                }
            }

            let rejectedSource = """
            @OptIn(MarkerOne::class)
            fun missingSecond() = experimentalBoth()
            """
            try rejectedSource.write(to: root.appendingPathComponent("Rejected.kt"), atomically: true, encoding: .utf8)
            let rejectedCandidate = try compile(fileSource, root: root, mode: .jvmClass, inputName: "Consumer.kt", classpath: [library.path], additionalSources: [("Rejected.kt", rejectedSource)])
            #expect(rejectedCandidate.0 != 0)
            #expect(rejectedCandidate.1.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("MarkerTwo") })
            let rejectedStock = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-cp", library.path, "Consumer.kt", "Rejected.kt", "-d", "rejected-stock.jar"], root: root)
            #expect(rejectedStock.exitCode != 0)
            #expect(rejectedStock.stderr.contains("MarkerTwo"))
        }
    }
}

#endif
