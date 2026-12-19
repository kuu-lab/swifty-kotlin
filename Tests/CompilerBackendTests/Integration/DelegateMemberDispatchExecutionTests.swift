@testable import CompilerCore
import Testing

@Suite
struct DelegateMemberDispatchExecutionTests {
    @Test
    func getterAndSetterUseTheSelectedImplementation() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = """
        class Cell(var number: Int)

        class DirectHost(val bias: Int) {
            operator fun Cell.getValue(owner: DirectHost, property: Any?): Int =
                if (property == null) -1 else number + bias + owner.bias
            operator fun Cell.setValue(owner: DirectHost, property: Any?, value: Int) {
                number = if (property == null) -1 else value + bias + owner.bias
            }
            var item by Cell(1)
        }

        open class VirtualHost(val bias: Int) {
            open operator fun Cell.getValue(owner: VirtualHost, property: Any?): Int = -2
            open operator fun Cell.setValue(owner: VirtualHost, property: Any?, value: Int) {
                number = -2
            }
            var item by Cell(2)
        }

        class DerivedHost : VirtualHost(20) {
            override fun Cell.getValue(owner: VirtualHost, property: Any?): Int =
                if (property == null) -3 else number + bias + owner.bias
            override fun Cell.setValue(owner: VirtualHost, property: Any?, value: Int) {
                number = if (property == null) -3 else value + bias + owner.bias
            }
        }

        interface Convention {
            operator fun getValue(owner: Any?, property: Any?): Int
            operator fun setValue(owner: Any?, property: Any?, value: Int)
        }

        class Implementation(var number: Int) : Convention {
            override fun getValue(owner: Any?, property: Any?): Int =
                if (owner != null || property == null) -4 else number
            override fun setValue(owner: Any?, property: Any?, value: Int) {
                number = if (owner != null || property == null) -4 else value + 30
            }
        }

        fun makeConvention(): Convention = Implementation(3)

        fun capturedOperators(seed: Int, scale: Int) {
            operator fun Cell.getValue(owner: Any?, property: Any?): Int =
                if (owner != null || property == null) -5 else number * scale + seed
            operator fun Cell.setValue(owner: Any?, property: Any?, value: Int) {
                number = if (owner != null || property == null) -5 else (value + seed) * scale
            }
            var item by Cell(4)
            println(item)
            item = 8
            println(item)
        }

        fun main() {
            val direct = DirectHost(10)
            println(direct.item)
            direct.item = 4
            println(direct.item)

            val virtual: VirtualHost = DerivedHost()
            println(virtual.item)
            virtual.item = 5
            println(virtual.item)

            var viaInterface by makeConvention()
            println(viaInterface)
            viaInterface = 6
            println(viaInterface)

            capturedOperators(7, 3)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "DelegateMemberDispatch",
            expected: "21\n44\n42\n85\n3\n36\n19\n142\n",
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
    }
}
