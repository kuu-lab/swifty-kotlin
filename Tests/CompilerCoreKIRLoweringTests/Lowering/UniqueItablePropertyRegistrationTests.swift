@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct UniqueItablePropertyRegistrationTests {
    private struct Slot: Hashable {
        let interfaceIndex: Int64
        let methodIndex: Int64
    }

    @Test
    func concretePropertiesRegisterOnceInEachAllocation() throws {
        try assertUniqueRegistration(source: """
        interface Value {
            var n: Int
            val doubled: Int
        }
        class Outer(val base: Int) {
            inner class Inner(override var n: Int) : Value {
                override val doubled: Int get() = n + base
            }
        }
        data class Data(override var n: Int) : Value {
            override val doubled: Int get() = n * 2
        }
        fun readAndWrite(x: Value): Int { x.n = x.n + 1; return x.doubled }
        fun inner(x: Int): Value = Outer(10).Inner(x)
        fun copyData(x: Data): Value = x.copy(n = 3)
        fun newData(x: Int): Value = Data(x)
        """, expectedSlots: [
            Slot(interfaceIndex: 0, methodIndex: 0),
            Slot(interfaceIndex: 0, methodIndex: 1),
            Slot(interfaceIndex: 0, methodIndex: 2)
        ])
    }

    @Test
    func genericBridgesDefaultGetterAndOrdinaryMethodRetainTheirSlots() throws {
        try assertUniqueRegistration(source: """
        interface Box<T> { var value: T; fun marker(): Int }
        interface Letter { val text: String; val inherited: Int get() = 7 }
        class Outer(private val seed: Int) {
            inner class Inner(override var value: String) : Box<String>, Letter {
                override val text: String get() = value
                override fun marker(): Int = seed
            }
        }
        data class Data(override var value: String) : Box<String>, Letter {
            override val text: String get() = value
            override fun marker(): Int = 10
        }
        fun inner(s: String): Box<String> = Outer(3).Inner(s)
        fun copyData(x: Data): Box<String> = x.copy(value = "copy")
        fun newData(s: String): Box<String> = Data(s)
        fun readWrite(x: Box<String>): String { x.value = "ok"; return x.value }
        class Plain(val n: Int)
        fun withoutInterfaces(n: Int): Plain = Plain(n)
        """, expectedSlots: [
            Slot(interfaceIndex: 0, methodIndex: 0),
            Slot(interfaceIndex: 0, methodIndex: 1),
            Slot(interfaceIndex: 1, methodIndex: 0),
            Slot(interfaceIndex: 1, methodIndex: 1),
            Slot(interfaceIndex: 0, methodIndex: 2)
        ])
    }

    private func assertUniqueRegistration(source: String, expectedSlots: [Slot]) throws {
        let context = try loweringContext(from: source, includeStdlib: false)
        let module = try #require(context.kir)
        let functions = findAllKIRFunctions(in: module)
        let register = context.interner.intern("kk_object_register_itable_method")
        var allocationNames: [String] = []
        for function in functions {
            var constants: [KIRExprID: KIRExprKind] = [:]
            var slots: [Slot] = []
            var targets: [SymbolID] = []
            for instruction in function.body {
                if case let .constValue(result, value) = instruction {
                    constants[result] = value
                }
                guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction,
                      callee == register
                else { continue }
                try #require(arguments.count == 4)
                guard case let .intLiteral(interfaceIndex)? = constants[arguments[1]],
                      case let .intLiteral(methodIndex)? = constants[arguments[2]],
                      case let .symbolRef(target)? = constants[arguments[3]]
                else {
                    Issue.record("Expected exact slot and function operands")
                    continue
                }
                slots.append(Slot(interfaceIndex: interfaceIndex, methodIndex: methodIndex))
                targets.append(target)
            }
            guard !slots.isEmpty else { continue }
            let name = context.interner.resolve(function.name)
            allocationNames.append(name)
            #expect(slots == expectedSlots, "\(name): \(slots)")
            #expect(Set(targets).count == expectedSlots.count)
        }
        #expect(allocationNames.count == 5)
        #expect(allocationNames.contains("inner"))
        #expect(allocationNames.contains("newData"))
        #expect(allocationNames.contains("copy"))
        #expect(allocationNames.filter { $0.hasPrefix("__kconstructor_callable_") }.count == 2)
        #expect(!allocationNames.contains("withoutInterfaces"))
    }
}
