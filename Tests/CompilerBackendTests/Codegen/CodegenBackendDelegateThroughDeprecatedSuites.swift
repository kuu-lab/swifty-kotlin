#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendDelegateHandleReceiverTests {
    @Test
    func delegatedGetAndSetUseOwnerStorageWithoutStdlib() throws {
        let source = """
        class MutableDelegate(private var current: Int) {
            operator fun getValue(thisRef: Any?, property: Any?): Int = current
            operator fun setValue(thisRef: Any?, property: Any?, value: Int) { current = value }
        }

        var topLevelValue: Int by MutableDelegate(1)
        object Singleton { var value: Int by MutableDelegate(2) }
        class Holder(initial: Int) { var value: Int by MutableDelegate(initial) }

        fun requireValue(condition: Boolean) {
            if (!condition) {
                val failure: Any? = null
                failure!!
            }
        }

        fun main() {
            val first = Holder(3)
            val second = Holder(4)
            first.value = 5
            second.value = 6
            requireValue(first.value == 5 && second.value == 6)

            topLevelValue = 7
            requireValue(topLevelValue == 7)
            Singleton.value = 8
            requireValue(Singleton.value == 8)

            val firstObject = object { var value: Int by MutableDelegate(9) }
            val secondObject = object { var value: Int by MutableDelegate(10) }
            firstObject.value = 11
            secondObject.value = 12
            requireValue(firstObject.value == 11 && secondObject.value == 12)
        }
        """

        do {
            let optLevel = TestOptimization.defaultLevel
            try assertKotlinOutput(
                source,
                moduleName: "DelegateHandleReceiverO\(optLevel.rawValue)",
                expected: "",
                optLevel: optLevel,
                includeStdlib: false,
                allowDefaultStdlibLibrary: false,
                prepareTestStdlibCache: false
            )
        }
    }
}

@Suite
struct CodegenBackendDeprecatedStringCharTests {

    @Test
    func testDeprecatedStringAndCharMembersRemainCallable() throws {
        let source = """
        fun main() {
            println("ABC".decapitalize())
            println("abc".decapitalize())
            println("".decapitalize())
            println('a'.inc())
            println('z'.dec())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "DeprecatedStringCharMembers",
            expected: "aBC\nabc\n\nb\ny\n"
        )
    }
}
#endif
