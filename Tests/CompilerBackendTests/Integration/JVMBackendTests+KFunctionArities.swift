#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    private static let referenceProvider = """
        package provider
        import kotlin.reflect.KFunction1
        fun value(x: Int): Int = x + 1
        fun factory(): KFunction1<Int, Int> = ::value
        fun exported(reference: KFunction1<Int, Int>): Int = reference(41)
        fun declaredName(reference: KFunction1<Int, Int>): String = reference.name
        fun main() {
            val reference: KFunction1<Int, Int> = ::value
            println(reference(41))
            println(reference.name)
        }
        """

    private static let referenceConsumer = """
        import provider.factory
        import provider.exported
        import provider.declaredName
        import kotlin.reflect.KFunction1
        fun doubled(x: Int): Int = x * 2
        fun main() {
            val reference: KFunction1<Int, Int> = factory()
            println(reference(41))
            println(reference.name)
            println(exported(::doubled))
            println(declaredName(::doubled))
            val inferred = factory()
            println(inferred(0))
        }
        """

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func reflectiveFunctionProviderPreservesLogicalArity(mode: EmitMode) throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")[0]
            let classpath = mode == .jvmJar ? [runtime] : []
            let (provider, exit, diagnostics) = try m22Build(
                root: root, sources: [("Provider.kt", Self.referenceProvider)],
                name: mode == .jvmJar ? "provider.jar" : "classes", mode: mode, classpath: classpath
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let local = try java(["-cp", provider.path + ":" + runtime, "provider.ProviderKt"])
            try #require(local.exitCode == 0, "\(local.stderr)")
            #expect(local.stdout == "42\nvalue\n")
            let listing = try javap(["-c", "-v", "-p", "-classpath", provider.path, "provider.ProviderKt"])
            try #require(listing.exitCode == 0, "\(listing.stderr)")
            #expect(listing.stdout.contains("descriptor: ()Lkotlin/reflect/KFunction;"))
            #expect(listing.stdout.contains("descriptor: (Lkotlin/reflect/KFunction;)I"))
            #expect(listing.stdout.contains("(Lkotlin/reflect/KFunction<Ljava/lang/Integer;>;)I"))
            #expect(listing.stdout.contains("()Lkotlin/reflect/KFunction<Ljava/lang/Integer;>;"))
            #expect(!listing.stdout.contains("Lkotlin/reflect/KFunction1;"))
            #expect(!listing.stdout.contains("class kotlin/reflect/KFunction1"))
            let metadata = try #require(listing.stdout.split(separator: "\n").first { $0.contains("d2=") })
            #expect(metadata.contains("kotlin/reflect/KFunction1"))
            let invocation = try #require(listing.stdout.components(separatedBy: " exported(").dropFirst().first?
                .components(separatedBy: "  public static ").first)
            #expect(invocation.contains("class kotlin/jvm/functions/Function1"))
            #expect(invocation.contains("InterfaceMethod kotlin/jvm/functions/Function1.invoke:"))
            let reflection = try #require(listing.stdout.components(separatedBy: " declaredName(").dropFirst().first?
                .components(separatedBy: "  public static ").first)
            #expect(reflection.contains("InterfaceMethod kotlin/reflect/KFunction.getName:()Ljava/lang/String;"))
            #expect(!reflection.contains("kotlin/jvm/functions/Function1"))
            try Self.referenceConsumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let external = root.appendingPathComponent("consumer.jar")
            let build = try jvmTool("kotlinc", ["Consumer.kt", "-cp", provider.path, "-d", external.path], root: root)
            try #require(build.exitCode == 0, "\(build.stderr)")
            let result = try java(["-cp", [external.path, provider.path, runtime].joined(separator: ":"), "ConsumerKt"])
            try #require(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "42\nvalue\n82\ndoubled\n1\n")
        }
    }

    @Test
    func reflectiveFunctionSupertypesAndUnrelatedNames() throws {
        let parameters = (1...22).map { "p\($0): Int" }.joined(separator: ", ")
        let types = Array(repeating: "Int", count: 23).joined(separator: ", ")
        let arguments = (1...22).map(String.init).joined(separator: ", ")
        let source = """
            import kotlin.reflect.KFunction
            import kotlin.reflect.KFunction0
            import kotlin.reflect.KFunction1
            import kotlin.reflect.KFunction2
            import kotlin.reflect.KFunction22
            fun high(\(parameters)): Int = p1 + p22
            fun echo(x: Int): Int = x + 1
            fun zero(): Int = 7
            fun add(x: Int, y: Int): Int = x + y
            fun genericName(ref: KFunction<*>): String = ref.name
            fun <T> identity(ref: KFunction1<T, T>): KFunction1<T, T> = ref
            fun call(ref: (Int) -> Int): Int = ref(41)
            fun nullable(ref: KFunction1<Int, Int>?): Int = if (ref == null) -1 else ref(42)
            fun describe(x: Any): String = x.toString()
            fun variant(ref: KFunction1<String, Any>): Any = ref("ok")
            fun main() {
                val many: KFunction22<\(types)> = ::high
                val noArguments: KFunction0<Int> = ::zero
                val pair: KFunction2<Int, Int, Int> = ::add
                val reference: KFunction1<Int, Int> = ::echo
                val wide: KFunction1<Any, String> = ::describe
                println(noArguments())
                println(pair(1, 2))
                println(genericName(reference))
                println(call(reference))
                println(identity(reference).invoke(44))
                println(nullable(reference))
                println(nullable(null))
                println(variant(wide))
                println(many(\(arguments)))
                println(many.name)
            }
            """
        let userDeclaration = """
            package custom
            class KFunction1<P, R>(val label: String)
            fun other(reference: KFunction1<Int, Int>): String = reference.label
            """
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")[0]
            let (app, exit, diagnostics) = try m22Build(
                root: root, sources: [("Matrix.kt", source), ("Custom.kt", userDeclaration)],
                name: "app.jar", classpath: [runtime]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            let result = try java(["-cp", app.path + ":" + runtime, "MatrixKt"])
            try #require(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "7\n3\necho\n42\n45\n43\n-1\nok\n23\nhigh\n")
            let custom = try javap(["-p", "-s", "-classpath", app.path, "custom.CustomKt"])
            try #require(custom.exitCode == 0, "\(custom.stderr)")
            #expect(custom.stdout.contains("descriptor: (Lcustom/KFunction1;)Ljava/lang/String;"))
        }
    }

    @Test
    func reflectiveFunctionsRejectMissingAndMismatchedArities() throws {
        let source = """
            import kotlin.reflect.KFunction1
            import kotlin.reflect.KFunction23
            fun zero(): Int = 0
            fun reject() {
                val wrongInputs: KFunction1<Int, Int> = ::zero
                val missingType: KFunction1<Int> = ::zero
                val ordinary: KFunction1<Int, Int> = { value -> value + 1 }
            }
            """
        try withWorkspace { root in
            let (exit, diagnostics) = try compile(source, root: root)
            #expect(exit != 0)
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
            #expect(diagnostics.count { $0.code == "KSWIFTK-SEMA-0468" } == 3)
        }
    }

    @Test
    func reflectiveFunctionParameterRequiresCompleteTypeArguments() throws {
        let source = """
            import kotlin.reflect.KFunction1
            fun missing(reference: KFunction1<Int>): String = reference.name
            """
        try withWorkspace { root in
            let (exit, diagnostics) = try compile(source, root: root)
            #expect(exit != 0)
            #expect(diagnostics.contains { $0.message.contains("KFunction1 requires 2 type arguments") })
        }
    }

    @Test
    func reflectiveFunctionConsumerRestoresImportedArity() throws {
        try withWorkspace { root in
            let runtime = try m11Runtime().components(separatedBy: ":")[0]
            try Self.referenceProvider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let provider = root.appendingPathComponent("provider.jar")
            let build = try jvmTool("kotlinc", ["Provider.kt", "-d", provider.path], root: root)
            try #require(build.exitCode == 0, "\(build.stderr)")
            let (consumer, exit, diagnostics) = try m22Build(
                root: root, sources: [("Consumer.kt", Self.referenceConsumer)], name: "consumer.jar",
                classpath: [provider.path, runtime]
            )
            try #require(exit == 0, "\(diagnostics.map(\.message))")
            #expect(!diagnostics.contains { $0.code == "KSWIFTK-SEMA-PLATFORM" })
            let result = try java(["-cp", [consumer.path, provider.path, runtime].joined(separator: ":"), "ConsumerKt"])
            try #require(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "42\nvalue\n82\ndoubled\n1\n")
        }
    }
}
#endif
