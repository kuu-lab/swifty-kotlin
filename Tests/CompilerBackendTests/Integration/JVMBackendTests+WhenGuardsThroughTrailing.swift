#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func whenConditionListAcceptsTrailingComma() throws {
        let source = #"""
        enum class Direction { North, South, East, West }

        fun axis(direction: Direction): String = when (direction) {
            Direction.North,
            Direction.South,
            -> "vertical"
            Direction.East, Direction.West, -> "horizontal"
        }

        fun parity(value: Int): String = when {
            value % 2 == 0,
            -> "even"
            else -> "odd"
        }

        fun main() { println(axis(Direction.South) + " " + axis(Direction.West) + " " + parity(3)) }
        """#
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "vertical horizontal odd\n", classpath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
