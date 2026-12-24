#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {


    @Test
    func contractLambdaReturnInsideTryFinallyKeepsDefiniteAssignment() throws {
        let source = """
        fun main() {
            var x: Int
            buildList {
                try {
                    add(1)
                    return@buildList
                } finally {
                    x = 5
                }
            }
            println(x)
        }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }

    @Test
    func takeUnlessContractRejectsUninitializedReadsLikeKotlinc() throws {
        let safeCall = """
        fun main() {
            var x: Int
            val s: String? = null
            s?.takeUnless { x = 5; false }
            println(x)
        }
        """
        let earlyReturn = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{ if (it.isEmpty()) return@lit false; x = 5; true }
            println(x)
        }
        """
        let finallyReturn = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    if (it.isEmpty()) return@lit false
                } finally {
                    if (it.length > 1) return@lit true
                    x = 5
                }
                true
            }
            println(x)
        }
        """
        let finallySafeCall = """
        fun main() {
            var x: Int
            val s: String? = null
            "hi".takeUnless lit@{
                try {
                    if (it.isEmpty()) return@lit false
                } finally {
                    s?.takeUnless { x = 5; false }
                }
                true
            }
            println(x)
        }
        """
        try withWorkspace { root in
            for source in [safeCall, earlyReturn, finallyReturn, finallySafeCall] {
                let result = try compile(source, root: root, mode: .jvmClass)
                try #require(result.0 != 0, "expected definite-assignment failure")
                #expect(result.1.contains { $0.message.contains("must be initialized") })
            }
        }
    }

    @Test
    func contractLambdaReturnInsideTryFinallyRejectsUninitializedRead() throws {
        // The early return inside try skips the assignment after the
        // try-with-finally, and finally does not assign x, so stock kotlinc
        // rejects the read. Compile-only, like the buildList test above.
        let buildListReturn = """
        fun main() {
            var x: Int
            buildList lit@{
                try {
                    if (isEmpty()) return@lit
                } finally {
                    println("f")
                }
                x = 5
            }
            println(x)
        }
        """
        let takeUnlessCatchReturn = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    println(it)
                } catch (e: Exception) {
                    return@lit false
                } finally {
                    println("f")
                }
                x = 5
                true
            }
            println(x)
        }
        """
        let nestedTryFinallyReturn = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    try {
                        if (it.isEmpty()) return@lit false
                    } finally {
                        println("inner")
                    }
                } finally {
                    println("outer")
                }
                x = 5
                true
            }
            println(x)
        }
        """
        try withWorkspace { root in
            for source in [buildListReturn, takeUnlessCatchReturn, nestedTryFinallyReturn] {
                let result = try compile(source, root: root, mode: .jvmClass)
                try #require(result.0 != 0, "expected definite-assignment failure")
                #expect(result.1.contains { $0.message.contains("must be initialized") })
            }
        }
    }

    @Test
    func contractLambdaReturnInsideNestedTryFinallyAcceptsOuterFinallyAssignment() throws {
        let source = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    try {
                        if (it.isEmpty()) return@lit false
                    } finally {
                        println("inner")
                    }
                } finally {
                    x = 5
                }
                true
            }
            println(x)
        }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }

    @Test
    func contractLambdaReturnInFinallyIsNotCreditedWithThatFinallyAssignment() throws {
        // The return inside the inner finally's inline lambda leaves the
        // outer lambda before the inner finally's later assignment runs.
        let source = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    try {
                        println(it)
                    } finally {
                        "a".let { if (it.isEmpty()) return@lit false }
                        x = 5
                    }
                } finally {
                    println("cleanup")
                }
                true
            }
            println(x)
        }
        """
        try assertJVMDiagnostics(source, messageContains: "must be initialized", mode: .jvmClass)
    }

    @Test
    func contractLambdaReturnCancelledByThrowingFinallyIsNotACompletionPath() throws {
        let source = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    if (it.isEmpty()) return@lit false
                } finally {
                    throw IllegalStateException("boom")
                }
                x = 5
                true
            }
            println(x)
        }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }

    @Test
    func contractLambdaReturnKeptWhenFinallyOnlyLooksNonCompletingOnNormalPath() throws {
        // `token = null` only happens on the normal path, so `token!!` infers
        // as Nothing there, but the early-return path reaches finally with a
        // non-null token and still leaves the lambda before `x = 5`.
        let source = """
        fun f(input: String) {
            var x: Int
            input.takeUnless lit@{
                var token: String? = input
                try {
                    if (it.isEmpty()) return@lit false
                    token = null
                } finally {
                    token!!
                }
                x = 5
                true
            }
            println(x)
        }
        fun main() { f("hi") }
        """
        try assertJVMDiagnostics(source, messageContains: "must be initialized", mode: .jvmClass)
    }

    @Test
    func contractLambdaReturnCancelledByNothingCallInFinallyIsNotACompletionPath() throws {
        let source = """
        fun main() {
            var x: Int
            "hi".takeUnless lit@{
                try {
                    if (it.isEmpty()) return@lit false
                } finally {
                    error("boom")
                }
                x = 5
                true
            }
            println(x)
        }
        """
        try withWorkspace { root in
            let result = try compile(source, root: root, mode: .jvmClass)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
        }
    }
}
#endif
