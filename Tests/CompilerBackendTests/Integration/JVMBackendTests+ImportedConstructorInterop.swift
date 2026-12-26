#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importsGeneratedJavaClassesAndConstructorsInTheSamePackage() throws {
        try withWorkspace { root in
            try """
            package fixture;
            final class GeneratedFactory extends Factory implements Factory.Contract {
                GeneratedFactory() {}
                public int value() { return 42; }
                public static Factory.Contract builder() { return new GeneratedFactory(); }
            }
            """.write(to: root.appendingPathComponent("GeneratedFactory.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public final class Entry {
                Entry(int value) {}
                private Entry(String value) {}
            }
            """.write(to: root.appendingPathComponent("Entry.java"), atomically: true, encoding: .utf8)
            try """
            package fixture;
            public abstract class Factory {
                public interface Contract {}
            }
            """.write(to: root.appendingPathComponent("Factory.java"), atomically: true, encoding: .utf8)
            let dependency = root.appendingPathComponent("dependency")
            let javac = try jvmTool("javac", ["--release", "8", "-d", dependency.path, "GeneratedFactory.java", "Entry.java", "Factory.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            for name in ["Factory.class", "Factory$Contract.class"] {
                try FileManager.default.removeItem(at: dependency.appendingPathComponent("fixture").appendingPathComponent(name))
            }
            let factory = ("Factory.kt", "package fixture\nabstract class Factory { interface Contract }")
            let main = """
            package fixture
            fun main() {
                val factory: Factory = GeneratedFactory()
                val contract: Factory.Contract = GeneratedFactory.builder()
                println(GeneratedFactory().value())
                Entry(3)
            }
            """
            try assertJVMAppOutput(root: root, sources: [factory, ("Main.kt", main)], classpath: [dependency.path], mainClass: "fixture.MainKt", expected: "42\n")

            let packageMarker = ("Marker.kt", "package fixture\nfun marker() = 0")
            let rejected = [
                "package unrelated\nfun bad() = fixture.GeneratedFactory()",
                "package unrelated\nfun bad() = fixture.Entry(3)",
                "package fixture\nfun bad() = Entry(\"private\")"
            ]
            for (index, source) in rejected.enumerated() {
                let (_, failure, errors) = try m22Build(
                    root: root, sources: [factory, packageMarker, ("Bad.kt", source)],
                    name: "bad\(index).jar", classpath: [dependency.path]
                )
                #expect(failure != 0, "\(source)")
                #expect(errors.contains { $0.severity == .error }, "\(source)")
            }
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedValueClassConstructorsPreserveCallsAndReferences() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline value class ItemId(val value: String) {
                init { require(value.isNotEmpty()) }
            }
            @JvmInline value class Count(val value: Int)
            @JvmInline value class Hidden private constructor(val value: String)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.ItemId
            import fixture.Count
            fun main() {
                println(ItemId(value = "direct").value)
                val reference = ::ItemId
                println(reference("reference").value)
                val number: (Int) -> Count = ::Count
                println(number(42).value)
                try {
                    reference("")
                    println("accepted")
                } catch (_: IllegalArgumentException) {
                    println("rejected")
                }
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "direct\nreference\n42\nrejected\n")

            let (_, rejected, _) = try m22Build(
                root: root, sources: [("Rejected.kt", "import fixture.Hidden\nfun rejected() = Hidden(\"hidden\")")],
                name: "rejected.jar", classpath: classpath
            )
            #expect(rejected != 0)
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedValueClassSatisfiesComparableBound() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline value class Size(val value: Float) : Comparable<Size> {
                override fun compareTo(other: Size): Int = value.compareTo(other.value)
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.Size
            fun main() {
                println(Size(1f).coerceIn(Size(2f), Size(4f)).value)
                println(Size(3f) < Size(4f))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "2.0\ntrue\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func importedConstructorWithValueParameterUsesPublicBridges() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline
            value class Color(val bits: Int)
            fun color(bits: Int): Color = Color(bits)
            class Style(val color: Color, val label: String = "default") {
                fun render(): String = label + ":" + color.bits
            }
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() {
                println(Style(color = color(7)).render())
                println(Style(label = "named", color = color(9)).render())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "default:7\nnamed:9\n")
        }
    }
}
#endif
