#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func jvmPrimitiveAtomicArithmeticBootstrapUsesJDKMembers() throws {
        try withWorkspace { root in
            let source = """
                @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
                import kotlin.concurrent.atomics.AtomicIntArray
                import kotlin.concurrent.atomics.AtomicLongArray
                fun main() {
                    val ints = AtomicIntArray(1)
                    println(ints.fetchAndAddAt(0, 7))
                    println(ints.addAndFetchAt(0, 2))
                    println(ints.fetchAndIncrementAt(0))
                    println(ints.incrementAndFetchAt(0))
                    println(ints.fetchAndDecrementAt(0))
                    println(ints.decrementAndFetchAt(0))
                    val longs = AtomicLongArray(1)
                    println(longs.fetchAndAddAt(0, 40L))
                    println(longs.addAndFetchAt(0, 2L))
                    println(longs.fetchAndIncrementAt(0))
                    println(longs.incrementAndFetchAt(0))
                    println(longs.fetchAndDecrementAt(0))
                    println(longs.decrementAndFetchAt(0))
                }
                """
            let compilation = try compile(source, root: root, mode: .jvmClass)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")
            let classes = root.appendingPathComponent("classes").path
            let bytecode = try javap(["-classpath", classes, "-c", "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicIntegerArray.getAndAdd:(II)I"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicIntegerArray.addAndGet:(II)I"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicIntegerArray.getAndIncrement:(I)I"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicIntegerArray.incrementAndGet:(I)I"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicIntegerArray.getAndDecrement:(I)I"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicIntegerArray.decrementAndGet:(I)I"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicLongArray.getAndAdd:(IJ)J"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicLongArray.addAndGet:(IJ)J"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicLongArray.getAndIncrement:(I)J"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicLongArray.incrementAndGet:(I)J"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicLongArray.getAndDecrement:(I)J"))
            #expect(bytecode.stdout.contains("java/util/concurrent/atomic/AtomicLongArray.decrementAndGet:(I)J"))
            let execution = try java(["-cp", classes, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == "0\n9\n9\n11\n11\n9\n0\n42\n42\n44\n44\n42\n")
        }
    }
}
#endif
