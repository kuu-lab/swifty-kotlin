#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func indexedArrayOperatorsPreserveResolvedGetSetAndEvaluationOrder(mode: EmitMode) throws {
        let source = """
        data class Point(val x: Int, val y: Int)
        class Notification
        val data = arrayOf(charArrayOf('O'))
        operator fun Array<CharArray>.set(at: Point, c: Char) {
            print("S"); this[at.y][at.x] = c
        }
        operator inline fun Array<CharArray>.get(at: Point): Char {
            print("T"); return this[at.y][at.x]
        }
        operator fun Array<CharArray>.get(at: Notification) { print("U") }
        fun grid(): Array<CharArray> { print("G"); return data }
        fun point(): Point { print("P"); return Point(0, 0) }
        fun value(): Char { print("V"); return '.' }
        fun main() {
            grid()[point()] = value(); println(data[0][0])
            println(grid()[point()])
            grid().set(point(), value()); println(data[0][0])
            println(grid().get(point()))
            data[0][0] = '#'; println(data[0][0])
            val ints = intArrayOf(1); ints[0] = 7; println(ints[0])
            data[Notification()]; println(); data.get(Notification()); println()
        }
        """
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: "GPVS.\nGPT.\nGPVS.\nGPT.\n#\n7\nU\nU\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
