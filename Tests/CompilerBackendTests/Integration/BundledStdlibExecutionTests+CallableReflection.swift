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
    func inheritedListPropertyReferenceReadsSize() throws {
        try compileAndRunKotlin(
            try diffCaseSource("list_unbound_property_reference.kt", file: #filePath),
            expectedOutput: "2\n0\n3\n",
            moduleName: "InheritedListPropertyReference",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test func inheritedGenericPropertyReferenceReadsStoredValue() throws {
        try compileAndRunKotlin(
            """
            open class Parent<T>(val value: T)
            class Child<T>(value: T) : Parent<T>(value)
            fun main() {
                val ref = Child<Int>::value
                println(ref.get(Child(42)))
            }
            """,
            expectedOutput: "42\n",
            moduleName: "InheritedGenericPropertyReference"
        )
    }

    @Test
    func functionReferenceNameAndCall() throws {
        try compileAndRunKotlin(
            try diffCaseSource("function_reference_name_call.kt", file: #filePath),
            expectedOutput: "topFn\n4\n4\n4\n",
            moduleName: "KUU1231FunctionReference",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test func genericCallableReferenceKeepsKFunctionName() throws {
        try compileAndRunKotlin(
            try diffCaseSource("callable_ref_generic_kfunction_name.kt", file: #filePath),
            expectedOutput: "gid\n5\ntrue\ngpair\n1\nid2\n6\n7\n",
            moduleName: "KUU3863GenericKFunctionName"
        )
    }

    @Test
    func varargKParameterTypesUseCorrespondingArrayTypes() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.*

            fun sum(vararg values: Long): Long = values.sum()
            fun collect(vararg values: String): Int = values.size

            fun main() {
                val primitive = ::sum.parameters.single()
                val reference = ::collect.parameters.single()
                println("${primitive.name}:${primitive.type}:${primitive.isVararg}")
                println("${reference.name}:${reference.type}:${reference.isVararg}")
            }
            """,
            expectedOutput: "values:kotlin.LongArray:true\nvalues:kotlin.Array<out kotlin.String>:true\n",
            moduleName: "KUU1444VarargKParameterTypes",
            allowDefaultStdlibLibrary: true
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

    @Test
    func genericCallableReferenceConformedToKFunctionNExposesKCallableMembers() throws {
        try compileAndRunKotlin(
            """
            class Box<T>(val t: T)
            fun <Q> gen(q: Q): Q = q
            fun main() {
                val ref: kotlin.reflect.KFunction1<Int, Box<Int>> = ::Box
                println(ref.parameters.size)
                println(ref(7).t)
                println(ref.call(8).t)
                val ref2: kotlin.reflect.KFunction1<Int, Int> = ::gen
                println(ref2.parameters.size)
                println(ref2.name)
                println(ref2(42))
            }
            """,
            expectedOutput: "1\n7\n8\n1\ngen\n42\n",
            moduleName: "KUU3886GenericKFunctionN",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func genericCallableReferenceReturnTypeRendersTypeVariable() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3812_generic_kfunction_return_type.kt", file: #filePath),
            expectedOutput: "T\nT\nT\nkotlin.Pair<T, U>\nkotlin.Int\nfun foo(T): T\n",
            moduleName: "KUU3812GenericKFunctionReturnType",
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func functionReferenceCallableMembers() throws {
        try compileAndRunKotlin(
            """
            import kotlin.reflect.KCallable
            fun add(a: Int, b: Int) = a + b
            private fun hidden() = 1
            suspend fun suspended() = 2
            fun main() {
                val r = ::add
                println(r.parameters.size)
                println(r.callBy(mapOf(r.parameters[0] to 1, r.parameters[1] to 2)))
                println(r.returnType)
                println(r.isSuspend)
                println(r.annotations)
                println(r.visibility)
                val callable: KCallable<Int> = r
                println(callable.parameters.size)
                println(callable.callBy(mapOf(callable.parameters[1] to 4, callable.parameters[0] to 3)))
                println(callable.returnType)
                println(callable.isSuspend)
                println(callable.annotations)
                println(callable.visibility)
                println(::hidden.visibility)
                println(::suspended.isSuspend)
            }
            """,
            expectedOutput: "2\n3\nkotlin.Int\nfalse\n[]\nPUBLIC\n2\n7\nkotlin.Int\nfalse\n[]\nPUBLIC\nPRIVATE\ntrue\n",
            moduleName: "KUU1309CallableMembers",
            allowDefaultStdlibLibrary: true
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
