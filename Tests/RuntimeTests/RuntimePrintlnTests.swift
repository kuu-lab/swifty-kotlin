@testable import Runtime
import Foundation
import Testing

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

@Suite(.serialized, .runtimeIsolation(.gcOnly))
struct RuntimePrintlnTests {
    private func capturePrintln(fileDescriptor: Int32 = STDOUT_FILENO, trimOutput: Bool = true, _ block: () -> Void) -> String {
        let pipe = Pipe()
        let savedFD = dup(fileDescriptor)
        fflush(nil)
        dup2(pipe.fileHandleForWriting.fileDescriptor, fileDescriptor)
        block()
        fflush(nil)
        dup2(savedFD, fileDescriptor)
        close(savedFD)
        pipe.fileHandleForWriting.closeFile()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        return trimOutput ? text.trimmingCharacters(in: .whitespacesAndNewlines) : text
    }

    @Test func consoleBridgesReplaceIsolatedSurrogates() {
        let value = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits(
            [0xD800, 0xD83C, 0xDF1F, 0xDC00, 0xFFFD]
        ))
        #expect(capturePrintln { __kk_print_raw(value) } == "?🌟?\u{FFFD}")
        #expect(capturePrintln { __kk_println_raw(value) } == "?🌟?\u{FFFD}")
        #expect(capturePrintln(fileDescriptor: STDERR_FILENO) {
            _ = __kk_printStderr(value)
        } == "?🌟?\u{FFFD}")
        #expect(runtimeStringUTF16CodeUnits(value) == [0xD800, 0xD83C, 0xDF1F, 0xDC00, 0xFFFD])
    }

    @Test func printAndPrintlnPreserveExactTerminatorsAndWhitespace() {
        let isolated = runtimeMakeStringRaw(runtimeKotlinStringFromUTF16CodeUnits([0xD800]))
        let output = capturePrintln(trimOutput: false) {
            __kk_print_raw(runtimeString(" a "))
            __kk_println_raw(runtimeString(" b "))
            __kk_println_raw(runtimeString(""))
            __kk_print_raw(runtimeNullSentinelInt)
            __kk_println_raw(isolated)
            __kk_print_raw(runtimeString(" trailing "))
        }
        #expect(Array(output.utf8) == Array(" a  b \n\nnull?\n trailing ".utf8))
        #expect(runtimeStringUTF16CodeUnits(isolated) == [0xD800])
    }

    @Test func printRawWritesStringWithoutNewline() {
        let output = capturePrintln {
            __kk_print_raw(runtimeString("hello"))
            __kk_print_raw(runtimeString(" "))
            __kk_print_raw(runtimeString("world"))
            __kk_print_raw(runtimeString("\n"))
        }
        #expect(output == "hello world")
    }

    @Test func printRawNullSentinelPrintsNull() {
        let output = capturePrintln {
            __kk_print_raw(runtimeNullSentinelInt)
            __kk_print_raw(runtimeString("\n"))
        }
        #expect(output == "null")
    }

    @Test func printRawEmptyStringPrintsNothing() {
        let output = capturePrintln {
            __kk_print_raw(runtimeString(""))
            __kk_print_raw(runtimeString("\n"))
        }
        #expect(output == "")
    }
}
