#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

extension JVMBackendTests {
    @Test
    func jvmAtomicMethodPlanSelectsReferenceAliases() {
        let owner = "java/util/concurrent/atomic/AtomicReference"
        let object = JVMValueType.reference("java/lang/Object", nullable: true)
        let cases: [(String, String, [JVMValueType], JVMValueType)] = [
            ("load", "get", [], object),
            ("get", "get", [], object),
            ("store", "set", [object], .unit),
            ("set", "set", [object], .unit),
            ("exchange", "getAndSet", [object], object),
            ("getAndSet", "getAndSet", [object], object),
            ("compareAndSet", "compareAndSet", [object, object], .boolean),
            ("compareAndExchange", "compareAndExchange", [object, object], object),
        ]
        for (alias, name, parameters, result) in cases {
            for user in [false, true] {
                let plan = JVMAtomicMethodPlan.resolve(
                    owner: owner, member: alias, ownerIsCalleeParent: true, isUserDeclaration: user,
                    java8: true, hasLabels: false, hasSpread: false, arity: parameters.count
                )
                #expect(plan == JVMAtomicMethodPlan(owner: owner, name: name, parameters: parameters, result: result), "\(alias)")
            }
        }
    }

    @Test
    func jvmAtomicMethodPlanSelectsArrayDescriptorsAndTargetGate() {
        for (suffix, element) in [("AtomicIntegerArray", JVMValueType.int), ("AtomicLongArray", .long)] {
            let owner = "java/util/concurrent/atomic/" + suffix
            let cases: [(String, String, [JVMValueType], JVMValueType)] = [
                ("loadAt", "get", [.int], element),
                ("storeAt", "set", [.int, element], .unit),
                ("exchangeAt", "getAndSet", [.int, element], element),
                ("compareAndSetAt", "compareAndSet", [.int, element, element], .boolean),
                ("compareAndExchangeAt", "compareAndExchange", [.int, element, element], element),
                ("fetchAndAddAt", "getAndAdd", [.int, element], element),
                ("addAndFetchAt", "addAndGet", [.int, element], element),
                ("fetchAndIncrementAt", "getAndIncrement", [.int], element),
                ("incrementAndFetchAt", "incrementAndGet", [.int], element),
                ("fetchAndDecrementAt", "getAndDecrement", [.int], element),
                ("decrementAndFetchAt", "decrementAndGet", [.int], element),
            ]
            for (alias, name, parameters, result) in cases {
                for target in [JVMTarget.java8, .java9, .java17] {
                    let plan = JVMAtomicMethodPlan.resolve(
                        owner: owner, member: alias, ownerIsCalleeParent: false, isUserDeclaration: false,
                        java8: target == .java8, hasLabels: false, hasSpread: false, arity: parameters.count
                    )
                    let expected = target == .java8 && alias == "compareAndExchangeAt"
                        ? nil : JVMAtomicMethodPlan(owner: owner, name: name, parameters: parameters, result: result)
                    #expect(plan == expected, "\(owner).\(alias) at \(target)")
                }
            }
        }
    }

    @Test
    func jvmAtomicMethodPlanRejectsOtherCallShapes() {
        let prefix = "java/util/concurrent/atomic/"
        let cases: [(String, String, Bool, Bool, Bool, Bool, Int)] = [
            ("AtomicReference", "load", false, false, false, false, 0),
            ("AtomicReference", "load", true, false, false, false, 1),
            ("AtomicReference", "store", true, false, true, false, 1),
            ("AtomicReference", "store", true, false, false, true, 1),
            ("AtomicReference", "loadAt", true, false, false, false, 1),
            ("AtomicIntegerArray", "loadAt", true, false, false, false, 1),
            ("AtomicIntegerArray", "loadAt", false, true, false, false, 1),
            ("AtomicIntegerArray", "loadAt", false, false, false, false, 0),
            ("AtomicLongArray", "exchangeAt", false, false, true, false, 2),
            ("AtomicLongArray", "exchangeAt", false, false, false, true, 2),
            ("AtomicLongArray", "get", false, false, false, false, 1),
            ("AtomicReferenceArray", "loadAt", false, false, false, false, 1),
            ("AtomicReferenceElsewhere", "get", true, false, false, false, 0),
        ]
        for (owner, name, parent, user, labels, spread, arity) in cases {
            let plan = JVMAtomicMethodPlan.resolve(
                owner: prefix + owner, member: name, ownerIsCalleeParent: parent, isUserDeclaration: user,
                java8: false, hasLabels: labels, hasSpread: spread, arity: arity
            )
            #expect(plan == nil, "\(owner).\(name)")
        }
    }

    @Test(arguments: [JVMTarget.java8, .java17])
    func jvmAtomicMethodEmitsAndExecutesJDKDescriptors(target: JVMTarget) throws {
        try withWorkspace { root in
            let exchange = target == .java8 ? "" : "println(longs.compareAndExchangeAt(0, 42L, 50L))"
            let source = """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import java.util.concurrent.atomic.AtomicReference
            import kotlin.concurrent.atomics.AtomicIntArray
            import kotlin.concurrent.atomics.AtomicLongArray

            fun main() {
                val ref = AtomicReference<String>("old")
                println(ref.getAndSet("new"))
                val ints = AtomicIntArray(1)
                ints.storeAt(0, 7)
                println(ints.compareAndSetAt(0, 7, 8))
                val longs = AtomicLongArray(1)
                longs.storeAt(0, 40L)
                println(longs.addAndFetchAt(0, 2L))
                \(exchange)
            }
            """
            let compilation = try compile(source, root: root, mode: .jvmClass, jvmTarget: target)
            try #require(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let classes = root.appendingPathComponent("classes").path
            let bytecode = try javap(["-classpath", classes, "-c", "HelloKt"])
            try #require(bytecode.exitCode == 0, "\(bytecode.stderr)")
            let owner = "java/util/concurrent/atomic/"
            #expect(bytecode.stdout.contains(owner + "AtomicReference.getAndSet:(Ljava/lang/Object;)Ljava/lang/Object;"))
            #expect(bytecode.stdout.contains(owner + "AtomicIntegerArray.set:(II)V"))
            #expect(bytecode.stdout.contains(owner + "AtomicIntegerArray.compareAndSet:(III)Z"))
            #expect(bytecode.stdout.contains(owner + "AtomicLongArray.addAndGet:(IJ)J"))
            #expect(bytecode.stdout.contains(owner + "AtomicLongArray.\"<init>\":(I)V"))
            #expect(!bytecode.stdout.contains("kk_atomic_long_array_create"))
            #expect(bytecode.stdout.contains(owner + "AtomicLongArray.compareAndExchange:(IJJ)J") == (target != .java8))

            let execution = try java(["-cp", classes, "HelloKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == (target == .java8 ? "old\ntrue\n42\n" : "old\ntrue\n42\n42\n"))
        }
    }

    @Test
    func jvmAtomicMethodDoesNotLowerCompareAndExchangeAtOnJava8() throws {
        try withWorkspace { root in
            let source = """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicLongArray

            fun exchange(longs: AtomicLongArray): Long = longs.compareAndExchangeAt(0, 42L, 50L)
            """
            let compilation = try compile(source, root: root, mode: .jvmClass, jvmTarget: .java8)
            #expect(compilation.0 != 0)
            #expect(compilation.1.contains { $0.message.contains("compareAndExchangeAt") })
        }
    }
}
#endif
