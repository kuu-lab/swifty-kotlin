#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func nestedMetadataKeepsDirectOwnerAndExcludesAnonymousLocalsAndEnumBodies() throws {
        let source = """
        package fixture
        interface Task { fun run(): Int }
        class Outer {
            class Zebra
            inner class Inner
            class Alpha { class Deep }
            object Obj
            companion object { class Inside }
            fun work(): Int {
                class Local
                Local()
                val x = object : Task { override fun run(): Int = 7 }
                return x.run()
            }
        }
        enum class Choice {
            A { override fun value(): Int = 1 }, B;
            open fun value(): Int = 2
            class Nested
        }
        class Unrelated
        fun main() {
            println(Outer().work())
            println(Choice.A.value())
        }
        """
        let path = "/virtual/Nested.kt"
        let options = CompilerOptions(
            moduleName: "Nested", inputs: [path], outputPath: "/virtual/classes",
            emit: .jvmClass, target: .hostDefault(), includeStdlib: false)
        let frontend = CompilerDriver().runFrontend(options: options, inMemorySources: [path: Data(source.utf8)])
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
        let program = try #require(frontend.context.jvmProgram)
        func nested(_ owner: String) throws -> [String] {
            try #require(program.classes.first { $0.name == "fixture/" + owner }).nestedNames
        }
        #expect(try nested("Outer") == ["Alpha", "Companion", "Inner", "Obj", "Zebra"])
        #expect(try nested("Outer$Alpha") == ["Deep"])
        #expect(try nested("Outer$Companion") == ["Inside"])
        #expect(try nested("Choice") == ["Nested"])
        #expect(try nested("Choice$A").isEmpty)
        #expect(try nested("Unrelated").isEmpty)
        for mode in [EmitMode.jvmClass, .jvmJar] {
            try assertJVMOutput(source, expected: "7\n1\n", mode: mode,
                                classpath: try m11Runtime().components(separatedBy: ":"),
                                mainClass: "fixture.HelloKt")
        }
    }

    @Test
    func sourceFileAttributesFollowSourcePlansAcrossFilesAndGeneratedClasses() throws {
        try withWorkspace { root in
            let first = """
            package fixture
            interface Value { fun value(): Int = 7 }
            class Outer { class Nested : Value }
            fun make(): Value = object : Value { override fun value(): Int = 9 }
            class A0 { fun value(): Int = 0 }
            """
            let second = """
            package fixture
            class B95 { fun value(): Int = 195 }
            """
            let source = """
            package fixture
            fun main() {
                println(A0().value())
                println(B95().value())
                println(Outer.Nested().value())
                println(make().value())
            }
            """
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let compiled = try compile(
                    source, root: root, mode: mode, inputName: "Hello.kt",
                    additionalSources: [("First.kt", first), ("Second.kt", second)]
                )
                try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-cp", artifact + ":" + runtime, "fixture.HelloKt"])
                #expect(execution.exitCode == 0, "\(execution.stderr)")
                #expect(execution.stdout == "0\n195\n7\n9\n")
                for (className, file) in [
                    ("A0", "First.kt"), ("B95", "Second.kt"), ("Outer", "First.kt"),
                    ("Outer$Nested", "First.kt"), ("Value", "First.kt"), ("Value$DefaultImpls", "First.kt"),
                    ("FirstKt$make$1", "First.kt"), ("HelloKt", "Hello.kt"), ("FirstKt", "First.kt"), ("SecondKt", "Second.kt"),
                ] {
                    let info = try jvmTool("javap", ["-v", "-classpath", artifact, "fixture." + className], root: root)
                    #expect(info.exitCode == 0, "\(info.stderr)")
                    #expect(info.stdout.split(separator: "\n").contains("SourceFile: \"\(file)\""))
                }
            }
        }
    }

    func innerClassesSection(of className: String, root: URL, mode: EmitMode) throws -> String {
        let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
        let result = try jvmTool("javap", ["-v", "-classpath", artifact.path, className], root: root)
        #expect(result.exitCode == 0, "\(result.stderr)")
        let lines = result.stdout.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard let header = lines.firstIndex(of: "InnerClasses:") else { return "" }
        return lines.dropFirst(header + 1).prefix { $0.hasPrefix(" ") }.joined(separator: "\n")
    }

    @Test
    func innerClassesMetadataIsScopedAndKeepsReflectionRelationships() throws {
        let mode: EmitMode = .jvmClass
        try withWorkspace { root in
            let source = """
            package metadata
            class Container {
                class Nested
                inner class Inner
                inner class Parent { inner class Deep }
            }
            class DescriptorDecoy(val value: Container.Nested?)
            class DeepDescriptorDecoy(val value: Container.Parent.Deep?)
            class SignatureDecoy<T : Container.Nested>
            class GenericOuter<T> { inner class Inner<U> }
            class GenericSignatureDecoy<T : GenericOuter<String>.Inner<Int>>
            class Unrelated
            interface Action { fun run() }
            fun anonymous() = object : Action { override fun run() {} }
            fun main() {
                val nested = Container.Nested()
                val inner = Container().Inner()
                val parent = Container().Parent()
                val deep = parent.Deep()
                DescriptorDecoy(nested)
                DeepDescriptorDecoy(deep)
                val generic: SignatureDecoy<Container.Nested> = SignatureDecoy()
                anonymous().run()
                println("ok")
            }
            """
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let container = try innerClassesSection(of: "metadata.Container", root: root, mode: .jvmClass)
            #expect(container.contains("metadata/Container$Nested"))
            #expect(container.contains("metadata/Container$Inner"))
            #expect(container.contains("metadata/Container$Parent"))
            #expect(!container.contains("metadata/Container$Parent$Deep"))

            let descriptorDecoy = try innerClassesSection(of: "metadata.DescriptorDecoy", root: root, mode: .jvmClass)
            #expect(descriptorDecoy.contains("metadata/Container$Nested"))
            #expect(!descriptorDecoy.contains("metadata/Container$Inner"))
            #expect(!descriptorDecoy.contains("metadata/Container$Parent"))

            let deepDescriptorDecoy = try innerClassesSection(of: "metadata.DeepDescriptorDecoy", root: root, mode: .jvmClass)
            #expect(deepDescriptorDecoy.contains("metadata/Container$Parent$Deep"))
            #expect(deepDescriptorDecoy.contains("metadata/Container$Parent"))
            #expect(!deepDescriptorDecoy.contains("metadata/Container$Nested"))

            let signatureDecoy = try innerClassesSection(of: "metadata.SignatureDecoy", root: root, mode: .jvmClass)
            #expect(signatureDecoy.contains("metadata/Container$Nested"))
            let genericSignatureDecoy = try innerClassesSection(of: "metadata.GenericSignatureDecoy", root: root, mode: .jvmClass)
            #expect(genericSignatureDecoy.contains("metadata/GenericOuter$Inner"))
            #expect(genericSignatureDecoy.contains("metadata/GenericOuter"))
            #expect(!genericSignatureDecoy.contains("metadata/Container$"))
            #expect(try innerClassesSection(of: "metadata.Unrelated", root: root, mode: .jvmClass).isEmpty)

            let facade = try innerClassesSection(of: "metadata.HelloKt", root: root, mode: .jvmClass)
            #expect(facade.contains("metadata/Container$Nested"))
            #expect(facade.contains("metadata/Container$Inner"))
            #expect(facade.contains("metadata/Container$Parent$Deep"))
            #expect(facade.contains("class metadata/HelloKt$anonymous$1"))

            try """
            import java.util.Arrays;
            import java.util.stream.Collectors;
            import metadata.Container;
            import metadata.DescriptorDecoy;
            import metadata.Unrelated;
            public class MetadataConsumer {
                public static void main(String[] args) {
                    String names = Arrays.stream(Container.class.getDeclaredClasses())
                        .map(Class::getSimpleName).sorted().collect(Collectors.joining(","));
                    System.out.println(names);
                    System.out.println(Container.Inner.class.getDeclaringClass() == Container.class);
                    System.out.println(Container.Parent.Deep.class.getDeclaringClass() == Container.Parent.class);
                    System.out.println(DescriptorDecoy.class.getDeclaredClasses().length);
                    System.out.println(Unrelated.class.getDeclaredClasses().length);
                }
            }
            """.write(to: root.appendingPathComponent("MetadataConsumer.java"), atomically: true, encoding: .utf8)

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes")
            _ = try jvmTool("javac", ["-classpath", artifact.path, "-d", root.path, "MetadataConsumer.java"], root: root)
            let classpath = root.path + ":" + artifact.path
            let consumer = try java(["-classpath", classpath, "MetadataConsumer"])
            #expect(consumer.stdout == "Inner,Nested,Parent\ntrue\ntrue\n0\n0\n")
            #expect(consumer.stderr.isEmpty)
            let execution = try java(["-classpath", classpath, "metadata.HelloKt"])
            #expect(execution.stdout == "ok\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func packageQualifiedInnerConstructorKeepsOuterReceiver() throws {
        let provider = """
        package fixture
        class Outer(val tag: String) {
            inner class Inner(val x: Int) {
                fun outerTag(): String = this@Outer.tag
            }
        }
        """
        let source = """
        fun main() {
            val inner = fixture.Outer("ok").Inner(3)
            println(inner.x)
            println(inner.outerTag())
        }
        """
        try assertJVMOutput(source, expected: "3\nok\n", mode: .jvmClass, additionalSources: [("Provider.kt", provider)])
    }
}

extension JVMBackendTests {
    private func genericNestedLibrarySource() -> String {
        """
        package external
        class GenericOuter<T>(val value: T) {
            inner class Inner<U>(val other: U)
            class Static<W>(val value: W)
            private class Hidden
        }
        """
    }

    private func ownerSignaturesSource() -> String {
        """
        package api
        import external.GenericOuter
        interface ExternalOwnerSignatures {
            fun inner(): GenericOuter<String>.Inner<Int>
            fun nested(): GenericOuter.Static<String>
        }
        """
    }

    private func writeJavaNestedClassFixtures(to root: URL) throws {
        let source = root.appendingPathComponent("external/MetadataOuter.java")
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
        package external;
        public class MetadataOuter {
            public static class Visible {}
            protected static class Protected {}
            private static class Hidden {}
            public Object create() {
                class Local {}
                return new Object() {};
            }
        }
        """.write(to: source, atomically: true, encoding: .utf8)
        _ = try jvmTool("javac", ["--release", "21", "-d", "library-classes", "external/MetadataOuter.java"], root: root)
    }

    private func compileJavaNestedConsumer(artifact: URL, dependency: URL?, output: URL, root: URL) throws -> CommandResult {
        let source = root.appendingPathComponent("ExternalConsumer.java")
        try """
        import api.ExternalOwnerSignatures;
        import external.GenericOuter;

        public class ExternalConsumer {
            static GenericOuter.Inner inner(ExternalOwnerSignatures value) { return value.inner(); }
            static GenericOuter.Static<String> nested(ExternalOwnerSignatures value) { return value.nested(); }
            public static void main(String[] args) throws Exception {
                System.out.println(ExternalOwnerSignatures.class.getMethod("inner").getGenericReturnType().getTypeName());
                System.out.println(ExternalOwnerSignatures.class.getMethod("nested").getGenericReturnType().getTypeName());
            }
        }
        """.write(to: source, atomically: true, encoding: .utf8)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let classpath = ([artifact] + (dependency.map { [$0] } ?? [])).map(\.path).joined(separator: ":")
        return try jvmTool("javac", ["--release", "21", "-classpath", classpath, "-d", output.path, source.path], root: root)
    }

    private func assertJavaNestedConsumerLoads(artifact: URL, dependency: URL?, javaOutput: URL) throws {
        let classpath = ([javaOutput, artifact] + (dependency.map { [$0] } ?? [])).map(\.path).joined(separator: ":")
        let execution = try java(["-cp", classpath, "ExternalConsumer"])
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        let lines = execution.stdout.split(separator: "\n").map(String.init)
        #expect(lines.count == 2, "\(execution.stdout)")
        #expect(lines.first?.contains("external.GenericOuter") == true && lines.first?.contains("Inner") == true)
        #expect(lines.last?.contains("external.GenericOuter") == true && lines.last?.contains("Static") == true)
    }

    private func nestedOrderLibrary(root: URL, nestedName: String) throws -> URL {
        let source = root.appendingPathComponent("\(nestedName).kt")
        try "package external\nclass OrderedOuter { class \(nestedName) }\n"
            .write(to: source, atomically: true, encoding: .utf8)
        let classes = root.appendingPathComponent("\(nestedName)-classes", isDirectory: true)
        try FileManager.default.createDirectory(at: classes, withIntermediateDirectories: true)
        _ = try jvmTool("kotlinc", [source.path, "-d", classes.path], root: root)
        let jar = root.appendingPathComponent("\(nestedName).jar")
        _ = try jvmTool("jar", ["cf", jar.path, "-C", classes.path, "."], root: root)
        return jar
    }

    @Test
    func resolvesGenericNestedTypesFromSourceClassDirectoryAndJar() throws {
        try withWorkspace { root in
            let librarySource = genericNestedLibrarySource()
            let apiSource = ownerSignaturesSource()
            let sourceRoute = try m22Build(
                root: root,
                sources: [("source/GenericOuter.kt", librarySource), ("source/ExternalOwnerSignatures.kt", apiSource)],
                name: "source-api.jar"
            )
            try #require(sourceRoute.1 == 0, "\(sourceRoute.2.map(\.message))")

            try librarySource.write(to: root.appendingPathComponent("GenericOuter.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["GenericOuter.kt", "-d", "library-classes"], root: root)
            try writeJavaNestedClassFixtures(to: root)
            _ = try jvmTool("jar", ["cf", "library.jar", "-C", "library-classes", "."], root: root)
            let classDirectory = root.appendingPathComponent("library-classes", isDirectory: true)
            let libraryJar = root.appendingPathComponent("library.jar")

            let index = try JVMClasspathIndex.load([classDirectory.path])
            #expect(index.classes["external/GenericOuter"]?.classTypeParameterNames == ["T"])
            #expect(index.classes["external/GenericOuter$Inner"]?.classTypeParameterNames == ["U"])
            #expect(index.classes["external/GenericOuter$Static"]?.classTypeParameterNames == ["W"])
            #expect(index.classes["external/GenericOuter$Hidden"] == nil)
            #expect(index.classes["external/MetadataOuter$Visible"] != nil)
            #expect(index.classes["external/MetadataOuter$Protected"] != nil)
            #expect(index.classes["external/MetadataOuter$Hidden"] == nil)
            let metadataNested = Set(index.classes.keys.filter { $0.hasPrefix("external/MetadataOuter$") })
            #expect(metadataNested == ["external/MetadataOuter$Visible", "external/MetadataOuter$Protected"])

            try apiSource.write(to: root.appendingPathComponent("consumer.kt"), atomically: true, encoding: .utf8)
            let reference = try jvmTool("kotlinc", ["consumer.kt", "-classpath", libraryJar.path, "-d", "reference-api.jar"], root: root)
            #expect(reference.exitCode == 0, "\(reference.stderr)")

            let sourceJavaOutput = root.appendingPathComponent("source-java", isDirectory: true)
            let sourceJava = try compileJavaNestedConsumer(artifact: sourceRoute.0, dependency: nil, output: sourceJavaOutput, root: root)
            #expect(sourceJava.exitCode == 0, "\(sourceJava.stderr)")
            try assertJavaNestedConsumerLoads(artifact: sourceRoute.0, dependency: nil, javaOutput: sourceJavaOutput)

            let classRoot = root.appendingPathComponent("class-route", isDirectory: true)
            try FileManager.default.createDirectory(at: classRoot, withIntermediateDirectories: true)
            let classResult = try compile(apiSource, root: classRoot, mode: .jvmClass, classpath: [classDirectory.path])
            try #require(classResult.0 == 0, "\(classResult.1.map(\.message))")
            let classArtifact = classRoot.appendingPathComponent("classes", isDirectory: true)
            let classJavaOutput = root.appendingPathComponent("class-java", isDirectory: true)
            let classJava = try compileJavaNestedConsumer(artifact: classArtifact, dependency: classDirectory, output: classJavaOutput, root: root)
            #expect(classJava.exitCode == 0, "\(classJava.stderr)")
            try assertJavaNestedConsumerLoads(artifact: classArtifact, dependency: classDirectory, javaOutput: classJavaOutput)

            let jarRoot = root.appendingPathComponent("jar-route", isDirectory: true)
            try FileManager.default.createDirectory(at: jarRoot, withIntermediateDirectories: true)
            let jarResult = try compile(apiSource, root: jarRoot, mode: .jvmJar, classpath: [libraryJar.path])
            try #require(jarResult.0 == 0, "\(jarResult.1.map(\.message))")
            let jarArtifact = jarRoot.appendingPathComponent("hello.jar")
            let jarJavaOutput = root.appendingPathComponent("jar-java", isDirectory: true)
            let jarJava = try compileJavaNestedConsumer(artifact: jarArtifact, dependency: libraryJar, output: jarJavaOutput, root: root)
            #expect(jarJava.exitCode == 0, "\(jarJava.stderr)")
            try assertJavaNestedConsumerLoads(artifact: jarArtifact, dependency: libraryJar, javaOutput: jarJavaOutput)
        }
    }

    @Test
    func missingAndInaccessibleImportedNestedTypesRemainUnresolved() throws {
        try withWorkspace { root in
            try genericNestedLibrarySource().write(to: root.appendingPathComponent("GenericOuter.kt"), atomically: true, encoding: .utf8)
            _ = try jvmTool("kotlinc", ["GenericOuter.kt", "-d", "library.jar"], root: root)
            let source = """
            import external.GenericOuter
            interface InvalidNestedTypes {
                fun missing(): GenericOuter.Missing
                fun hidden(): GenericOuter.Hidden
            }
            """
            let result = try compile(source, root: root, mode: .jvmJar, classpath: [root.appendingPathComponent("library.jar").path])
            #expect(result.0 != 0)
            #expect(result.1.filter { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0025" }.count >= 2, "\(result.1.map(\.message))")
        }
    }

    @Test
    func nestedClassMetadataFollowsClasspathEntryOrder() throws {
        try withWorkspace { root in
            let first = try nestedOrderLibrary(root: root, nestedName: "First")
            let second = try nestedOrderLibrary(root: root, nestedName: "Second")
            let firstWins = try JVMClasspathIndex.load([first.path, second.path])
            #expect(firstWins.classes["external/OrderedOuter$First"] != nil)
            #expect(firstWins.classes["external/OrderedOuter$Second"] == nil)
            let secondWins = try JVMClasspathIndex.load([second.path, first.path])
            #expect(secondWins.classes["external/OrderedOuter$Second"] != nil)
            #expect(secondWins.classes["external/OrderedOuter$First"] == nil)
        }
    }
}
#endif
