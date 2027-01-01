#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func directTypeOfUsesSelectedTokensAndProjections(mode: EmitMode) throws {
        let official = try m11Runtime()
        let own = try ownStdlibLibrary()
        let probe = """
        import kotlin.reflect.KType
        import kotlin.reflect.typeOf

        fun probe(): KType = typeOf<String>()
        """
        let literal = """
        import kotlin.reflect.KTypeProjection
        import kotlin.reflect.typeOf

        fun main() {
            val base = typeOf<String>()
            println(base)
            println(KTypeProjection.STAR)
            println(KTypeProjection.invariant(base))
            println(KTypeProjection.contravariant(base))
            println(KTypeProjection.covariant(base))
            inspectTypes()
        }
        """
        let controls = """
        import kotlin.reflect.typeOf as reflectType

        fun typeOf(): String = "ordinary"
        class Box<T>

        fun inspectTypes() {
            println(typeOf())
            println(kotlin.reflect.typeOf<String>() == reflectType<String>())
            println(probe() == reflectType<String>())
            println(reflectType<Int>().classifier == Int::class)
            println(reflectType<Int>().isMarkedNullable)
            println(reflectType<Int?>().classifier == Int::class)
            println(reflectType<Int?>().isMarkedNullable)
            println(reflectType<kotlin.reflect.KClass<String>>().arguments[0].type == probe())
            println(reflectType<Box<*>>().arguments[0].type == null)
            println(reflectType<Box<out String?>>().arguments[0].variance)
            println(reflectType<Box<in Int>>().arguments[0].variance)
            println(reflectType<Box<Int>>().arguments[0].variance)
            println(reflectType<Map<Int, String?>>().arguments.size)
            println(reflectType<Triple<Int, String?, Boolean>>().arguments.size)
        }
        """
        let expected = """
        kotlin.String
        *
        kotlin.String
        in kotlin.String
        out kotlin.String
        ordinary
        true
        true
        true
        false
        true
        true
        true
        true
        OUT
        IN
        INVARIANT
        2
        3
        """ + "\n"
        try withWorkspace { root in
            for (label, runtime) in [("official", official), ("own", own.path)] {
                let (app, status, diagnostics) = try m22Build(
                    root: root,
                    sources: [("TypeOf.kt", probe), ("Literal5.kt", literal), ("Controls.kt", controls)],
                    name: label + (mode == .jvmJar ? ".jar" : "-classes"), mode: mode,
                    classpath: runtime.components(separatedBy: ":")
                )
                try #require(status == 0, "\(diagnostics.map(\.message))")
                let output = try java(["-cp", app.path + ":" + runtime, "Literal5Kt"])
                #expect(output.exitCode == 0, "\(output.stderr)")
                #expect(output.stdout == expected)
                #expect(output.stderr.isEmpty)
                let code = try javap(["-c", "-classpath", app.path, "ControlsKt"])
                #expect(code.stdout.contains("java/lang/Integer.TYPE:Ljava/lang/Class;"))
                #expect(code.stdout.contains("class java/lang/Integer"))
                #expect(code.stdout.contains("kotlin/jvm/internal/Reflection.nullableTypeOf:"))
                #expect(code.stdout.contains("kotlin/reflect/KTypeProjection.star:"))
                #expect(code.stdout.contains("kotlin/jvm/internal/Reflection.typeOf:(Ljava/lang/Class;[Lkotlin/reflect/KTypeProjection;)"))
            }
        }
    }

    @Test
    func directTypeOfRejectsMissingExcessAndUnresolvedArguments() throws {
        try assertJVMDiagnostics(
            """
            import kotlin.reflect.typeOf
            fun missing() = typeOf()
            fun excess() = typeOf<Int, String>()
            fun <T> unresolved() = typeOf<T>()
            """,
            expectedDiagnostics: [
                .error("KSWIFTK-SEMA-INFER"),
                .error("KSWIFTK-SEMA-0002"),
                .error("KSWIFTK-SEMA-REIFIED"),
            ],
            forbidICE: true,
            outputShouldBeAbsent: true
        )
    }
}
#endif
