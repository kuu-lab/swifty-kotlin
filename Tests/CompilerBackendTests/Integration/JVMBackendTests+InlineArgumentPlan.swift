#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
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
