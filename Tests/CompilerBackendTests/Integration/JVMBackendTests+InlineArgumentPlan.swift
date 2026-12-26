#if canImport(Testing)
@testable import CompilerCore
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
