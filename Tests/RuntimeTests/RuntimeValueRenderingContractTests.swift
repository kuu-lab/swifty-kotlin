#if canImport(Testing)
@testable import Runtime
import Testing

@Suite
struct RuntimeFunctionStringTests {
    @Test func absentInlineFunctionMetadataDoesNotChangeZeroRendering() {
        let source = 0x1081_003
        defer { removeRuntimeObjectMetadata(forObjectKey: UInt(bitPattern: source)) }
        let text = Int(bitPattern: runtimeMakeStringPointer("kotlin.Function1"))
        __kk_function_set_description(0, text, 1)
        #expect(runtimeFunctionDescription(0) == nil)
        #expect(runtimeElementToString(0) == "0")
        __kk_function_set_description(source, text, 1)
        __kk_function_copy_description(source, 0)
        #expect(runtimeFunctionDescription(0) == nil)
        #expect(runtimeElementToString(0) == "0")
        #expect(runtimeElementToString(source) == "kotlin.Function1@1081003")
    }

    @Test func rawFunctionUsesRegisteredSignatureInAllRenderers() {
        let raw = 0x1081_001
        defer { removeRuntimeObjectMetadata(forObjectKey: UInt(bitPattern: raw)) }
        let text = "fun top(): kotlin.Int"
        __kk_function_set_description(raw, Int(bitPattern: runtimeMakeStringPointer(text)), 0)
        #expect(runtimeElementToString(raw) == text)
        #expect(extractString(from: kk_any_to_string(raw, 0)) == text)
        let list = registerRuntimeObject(RuntimeListBox(elements: [raw]))
        #expect(runtimeElementToString(list) == "[\(text)]")
    }

    @Test func lambdaIdentityIsNonemptyAndStable() {
        let raw = 0x1081_002
        defer { removeRuntimeObjectMetadata(forObjectKey: UInt(bitPattern: raw)) }
        __kk_function_set_description(raw, Int(bitPattern: runtimeMakeStringPointer("kotlin.Function0")), 1)
        let text = runtimeElementToString(raw)
        #expect(text == "kotlin.Function0@1081002")
        #expect(extractString(from: kk_any_to_string(raw, 0)) == text)
    }

    @Test func signedIntTagWinsOverFunctionDescriptionCollision() {
        let raw = 902_000_000
        defer { removeRuntimeObjectMetadata(forObjectKey: UInt(bitPattern: raw)) }
        __kk_function_set_description(raw, runtimeMakeStringRaw("compareAndExchangeField"), 0)
        #expect(extractString(from: kk_any_to_string(raw, 1)) == "compareAndExchangeField")
        #expect(extractString(from: kk_any_to_string(raw, 14)) == "902000000")
        #expect(extractString(from: kk_any_to_string(runtimeNullSentinelInt, 14)) == "null")
        #expect(extractString(from: kk_any_to_string(Int(Int32.min), 14)) == "-2147483648")
        #expect(kk_unbox_bool(kk_any_equals(runtimeNullSentinelInt, 14, 0, 14)) == 0)
        #expect(kk_unbox_bool(kk_any_equals(runtimeNullSentinelInt, 14, runtimeNullSentinelInt, 14)) == 1)
    }

    @Test func capturingFunctionBoxUsesIdentityWithoutCompilerMetadata() {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 1, closureRaw: 0, arity: 2))
        #expect(runtimeElementToString(raw).hasPrefix("kotlin.Function2@"))
        #expect(runtimeElementToString(7) == "7")
        #expect(runtimeElementToString(runtimeNullSentinelInt) == "null")
    }

    @Test func erasedBoundaryWrapperPreservesSignatureAndIdentity() {
        let source = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 1, closureRaw: 0, arity: 0))
        let wrapper = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 2, closureRaw: 0, arity: 0))
        __kk_function_copy_description(source, wrapper)
        #expect(runtimeElementToString(wrapper) == runtimeElementToString(source))
        let text = "fun top(): kotlin.Int"
        __kk_function_set_description(source, Int(bitPattern: runtimeMakeStringPointer(text)), 0)
        __kk_function_copy_description(source, wrapper)
        #expect(runtimeElementToString(wrapper) == text)
    }

    @Test func objectMetadataRemovalClearsFunctionDescription() {
        let raw = registerRuntimeObject(RuntimeFunctionValueBox(fnPtr: 1, closureRaw: 0, arity: 1))
        __kk_function_set_description(raw, Int(bitPattern: runtimeMakeStringPointer("fun f(): kotlin.Int")), 0)
        #expect(runtimeElementToString(raw) == "fun f(): kotlin.Int")
        removeRuntimeObjectMetadata(forObjectKey: UInt(bitPattern: raw))
        #expect(runtimeElementToString(raw).hasPrefix("kotlin.Function1@"))
    }

    // KUU-3947: accessor-backed KProperty wrappers are plain object boxes —
    // without a description println rendered `<object 0x…>`; the pinned
    // `val pkg.Owner.name: kotlin.T` text must win instead.
    @Test func propertyRefWrapperPrintsCompilerDescription() {
        let raw = kk_object_new(1, 0x51_44)
        defer { removeRuntimeObjectMetadata(forObjectKey: UInt(bitPattern: raw)) }
        _ = kk_callable_ref_tag_kproperty(
            raw,
            runtimeMakeStringRaw("prop"),
            runtimeMakeStringRaw("kotlin.Int"),
            1
        )
        #expect(runtimeRenderAnyForPrint(raw).hasPrefix("<object "))
        let text = "val pkg.C.prop: kotlin.Int"
        __kk_function_set_description(raw, runtimeMakeStringRaw(text), 0)
        #expect(runtimeRenderAnyForPrint(raw) == text)
        #expect(extractString(from: kk_any_to_string(raw, 0)) == text)
    }
}

@Suite
struct RuntimePanicTests {
    @Test
    func testRuntimePanicMessageIncludesDiagnosticCodeAndPayload() {
        let message = "panic payload"
        let rendered = message.withCString { cstr in
            runtimePanicMessage(fromCString: cstr)
        }
        #expect(rendered.contains(runtimePanicDiagnosticCode))
        #expect(rendered.contains(message))
    }

    @Test
    func testRuntimeStructuredPanicMessageIncludesDiagnosticCodeAndPayload() {
        let payload = "structured panic payload"
        let rendered = runtimeStructuredPanicMessage(payload)
        #expect(rendered.contains(runtimePanicDiagnosticCode))
        #expect(rendered.contains(payload))
        #expect(rendered.hasPrefix("KSwiftK panic ["))
    }
}
#endif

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

import Testing
@testable import Runtime

@Suite(.runtimeIsolation(.gcOnly))
struct RuntimeUIntSignedBackingRenderingTests {
    @Test(arguments: [-1, -2_147_483_648, 0, 2_147_483_647])
    func rendersSignedBackingAsUInt(value: Int) {
        let expected = String(UInt32(truncatingIfNeeded: value))
        #expect(extractString(from: kk_any_to_string(value, 9)) == expected)
        #expect(extractString(from: kk_any_to_string(value, 1)) == String(value))
        let objectRaw = registerRuntimeObject(RuntimeIntBox(value, anyFallbackTag: 9))
        #expect(runtimeRenderAnyForPrint(objectRaw) == expected)
        for boxed in [kk_box_uint(value), kk_box_uint_static(value)] {
            #expect(runtimeElementToString(boxed) == expected)
            #expect(extractString(from: kk_any_to_string(boxed, 1)) == expected)
            #expect(extractString(from: kk_any_to_string(boxed, 9)) == expected)
            #expect(kk_any_hashCode(boxed, 1) == value)
            #expect(kk_unbox_int_static(boxed) == value)
        }
    }

    @Test func nullableUIntRetainsNull() {
        #expect(extractString(from: kk_any_to_string(runtimeNullSentinelInt, 9)) == "null")
        #expect(kk_box_uint(runtimeNullSentinelInt) == runtimeNullSentinelInt)
        #expect(kk_box_uint_static(runtimeNullSentinelInt) == runtimeNullSentinelInt)
    }
}
