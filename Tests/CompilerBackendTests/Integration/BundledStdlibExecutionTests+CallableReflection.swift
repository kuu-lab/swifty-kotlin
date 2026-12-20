@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func companionPropertyCallableReferenceFromTypeReceiver(optimization: Int) throws {
        let level = try #require(OptimizationLevel(rawValue: optimization))
        try compileAndRunKotlin(
            try diffCaseSource("companion_property_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU2446CompanionPropertyCallableReference",
            allowDefaultStdlibLibrary: true,
            optLevel: level
        )
    }

    @Test
    func callableReferenceParametersExposeExtensionSetterAndVarargMetadata() throws {
        try compileAndRunKotlin(
            try diffCaseSource("callable_reflection_parameters.kt", file: #filePath),
            expectedOutput: "E:0:null:EXTENSION_RECEIVER:false:false\n"
                + "E:1:prefix:VALUE:true:false\n"
                + "E:2:suffixes:VALUE:false:true\n"
                + "M:0:null:INSTANCE:false:false\n"
                + "M:1:suffix:CONTEXT:false:false\n"
                + "M:2:null:EXTENSION_RECEIVER:false:false\n"
                + "M:3:prefix:VALUE:true:false\n"
                + "M:4:suffixes:VALUE:false:true\n"
                + "S:0:null:INSTANCE:false:false\n"
                + "S:1:customName:VALUE:false:false\n"
                + ">xa, b\n>!a, bx\n>!a, bx\nupdated\n"
                + "T:0:INSTANCE:null:MixedReceiverHost:false:false\n"
                + "T:1:CONTEXT:marker:kotlin.String?:false:false\n"
                + "T:2:CONTEXT:count:kotlin.Int:false:false\n"
                + "T:3:EXTENSION_RECEIVER:null:kotlin.Long:false:false\n"
                + "T:4:VALUE:extra:kotlin.Int?:true:false\n"
                + "T:5:VALUE:pieces:kotlin.Array<out kotlin.String>:false:true\n"
                + "host:null:3:17:null:a|b\n"
                + "host:ctx:5:34:42:\n"
                + "V:0:INSTANCE:ValueHost\n"
                + "V:1:CONTEXT:kotlin.String?\n"
                + "V:2:EXTENSION_RECEIVER:ExtensionCode\n"
                + "V:3:VALUE:kotlin.String?\n"
                + "ctx:21:null\n"
                + "null:34:null\n",
            moduleName: "CallableReflectionParameterPlan",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test
    func contextCallableParametersExposeNamesAndOptionalFlags() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KFunction

            context(prefix: String, offset: Int)
            fun addContext(value: Int = 3): Int = prefix.length + offset + value

            fun inspect(function: context(String, Int) (Int) -> Int) {
                val callable = function as KFunction<Int>
                for (parameter in callable.parameters) {
                    println("C:${parameter.index}:${parameter.name}:${parameter.kind}:${parameter.isOptional}:${parameter.isVararg}")
                }
                println(callable.call("ab", 5, 7))
            }

            fun main() { inspect(::addContext) }
            """,
            expectedOutput: "C:0:prefix:CONTEXT:false:false\n"
                + "C:1:offset:CONTEXT:false:false\n"
                + "C:2:value:VALUE:true:false\n"
                + "14\n",
            moduleName: "ContextCallableReflectionParameterPlan",
            allowDefaultStdlibLibrary: false
        )
    }

    @Test func callableReferencesExposeGenericTypeParameters() throws {
        try compileAndRunKotlin(
            """
            fun <T> identity(value: T): T = value
            fun main() {
                val ref = ::identity
                println(ref.typeParameters.size)
                println(ref.typeParameters[0].name)
                println(ref.typeParameters[0].upperBounds.size)
                println(ref.typeParameters[0].variance)
                println(ref.typeParameters[0].isReified)
            }
            """,
            expectedOutput: "1\nT\n1\nINVARIANT\nfalse\n",
            moduleName: "CallableTypeParameters"
        )
    }

    @Test(arguments: [true, false])
    func functionReferenceAnnotations(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KCallable
            import kotlin.annotation.Retention as Keep
            import kotlin.annotation.AnnotationRetention.SOURCE as SourceRetention
            annotation class Marker
            @Keep(value = SourceRetention) annotation class SourceMarker
            @kotlin.annotation.Retention(AnnotationRetention.BINARY) annotation class BinaryMarker
            @Keep(AnnotationRetention.RUNTIME) annotation class RuntimeMarker
            @Marker @SourceMarker @BinaryMarker @RuntimeMarker fun marked() = 1
            fun plain() = 2
            fun main() {
                val ref = ::marked
                println(ref.annotations.size)
                println(ref.annotations.size)
                val callable: KCallable<Int> = ref
                println(callable.annotations.size)
                println(::marked.annotations.size)
                println(::plain.annotations.size)
            }
            """,
            expectedOutput: "2\n2\n2\n2\n0\n",
            moduleName: "KUU1309CallableAnnotations",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test func userCallableImplementationsKeepSourceDispatch() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KCallable
            import kotlin.reflect.KParameter
            import kotlin.reflect.KTypeParameter
            import kotlin.reflect.KVisibility
            import kotlin.reflect.typeOf

            class UserCallable : KCallable<Int> {
                override val annotations: List<Annotation>
                    get() = throw IllegalStateException("user annotations")
                override val name = "user"
                override val parameters = emptyList<KParameter>()
                override val returnType = typeOf<Int>()
                override val typeParameters = emptyList<KTypeParameter>()
                override val visibility = KVisibility.PRIVATE
                override val isFinal = false
                override val isOpen = true
                override val isAbstract = false
                override val isSuspend = false
                override fun call(vararg args: Any?) = 99
                override fun callBy(args: Map<KParameter, Any?>) = 98
            }

            fun main() {
                val callable: KCallable<Int> = UserCallable()
                println(callable.call(1))
                println(callable.callBy(emptyMap()))
                println(callable.name)
                println(callable.parameters.size)
                println(callable.isOpen)
                println(callable.visibility)
                try { callable.annotations } catch (e: IllegalStateException) { println(e.message) }
            }
            """,
            expectedOutput: "99\n98\nuser\n0\ntrue\nPRIVATE\nuser annotations\n",
            moduleName: "CallableSourceDispatch"
        )
    }
}
