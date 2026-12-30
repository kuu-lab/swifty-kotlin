#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func importedMemberExtensionUsesLogicalValueClassReceiver() throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture
            @JvmInline value class Dp(val value: Float)
            @JvmInline value class Sp(val value: Float)
            class Box<T>(val v: T)
            interface Density {
                fun Dp.toPx(): Float = value * 2f
                fun Sp.toPx(): Float = value * 3f
                // Mangled overloads sharing `scale(Lfixture/Box;F)F`: the
                // generic `Box<String>` parameter must compare as `Box`.
                fun scale(b: Box<String>, d: Dp): Float = d.value
                fun scale(b: Box<String>, d: Sp): Float = d.value * 10f
            }
            fun density(): Density = object : Density {}
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-jvm-default=no-compatibility", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let classpath = [library.path, own.path]
            let source = """
            import fixture.*
            fun main() {
                println(with(density()) { Dp(4f).toPx() })
                println(with(density()) { Sp(4f).toPx() })
                println(density().scale(Box("x"), Dp(4f)))
                println(density().scale(Box("x"), Sp(4f)))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "8.0\n12.0\n4.0\n40.0\n")
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedValueClassArithmeticUsesPhysicalCarriers(mode: EmitMode) throws {
        let own = try ownStdlibLibrary()
        try withWorkspace { root in
            let provider = """
            package fixture

            @JvmInline
            value class Dimension(val value: Float) {
                operator fun plus(other: Dimension): Dimension = Dimension(value + other.value)
                operator fun times(other: Float): Dimension = Dimension(value * other)
                operator fun times(other: Int): Dimension = Dimension(value * other)
                operator fun div(other: Dimension): Float = value / other.value
                fun shifted(other: Dimension): Dimension = Dimension(value - other.value)
                companion object {
                    @JvmStatic fun shifted(value: Int): Int = value + 100
                }
            }
            fun dimension(value: Float): Dimension = Dimension(value)
            """
            try provider.write(to: root.appendingPathComponent("Provider.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("provider.jar")
            let compiled = try jvmTool("kotlinc", ["Provider.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let archive = try ZipArchive(data: Data(contentsOf: library))
            let entry = try #require(archive.entries.first { $0.name == "fixture/Dimension.class" })
            var reader = JVMClassReader(bytes: try archive.contents(of: entry))
            let info = try reader.read()
            let plus = try #require(info.methods.first { $0.kotlinFunction?.name == "plus" })
            let shifted = try #require(info.methods.first { $0.kotlinFunction?.name == "shifted" })
            #expect(plus.isStatic && shifted.isStatic)
            #expect(plus.descriptor == "(FF)F")
            #expect(shifted.descriptor == "(FF)F")
            #expect(plus.kotlinFunction?.valueOperatorParameterDescriptors?.count == 1)
            #expect(plus.kotlinFunction?.valueMemberParameterDescriptors == nil)
            #expect(shifted.kotlinFunction?.valueMemberParameterDescriptors?.count == 1)
            #expect(shifted.kotlinFunction?.valueOperatorParameterDescriptors == nil)
            let staticShifted = try #require(info.methods.first { $0.name == "shifted" && $0.descriptor == "(I)I" })
            #expect(staticShifted.isStatic)
            #expect(staticShifted.kotlinFunction?.valueOperatorParameterDescriptors == nil)
            #expect(staticShifted.kotlinFunction?.valueMemberParameterDescriptors == nil)
            let classpath = [library.path, own.path]
            let source = """
            import fixture.dimension
            import fixture.Dimension
            fun main() {
                val one = dimension(2.0f)
                val two = dimension(4.0f)
                println((one + two).value)
                println((one * 1.5f).value)
                println(two.times(3).value)
                println(two / one)
                println(two.shifted(one).value)
                println(Dimension.shifted(7))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], mode: mode, classpath: classpath, expected: "6.0\n3.0\n12.0\n2.0\n2.0\n107\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathPropertiesUseMangledGettersAndValueReceivers() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            @JvmInline value class Pixels(val raw: Float)
            @JvmInline value class Size(val packed: Long) {
                val width: Pixels get() = Pixels(packed.toFloat())
            }
            class Layout(val size: Size)
            fun layout(): Layout = Layout(Size(24L))
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.layout
            fun main() { println(layout().size.width.raw) }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "24.0\n")
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar], [false, true])
    func boundResultReferencesPreserveCarrierAndMetadata(mode: EmitMode, official: Bool) throws {
        let classpath = official ? try m11Runtime().components(separatedBy: ":") : [try ownStdlibLibrary().path]
        try withWorkspace { root in
            let source = """
            var evaluations = 0
            fun producer(): Result<Int> {
                evaluations++
                return Result.success(42)
            }
            class Lookalike {
                fun getOrThrow(): Int = 99
                fun exceptionOrNull(): String = "ordinary"
            }
            fun main() {
                val get = producer()::getOrThrow
                println(get())
                println(get())
                println(evaluations)
                println(get.name)
                val success = Result.success<String?>(null)
                val nullValue = success::getOrThrow
                val noException = success::exceptionOrNull
                println(nullValue())
                println(noException())
                println(noException.name)
                val problem = IllegalArgumentException("failure")
                val failed = Result.failure<Int>(problem)
                val getFailure = failed::getOrThrow
                val error = failed::exceptionOrNull
                println(error() === problem)
                try {
                    getFailure()
                    println("unexpected success")
                } catch (e: Throwable) {
                    println(e === problem)
                }
                val other = Lookalike()
                val ordinary = other::getOrThrow
                val ordinaryError = other::exceptionOrNull
                println(ordinary())
                println(ordinaryError())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], mode: mode,
                classpath: classpath, expected: "42\n42\n1\ngetOrThrow\nnull\nnull\nexceptionOrNull\ntrue\ntrue\n99\nordinary\n")
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func unboundResultReferencesAcceptNominalInputWithoutCapturingReceiver(mode: EmitMode) throws {
        let classpath = try m11Runtime().components(separatedBy: ":")
        try withWorkspace { root in
            let source = """
            typealias MaybeString = String?
            class Lookalike {
                fun getOrThrow(): Int = 99
                fun exceptionOrNull(): String = "ordinary"
            }
            fun main() {
                val get = Result<Int>::getOrThrow
                val err = Result<Int>::exceptionOrNull
                println(get(Result.success(42)))
                println(err(Result.success(42)))
                println(get.name)
                println(err.name)
                val nullGet = Result<MaybeString>::getOrThrow
                println(nullGet(Result.success<MaybeString>(null)))
                val problem = IllegalArgumentException("failure")
                val fail = Result.failure<Int>(problem)
                println(err(fail) === problem)
                try { get(fail); println("unexpected") } catch (e: Throwable) { println(e === problem) }
                val other = Lookalike::getOrThrow
                val otherError = Lookalike::exceptionOrNull
                println(other(Lookalike()))
                println(otherError(Lookalike()))
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], mode: mode,
                classpath: classpath, expected: "42\nnull\ngetOrThrow\nexceptionOrNull\nnull\ntrue\ntrue\n99\nordinary\n")
        }
    }

    @Test
    func resultMemberCallsUseValueClassImplMethods() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val result = Result.success(40 + 2)
                println(result.getOrThrow())
                println(result.getOrDefault(0))
                println(result.exceptionOrNull())
                val getOrThrow = result::getOrThrow
                println(getOrThrow())
                val exceptionOrNull = result::exceptionOrNull
                println(exceptionOrNull())
            }
            """
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: [stdlib.path], expected: "42\n42\nnull\n42\nnull\n")
        }
    }
}

extension JVMBackendTests {
    @Test
    func classpathMemberExtensionsUseTheDispatchAndExtensionReceivers() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let dependency = """
            package api
            interface Scope {
                fun String.label(): String
            }
            fun measure(content: Scope.() -> String): String {
                val scope = object : Scope {
                    override fun String.label(): String = "scope " + this
                }
                return scope.content()
            }
            """
            try dependency.write(to: root.appendingPathComponent("Dependency.kt"), atomically: true, encoding: .utf8)
            let library = root.appendingPathComponent("dependency.jar")
            let compiled = try jvmTool("kotlinc", ["Dependency.kt", "-d", library.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let source = """
            import api.measure
            fun main() { println(measure { "value".label() }) }
            """
            let classpath = [library.path, stdlib.path]
            try assertJVMAppOutput(root: root, sources: [("Main.kt", source)], classpath: classpath, expected: "scope value\n")
        }
    }
}
#endif
