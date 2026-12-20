#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func intArraySliceArrayExposesJavaFacade() throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = """
            public final class SliceArrayConsumer {
                public static void main(String[] args) {
                    int[] values = new int[] {1, 2, 3};
                    System.out.println(java.util.Arrays.toString(
                        kotlin.collections.ArraysKt.sliceArray(values, new kotlin.ranges.IntRange(1, 2))));
                    System.out.println(java.util.Arrays.toString(
                        kotlin.collections.ArraysKt.sliceArray(values, new kotlin.ranges.IntRange(2, 1))));
                    try {
                        kotlin.collections.ArraysKt.sliceArray(values, new kotlin.ranges.IntRange(0, 3));
                        System.out.println("past-end:accepted");
                    } catch (IndexOutOfBoundsException error) {
                        System.out.println("past-end:rejected");
                    }
                }
            }
            """
            let consumer = root.appendingPathComponent("SliceArrayConsumer.java")
            try source.write(to: consumer, atomically: true, encoding: .utf8)
            _ = try jvmTool("javac", ["--release", "8", "-cp", library.path, consumer.path], root: root)
            let execution = try java(["-cp", root.path + ":" + library.path, "SliceArrayConsumer"])
            #expect(execution.stdout == "[2, 3]\n[]\npast-end:rejected\n")
            #expect(execution.stderr.isEmpty)
        }
    }

    @Test
    func intArraySliceArrayRejectsNonRangeArgument() throws {
        try assertJVMDiagnostics("fun main() { intArrayOf(1, 2, 3).sliceArray(1) }", severity: .error)
    }
}
#endif
