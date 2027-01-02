#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func classTypeParametersPreserveDeclaredOwnersAndBounds() throws {
        try withWorkspace { root in
            let consumer = """
            package classprobe

            import kotlin.reflect.KClass
            import kotlin.reflect.KTypeParameter

            fun parameters(type: KClass<*>): List<KTypeParameter> = type.typeParameters
            fun describe(type: KClass<*>): String = type.simpleName + ":" + type.supertypes.size
            fun declaredCount(type: java.lang.Class<*>): Int = type.getTypeParameters().size
            """
            let driver = """
            import classprobe.*
            import kotlin.reflect.KVariance

            class Mixed<in A, out B : Number, C : Comparable<C>>
            class Other<in A>
            class Plain

            fun main() {
                val mixedClass = Mixed::class
                val javaClass = JavaGeneric::class
                val mixed = parameters(mixedClass)
                val generic = parameters(javaClass)
                println(describe(Mixed::class))
                println(mixed.map { it.name })
                println(mixed.map { it.variance })
                println(mixed.none { it.isReified })
                println(mixed[0].upperBounds.single().classifier == Any::class && mixed[0].upperBounds.single().isMarkedNullable)
                println(mixed[1].upperBounds.single().classifier == Number::class)
                val self = mixed[2].upperBounds.single()
                println(self.classifier == Comparable::class && self.arguments.single().type!!.classifier == mixed[2])
                println(mixed == parameters(Mixed::class) && mixed[0] != parameters(Other::class)[0])
                println(mixed[2] === parameters(mixedClass)[2])
                println(generic.map { it.name })
                println(generic.all { it.variance == KVariance.INVARIANT && !it.isReified })
                val javaSelf = generic[0].upperBounds.single()
                println(javaSelf.classifier == Comparable::class && javaSelf.arguments.single().type!!.classifier == generic[0])
                println(generic[1].upperBounds.map { it.classifier } == listOf(Number::class, java.io.Serializable::class))
                println(generic == parameters(JavaGeneric::class))
                println(generic[0] === parameters(javaClass)[0])
                println(declaredCount(JavaGeneric::class.java))
                println(parameters(Plain::class).size)
                println(parameters(Int::class).size)
                println(parameters(IntArray::class).size)
                val arrayClass = Array<String>::class
                val array = parameters(arrayClass)
                println(array.size)
                println(array[0].name)
                println(array[0].variance)
                println(!array[0].isReified)
                println(array[0].upperBounds.single().classifier == Any::class && array[0].upperBounds.single().isMarkedNullable)
                println(array[0] === parameters(arrayClass)[0])
                println(array[0] != parameters(Array<Any>::class)[0])
                println(parameters(Array<IntArray>::class).size)
            }
            """
            let generic = """
            import java.io.Serializable;
            public class JavaGeneric<T extends Comparable<T>, U extends Number & Serializable> {}
            """
            let malformed = """
            import kotlin.jvm.internal.Reflection;
            @kotlin.Metadata(k = 1)
            public final class Malformed<T> {
                public static void main(String[] args) {
                    try {
                        System.out.println(Reflection.getOrCreateKotlinClass(Malformed.class).getTypeParameters().size());
                    } catch (RuntimeException failure) {
                        System.out.println("unsupported");
                    }
                }
            }
            """
            let expected = """
            Mixed:1
            [A, B, C]
            [IN, OUT, INVARIANT]
            true
            true
            true
            true
            true
            true
            [T, U]
            true
            true
            true
            true
            true
            2
            0
            0
            0
            1
            T
            INVARIANT
            true
            true
            true
            true
            1
            """ + "\n"
            for (name, source) in [("Consumer.kt", consumer), ("Oracle.kt", driver), ("JavaGeneric.java", generic), ("Malformed.java", malformed)] {
                try source.write(to: root.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let official = try m11Runtime()
            let fixture = root.appendingPathComponent("fixture")
            let wrapper = root.appendingPathComponent("wrapper.jar")
            let classes = try jvmTool("javac", ["-cp", official, "-d", fixture.path, "JavaGeneric.java", "Malformed.java"], root: root)
            try #require(classes.exitCode == 0, "\(classes.stderr)")
            let reference = try jvmTool("kotlinc", ["Consumer.kt", "-d", wrapper.path], root: root)
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            let oracle = try jvmTool("kotlinc", ["Oracle.kt", "-cp", wrapper.path + ":" + fixture.path, "-d", fixture.path], root: root)
            try #require(oracle.exitCode == 0, "\(oracle.stderr)")
            let own = try ownStdlibLibrary()
            for name in ["kotlin.reflect.KClass", "kotlin.jvm.internal.ClassReference"] {
                let abi = try javap(["-classpath", own.path, "-p", "-s", name])
                try #require(abi.exitCode == 0, "\(abi.stderr)")
                #expect(abi.stdout.contains(" getTypeParameters();\n    descriptor: ()Ljava/util/List;"))
            }
            for runtime in [official, own.path] {
                let unavailable = try java(["-cp", fixture.path + ":" + runtime, "Malformed"])
                try #require(unavailable.exitCode == 0, "\(unavailable.stderr)")
                #expect(unavailable.stdout == "unsupported\n")
            }
            func verify(_ app: URL) throws {
                let code = try javap(["-classpath", app.path, "-c", "classprobe.ConsumerKt"])
                try #require(code.exitCode == 0, "\(code.stderr)")
                #expect(code.stdout.contains("kotlin/reflect/KClass.getTypeParameters:()Ljava/util/List;"))
                #expect(code.stdout.contains("java/lang/Class.getTypeParameters:()[Ljava/lang/reflect/TypeVariable;"))
                for runtime in [official, own.path] {
                    let invocation = try java(["-cp", [app.path, fixture.path, runtime].joined(separator: ":"), "OracleKt"])
                    try #require(invocation.exitCode == 0, "\(invocation.stderr)")
                    #expect(invocation.stdout == expected)
                }
            }
            try verify(wrapper)
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let (app, status, diagnostics) = try m22Build(
                    root: root, sources: [("Consumer.kt", consumer)],
                    name: mode == .jvmClass ? "classes" : "consumer.jar", mode: mode,
                    classpath: mode == .jvmClass ? [] : [own.path]
                )
                try #require(status == 0, "\(diagnostics.map(\.message))")
                try verify(app)
            }
        }
    }
}
#endif
