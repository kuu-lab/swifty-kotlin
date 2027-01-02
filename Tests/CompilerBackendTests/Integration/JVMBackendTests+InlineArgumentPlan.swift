#if canImport(Testing)
@testable import CompilerCore
import JVMFrontend
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func officialKotlinConsumerInlinesExportedCrossinlineAnonymousObject() throws {
        try withWorkspace { root in
            let library = """
            package fixture
            interface Action { fun apply(value: Int): Int }
            inline fun action(crossinline fn: (Int) -> Int): Action = object : Action {
                override fun apply(value: Int): Int = fn(value)
            }
            """
            let runtime = try m11Runtime()
            let (status, diagnostics) = try compile(
                library, root: root, mode: .jvmJar, inputName: "Library.kt",
                classpath: runtime.components(separatedBy: ":")
            )
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let consumer = """
            import fixture.action
            fun main() {
                var calls = 0
                val a = action { calls++; it * 2 }
                println(a.apply(3))
                println(a.apply(4))
                println(calls)
            }
            """
            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let external = try jvmTool("kotlinc", ["-cp", "hello.jar", "Consumer.kt", "-d", "consumer.jar"], root: root)
            try #require(external.exitCode == 0, "\(external.stderr)")
            let cp = [root.appendingPathComponent("consumer.jar").path, root.appendingPathComponent("hello.jar").path, runtime].joined(separator: ":")
            let result = try java(["-cp", cp, "ConsumerKt"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "6\n8\n2\n")
        }
    }

    @Test
    func jvmInlineArgumentPlanDistinguishesVarargsFromDefaultsAndDuplicates() throws {
        func parameter(vararg: Bool = false, hasDefault: Bool = false) -> LeanParser.JVMInlineArgumentParameterFacts {
            .init(isNoinline: false, isCrossinline: false, typeIsTypeParam: false,
                  hasDefault: hasDefault, defaultIsLambdaLiteral: false, isVararg: vararg)
        }
        func argument(_ index: Int) -> LeanParser.JVMInlineArgumentFacts {
            .init(mappedParameter: index, expressionKind: .other, isShadowed: false, hasForwardBinding: false)
        }
        let ordinary = parameter()
        let rest = parameter(vararg: true)
        let defaultedRest = parameter(vararg: true, hasDefault: true)
        #expect(LeanParser.jvmInlineArgumentPlan(parameters: [ordinary], arguments: []) == .invalid(.missingDefaultExpression))
        #expect(LeanParser.jvmInlineArgumentPlan(parameters: [ordinary], arguments: [argument(0), argument(0)]) == .invalid(.duplicateArgumentMapping))
        let empty = try #require(LeanParser.jvmInlineArgumentPlan(parameters: [rest], arguments: []))
        guard case let .valid(emptyPlan) = empty else { Issue.record("Omitted vararg must produce a valid plan"); return }
        #expect(emptyPlan.explicit.isEmpty)
        #expect(emptyPlan.defaults == [.init(parameterIndex: 0, action: .emptyVararg)])
        let defaulted = try #require(LeanParser.jvmInlineArgumentPlan(parameters: [defaultedRest], arguments: []))
        guard case let .valid(defaultedPlan) = defaulted else { Issue.record("Omitted defaulted vararg must produce a valid plan"); return }
        #expect(defaultedPlan.defaults == [.init(parameterIndex: 0, action: .ordinaryValue)])
        let packed = try #require(LeanParser.jvmInlineArgumentPlan(
            parameters: [parameter(hasDefault: true), rest],
            arguments: [argument(1), argument(1), argument(0)]
        ))
        guard case let .valid(packedPlan) = packed else { Issue.record("Repeated vararg mapping must be valid"); return }
        #expect(packedPlan.explicit.map(\.sourceIndex) == [0, 1, 2])
        #expect(packedPlan.explicit.map(\.parameterIndex) == [1, 1, 0])
        #expect(packedPlan.explicit.map(\.action) == [.varargValue, .varargValue, .ordinaryValue])
        #expect(packedPlan.defaults.isEmpty)
    }

    @Test(arguments: [false, true])
    func jvmInlineVarargsPackBeforeSpreadForwardingAndDefaults(asJar: Bool) throws {
        try withWorkspace { root in
            let source = """
            import kotlin.io.path.Path
            import kotlin.io.path.exists
            import java.nio.file.LinkOption

            fun mark(value: Int): Int {
                println("arg" + value)
                return value
            }
            inline fun pack(vararg xs: Int, tail: Int = mark(9)): Int {
                println(xs.size)
                return if (xs.size > 0) xs[0] + tail else tail
            }
            inline fun defaulted(vararg xs: Int = intArrayOf(mark(8))): Int = xs[0]
            inline fun sizeDefault(vararg xs: String, count: Int = xs.size): Int = count
            inline fun <reified T> typeCount(vararg xs: T): Int = xs.size
            fun join(vararg values: String): String = values[0] + ":" + values[1]
            inline fun forward(vararg values: String): String = join(*values)
            fun mutate(values: Array<String>): String {
                values[0] = "new"
                return "marker"
            }
            fun main() {
                val path = Path(".")
                println(path.exists())
                println(path.exists(LinkOption.NOFOLLOW_LINKS))
                println(path.exists(*arrayOf(LinkOption.NOFOLLOW_LINKS)))
                println(pack())
                println(pack(mark(1), mark(2), tail = mark(3)))
                println(pack(*intArrayOf(4, 5), tail = 6))
                println(defaulted())
                println(defaulted(7))
                println(defaulted(xs = intArrayOf(10)))
                println(sizeDefault("a", "b"))
                println(typeCount<Int>(1, 2))
                println(typeCount<String>())
                val values = arrayOf("old")
                println(forward(*values, mutate(values)))
            }
            """
            let runtime = try m11Runtime()
            let mode: EmitMode = asJar ? .jvmJar : .jvmClass
            let compiled = try compile(source, root: root, mode: mode, classpath: runtime.components(separatedBy: ":"))
            try #require(compiled.0 == 0, "\(compiled.1.map(\.message))")
            let artifact = root.appendingPathComponent(asJar ? "hello.jar" : "classes").path
            let generated = try java(["-Xverify:all", "-cp", artifact + ":" + runtime, "HelloKt"])
            try #require(generated.exitCode == 0, "\(generated.stderr)")
            let oracle = try jvmTool("kotlinc", ["hello.kt", "-cp", runtime, "-d", "reference.jar"], root: root)
            try #require(oracle.exitCode == 0, "\(oracle.stderr)")
            let reference = try java(["-Xverify:all", "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime, "HelloKt"])
            try #require(reference.exitCode == 0, "\(reference.stderr)")
            #expect(reference.stdout == "true\ntrue\ntrue\narg9\n0\n9\narg1\narg2\narg3\n2\n4\n2\n10\narg8\n8\n7\n10\n2\n2\n0\nold:marker\n")
            #expect(generated.stdout == reference.stdout)
            #expect(generated.stderr.isEmpty)
        }
    }

    @Test
    func jvmInlineArgumentPlanPreservesFunctionBuilderIROrderAndValueKinds() throws {
        let path = "/virtual/JVMInlineArgumentPlanIR.kt"
        let source = """
        var effects = 0

        fun markFirst(): Int { effects = effects * 10 + 1; return 1 }
        fun markSecond(): Int { effects = effects * 10 + 2; return 2 }
        fun markThird(): Int { effects = effects * 10 + 3; return 3 }
        fun defaultExplicit(): Int { effects = effects * 10 + 9; return 9 }
        fun defaultFirst(): Int { effects = effects * 10 + 4; return 4 }
        fun defaultSecond(): Int { effects = effects * 10 + 5; return 5 }

        inline fun ordered(a: Int, b: Int, c: Int): Int = a * 100 + b * 10 + c
        fun explicitSite(): Int = ordered(c = markThird(), a = markFirst(), b = markSecond())

        inline fun defaults(first: Int = defaultFirst(), second: Int = defaultSecond(), third: Int = 0): Int =
            first * 100 + second * 10 + third
        fun defaultSite(): Int = defaults(third = defaultExplicit())

        fun forwardedEffect() { effects += 1 }
        inline fun twice(block: () -> Unit) { block(); block() }
        inline fun forward(block: () -> Unit) { twice(block) }
        fun forwardedSite() { forward { forwardedEffect() } }

        fun ordinaryEffect() { effects += 2 }
        inline fun <T> identity(value: T): T = value
        fun ordinarySite() {
            val action = identity<() -> Unit> { ordinaryEffect() }
            action()
        }

        fun noinlineEffect() { effects += 3 }
        inline fun retain(noinline block: () -> Unit): () -> Unit = block
        fun noinlineSite() {
            val action = retain { noinlineEffect() }
            action()
        }
        """
        let options = CompilerOptions(
            moduleName: "InlineArgumentPlanIR",
            inputs: [path],
            outputPath: "/virtual/InlineArgumentPlanIR.jar",
            emit: .jvmJar,
            target: .hostDefault(),
            includeStdlib: false
        )
        let frontend = CompilerDriver().runFrontend(
            options: options,
            inMemorySources: [path: Data(source.utf8)]
        )
        try #require(!frontend.context.diagnostics.hasError, "\(frontend.diagnostics.map(\.message))")
        let program = try #require(frontend.context.jvmProgram)

        func function(_ name: String) throws -> JVMFunction {
            try #require(program.functions.first { $0.reference.name == name }, "Missing JVM IR function \(name)")
        }
        func calls(in function: JVMFunction) -> [String] {
            function.instructions.compactMap { instruction in
                switch instruction {
                case let .call(reference, _, _): reference.name
                case let .foreignCall(method, _, _, _): method.name
                default: nil
                }
            }
        }
        func lambdaBody(from callSite: JVMFunction) throws -> JVMFunction {
            let implementation = try #require(callSite.instructions.compactMap { instruction -> String? in
                if case let .invokeDynamic(_, _, _, _, reference, _, _) = instruction { return reference.name }
                return nil
            }.first, "Expected a materialized function value in \(callSite.reference.name)")
            let adapter = try #require(program.functions.first { $0.reference.name == implementation })
            let body = try #require(calls(in: adapter).first)
            return try #require(program.functions.first { $0.reference.name == body })
        }

        let explicitSite = try function("explicitSite")
        let explicitOrder = calls(in: explicitSite).filter { ["markThird", "markFirst", "markSecond"].contains($0) }
        #expect(explicitOrder == ["markThird", "markFirst", "markSecond"])
        let defaultSite = try function("defaultSite")
        let defaultOrder = calls(in: defaultSite).filter { ["defaultExplicit", "defaultFirst", "defaultSecond"].contains($0) }
        #expect(defaultOrder == ["defaultExplicit", "defaultFirst", "defaultSecond"])

        let forwardedSite = try function("forwardedSite")
        #expect(calls(in: forwardedSite).filter { $0 == "forwardedEffect" } == ["forwardedEffect", "forwardedEffect"])
        #expect(!forwardedSite.instructions.contains { if case .invokeDynamic = $0 { return true }; return false })

        let ordinarySite = try function("ordinarySite")
        #expect(!calls(in: ordinarySite).contains("ordinaryEffect"))
        #expect(calls(in: try lambdaBody(from: ordinarySite)).contains("ordinaryEffect"))

        let noinlineSite = try function("noinlineSite")
        #expect(!calls(in: noinlineSite).contains("noinlineEffect"))
        #expect(calls(in: try lambdaBody(from: noinlineSite)).contains("noinlineEffect"))
    }

    @Test
    func jvmInlineArgumentPlanPreservesExecutionOrderAndLambdaKinds() throws {
        try withWorkspace { root in
            let source = #"""
            var counter = 0

            fun mark(value: Int): Int {
                println("arg$value")
                return value
            }

            fun next(): Int {
                counter += 1
                println("next$counter")
                return counter
            }

            inline fun twice(block: () -> Unit) {
                block()
                block()
            }

            inline fun forward(block: () -> Unit) {
                twice(block)
                println("after-forward")
            }

            fun nonLocal(): Int {
                forward {
                    println("forwarded")
                    return 7
                }
                println("after-nonlocal")
                return 8
            }

            inline fun capture(noinline block: () -> Int): () -> Int = block

            inline fun captureCross(crossinline block: () -> Int): () -> Int = { block() }

            inline fun <T> identity(value: T): T = value

            inline fun defaults(
                first: Int = next(),
                second: Int = next(),
                third: Int = next()
            ): Int = first * 100 + second * 10 + third

            inline fun defaultLambda(block: () -> Int = { 40 }): Int = block()

            inline fun ordered(a: Int, b: Int, c: Int): Int = a * 100 + b * 10 + c

            fun orderedCall(): Int = ordered(c = mark(3), a = mark(1), b = mark(2))

            inline fun shadow(block: () -> Unit) {
                val block = { println("shadow") }
                twice(block)
            }

            fun main() {
                println("nonlocal=" + nonLocal())
                println(capture { 41 }())
                println(captureCross { 42 }())
                val typeParam: () -> Int = identity<() -> Int> { 43 }
                println(typeParam())
                println(orderedCall())
                println(defaults(third = 9))
                println(defaultLambda())
                shadow { println("outer") }
            }
            """#
            let result = try compile(source, root: root, mode: .jvmJar)
            try #require(result.0 == 0, "\(result.1.map(\.message))")
            let execution = try java(["-jar", root.appendingPathComponent("hello.jar").path])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "forwarded\nnonlocal=7\n41\n42\n43\narg3\narg1\narg2\n123\nnext1\nnext2\n129\n40\nshadow\nshadow\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}
#endif
