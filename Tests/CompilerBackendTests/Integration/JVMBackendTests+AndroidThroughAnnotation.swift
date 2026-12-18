#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func signingUsesEnvironmentReferencesAndSuppressesChildOutput() throws {
        let keystore = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: keystore) }
        try Data().write(to: keystore)
        let password = "test-environment-value"
        let options = CompilerOptions(
            moduleName: "test", inputs: [], outputPath: "test.apk", emit: .apk, target: .hostDefault(),
            android: AndroidOptions(keystorePath: keystore.path, storePassword: password)
        )
        let signing = try AndroidPackaging.signingInvocation(options: options, phaseTimer: nil)
        #expect(!signing.arguments.joined().contains(password))
        #expect(signing.arguments.contains("env:KSWIFTK_APKSIGN_STORE_PASSWORD"))
        #expect(signing.environment["KSWIFTK_APKSIGN_STORE_PASSWORD"] == password)
        #expect(signing.environment["KSWIFTK_APKSIGN_KEY_PASSWORD"] == password)

        do {
            try AndroidBuildTool.run(
                tool: "fixture", executable: "/bin/sh",
                arguments: [
                    "-c",
                    "test \"$KSWIFTK_APKSIGN_STORE_PASSWORD\" = test-environment-value || exit 2; "
                        + "printf '%s' \"$KSWIFTK_APKSIGN_STORE_PASSWORD\" >&2; exit 1",
                ],
                signingEnvironment: signing.environment, phaseTimer: nil, subPhaseName: "SigningTest"
            )
            Issue.record("expected the fixture command to fail")
        } catch {
            #expect(String(describing: error).contains("exit 1"))
            #expect(!String(describing: error).contains(password))
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func annotatedFunctionTypesPreserveNamedParameters(mode: EmitMode) throws {
        try runRuntimeParity("""
        @Target(AnnotationTarget.TYPE)
        annotation class Marker(val id: Int = 0)

        fun <T> apply(value: T, transform: @Marker (item: T) -> String): String =
            transform(value)

        fun add(transform: @Marker(2) (left: Int, right: Int) -> Int): Int =
            transform(2, 3)

        fun main() {
            println(apply(4) { "item=$it" })
            println(add { left, right -> left + right })
        }
        """, expected: "item=4\n5\n", mode: mode)
        
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func annotationConstructorsMaterializeInterfacesAndDefaults(mode: EmitMode) throws {
        try runRuntimeParity("""
        import kotlin.OverloadResolutionByLambdaReturnType
        import kotlin.experimental.ExperimentalTypeInference
        annotation class Label(val text: String = "default", val count: Int = 3)
        annotation class Values(val values: IntArray)
        var events: String = ""
        fun text(): String { events += "text;"; return "named" }
        fun count(): Int { events += "count;"; return 7 }
        @OptIn(ExperimentalTypeInference::class)
        fun main() {
            val marker = OverloadResolutionByLambdaReturnType()
            println(marker is OverloadResolutionByLambdaReturnType)
            println(marker == OverloadResolutionByLambdaReturnType())
            val defaults = Label()
            println(defaults.text); println(defaults.count)
            val named = Label(count = count(), text = text())
            println(events); println(named.text); println(named.count)
            println(defaults == Label("default", 3))
            val array = Values(intArrayOf(1, 2))
            println(array.values[1]); println(array == Values(intArrayOf(1, 2)))
        }
        """, expected: "true\ntrue\ndefault\n3\ncount;text;\nnamed\n7\ntrue\n2\ntrue\n", mode: mode)
        
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func annotationConstructorsAdaptClassArraysWithoutChangingOtherArrays(mode: EmitMode) throws {
        try runRuntimeParity("""
        import kotlin.reflect.KClass
        annotation class Classes(val types: Array<KClass<*>> = [Int::class], val scalar: KClass<*> = String::class, val names: Array<String> = ["default"])
        fun main() {
            val explicit = Classes(arrayOf(String::class, Int::class), scalar = Int::class, names = arrayOf("left", "right"))
            println(explicit.types[0].simpleName); println(explicit.types[1].simpleName)
            println(explicit.scalar.simpleName)
            println(Classes(emptyArray<KClass<*>>()).types.size)
            val defaults = Classes()
            println(defaults.types[0].simpleName); println(defaults.scalar.simpleName)
            println(defaults.names[0]); println(explicit.names[1])
            val copy = Classes(arrayOf(String::class, Int::class), scalar = Int::class, names = arrayOf("left", "right"))
            println(explicit == copy); println((explicit as Any).hashCode() == (copy as Any).hashCode())
        }
        """, expected: "String\nInt\nInt\n0\nInt\nString\ndefault\nright\ntrue\ntrue\n", mode: mode)
        
    }
}
#endif
