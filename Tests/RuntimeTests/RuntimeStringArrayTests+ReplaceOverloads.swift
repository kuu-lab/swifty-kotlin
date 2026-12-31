#if canImport(Testing)
@testable import Runtime
import Testing
import Foundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Darwin)
    import Darwin
#endif

extension RuntimeStringArrayTests {
    // replace(oldChar,newChar) / replace(oldValue,newValue,ignoreCase)
    // / replace(oldChar,newChar,ignoreCase) are bundled Kotlin source; their
    // flat runtime bridges and direct tests were removed. Coverage now lives
    // in Tests/SharedFixtures/Kotlin via diff_kotlinc.sh.

    @Test
    func testStringToIntSuccessAndFailure() {
        var thrown = 0
        withRuntimeTestRegisteredFlatString("42") { data, length, byteCount, hash in
            let value = __kk_string_toInt_flat(data, length, byteCount, hash, &thrown)
            #expect(thrown == 0)
            #expect(value == 42)
        }

        withRuntimeTestRegisteredFlatString("4x") { data, length, byteCount, hash in
            _ = __kk_string_toInt_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("NumberFormatException"))
    }

    @Test
    func testStringToIntRadixThrowsOnInvalidRadix() {
        var thrown = 0

        withRuntimeTestRegisteredFlatString("10") { data, length, byteCount, hash in
            _ = __kk_string_toInt_radix_flat(data, length, byteCount, hash, 1, &thrown)
        }

        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("IllegalArgumentException"))
    }

    @Test
    func testStringToIntOrNullRadixSuccessAndInvalidInput() {
        var thrown = 0

        withRuntimeTestRegisteredFlatString("ff") { data, length, byteCount, hash in
            #expect(__kk_string_toIntOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == 255)
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("xz") { data, length, byteCount, hash in
            #expect(__kk_string_toIntOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func testStringToIntOrNullRadixThrowsOnInvalidRadix() {
        var thrown = 0

        let result = withRuntimeTestRegisteredFlatString("10") { data, length, byteCount, hash in
            __kk_string_toIntOrNull_radix_flat(data, length, byteCount, hash, 1, &thrown)
        }

        #expect(result == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("IllegalArgumentException"))
    }

    @Test
    func testStringToUByteOrNullRadixSuccessAndInvalidInput() {
        var thrown = 0

        withRuntimeTestRegisteredFlatString("ff") { data, length, byteCount, hash in
            #expect(__kk_string_toUByteOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == 255)
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("100") { data, length, byteCount, hash in
            #expect(__kk_string_toUByteOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("xz") { data, length, byteCount, hash in
            #expect(__kk_string_toUByteOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func testStringToUByteOrNullRadixThrowsOnInvalidRadix() {
        var thrown = 0

        let result = withRuntimeTestRegisteredFlatString("10") { data, length, byteCount, hash in
            __kk_string_toUByteOrNull_radix_flat(data, length, byteCount, hash, 1, &thrown)
        }

        #expect(result == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("IllegalArgumentException"))
    }

    @Test
    func testStringToUShortOrNullRadixSuccessAndInvalidInput() {
        var thrown = 0

        withRuntimeTestRegisteredFlatString("ffff") { data, length, byteCount, hash in
            #expect(__kk_string_toUShortOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == Int(UInt16.max))
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("10000") { data, length, byteCount, hash in
            #expect(__kk_string_toUShortOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("xz") { data, length, byteCount, hash in
            #expect(__kk_string_toUShortOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func testStringToUShortOrNullRadixThrowsOnInvalidRadix() {
        var thrown = 0

        let result = withRuntimeTestRegisteredFlatString("10") { data, length, byteCount, hash in
            __kk_string_toUShortOrNull_radix_flat(data, length, byteCount, hash, 1, &thrown)
        }

        #expect(result == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("IllegalArgumentException"))
    }

    @Test
    func testStringToUIntOrNullRadixSuccessAndInvalidInput() {
        var thrown = 0

        withRuntimeTestRegisteredFlatString("ffffffff") { data, length, byteCount, hash in
            #expect(__kk_string_toUIntOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == Int(UInt32.max))
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("100000000") { data, length, byteCount, hash in
            #expect(__kk_string_toUIntOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("xz") { data, length, byteCount, hash in
            #expect(__kk_string_toUIntOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func testStringToUIntOrNullRadixThrowsOnInvalidRadix() {
        var thrown = 0

        let result = withRuntimeTestRegisteredFlatString("10") { data, length, byteCount, hash in
            __kk_string_toUIntOrNull_radix_flat(data, length, byteCount, hash, 1, &thrown)
        }

        #expect(result == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("IllegalArgumentException"))
    }

    @Test
    func testStringToULongOrNullRadixSuccessAndInvalidInput() {
        var thrown = 0

        withRuntimeTestRegisteredFlatString("ffffffffffffffff") { data, length, byteCount, hash in
            #expect(kk_unbox_ulong(__kk_string_toULongOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown)) == Int(bitPattern: UInt(truncatingIfNeeded: UInt64.max)))
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("10000000000000000") { data, length, byteCount, hash in
            #expect(__kk_string_toULongOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
        withRuntimeTestRegisteredFlatString("xz") { data, length, byteCount, hash in
            #expect(__kk_string_toULongOrNull_radix_flat(data, length, byteCount, hash, 16, &thrown) == runtimeNullSentinelInt)
            #expect(thrown == 0)
        }
    }

    @Test
    func testStringToULongOrNullRadixThrowsOnInvalidRadix() {
        var thrown = 0

        let result = withRuntimeTestRegisteredFlatString("10") { data, length, byteCount, hash in
            __kk_string_toULongOrNull_radix_flat(data, length, byteCount, hash, 1, &thrown)
        }

        #expect(result == runtimeNullSentinelInt)
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("IllegalArgumentException"))
    }

    @Test
    func testStringToDoubleParsesSpecialValuesAndThrowsOnInvalidInput() {
        var thrown = 0
        let parsed = withRuntimeTestRegisteredFlatString("  -Infinity ") { data, length, byteCount, hash in
            __kk_string_toDouble_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown == 0)
        #expect(doubleFromRuntimeBits(parsed) == -.infinity)

        let nanRaw = withRuntimeTestRegisteredFlatString("NaN") { data, length, byteCount, hash in
            __kk_string_toDouble_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown == 0)
        #expect(doubleFromRuntimeBits(nanRaw).isNaN)

        withRuntimeTestRegisteredFlatString("nope") { data, length, byteCount, hash in
            _ = __kk_string_toDouble_flat(data, length, byteCount, hash, &thrown)
        }
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("NumberFormatException"))
    }

    @Test
    func testStringToDoubleParsesKotlinFloatingLiterals() {
        var thrown = 0
        let cases: [(String, Double)] = [
            ("1.", 1.0),
            (".5", 0.5),
            ("1e3", 1_000.0),
            ("1.0d", 1.0),
            ("+6.25F", 6.25),
            ("0x1.8p1", 3.0),
        ]

        for (source, expected) in cases {
            let raw = __kk_string_toDouble(rawFromRuntimeString(source), &thrown)
            #expect(thrown == 0, "Expected \(source) to parse")
            #expect(abs(doubleFromRuntimeBits(raw) - expected) <= 1e-12)
        }
    }

    @Test
    func testStringToDoubleRejectsSwiftOnlySpellings() {
        var thrown = 0

        _ = __kk_string_toDouble(rawFromRuntimeString("nan"), &thrown)
        #expect(thrown != 0)
        let thrownOutput = capturePrintln { kk_println_any(UnsafeMutableRawPointer(bitPattern: thrown)) }
        #expect(thrownOutput.contains("NumberFormatException"))

        let parsedInf = withRuntimeTestRegisteredFlatString("inf") { data, length, byteCount, hash in
            __kk_string_toDoubleOrNull_flat(data, length, byteCount, hash)
        }
        #expect(parsedInf == runtimeNullSentinelInt)

        let parsed = withRuntimeTestRegisteredFlatString("0x1p2D") { data, length, byteCount, hash in
            __kk_string_toDoubleOrNull_flat(data, length, byteCount, hash)
        }
        #expect(parsed != runtimeNullSentinelInt)
        #expect(abs(doubleFromRuntimeBits(kk_unbox_double(parsed)) - 4.0) <= 1e-12)
    }

    @Test
    func testStringToFloatParsesKotlinFloatingLiteralsAndRejectsSwiftOnlySpellings() {
        var thrown = 0
        let cases: [(String, Float)] = [
            ("1.", 1.0),
            (".5", 0.5),
            ("1e3", 1_000.0),
            ("1.0d", 1.0),
            ("+6.25F", 6.25),
            ("0x1.8p1", 3.0),
        ]

        for (source, expected) in cases {
            thrown = 0
            let raw = __kk_string_toFloat(rawFromRuntimeString(source), &thrown)
            #expect(thrown == 0, "Expected \(source) to parse")
            #expect(abs(floatFromRuntimeBits(raw) - expected) <= 1e-6)
        }

        let specialCases: [(String, Float)] = [
            ("NaN", .nan),
            ("Infinity", .infinity),
            ("+Infinity", .infinity),
            ("-Infinity", -.infinity),
        ]
        for (source, expected) in specialCases {
            let raw = __kk_string_toFloatOrNull(rawFromRuntimeString(source))
            #expect(raw != runtimeNullSentinelInt, "Expected \(source) to parse")
            let parsed = floatFromRuntimeBits(kk_unbox_float(raw))
            if expected.isNaN {
                #expect(parsed.isNaN)
            } else {
                #expect(parsed == expected)
            }
        }

        for source in ["inf", "nan", "infinity", "-nan", "INFINITY"] {
            #expect(
                __kk_string_toFloatOrNull(rawFromRuntimeString(source)) == runtimeNullSentinelInt,
                "Expected \(source) to be rejected by toFloatOrNull"
            )

            thrown = 0
            _ = __kk_string_toFloat(rawFromRuntimeString(source), &thrown)
            #expect(thrown != 0, "Expected \(source) to be rejected by toFloat")
        }
    }

    private func expectFormatError(
        _ template: String,
        _ arguments: [Int],
        _ kind: String,
        expectedMessage: String? = nil
    ) {
        let args = makeRuntimeArray(arguments)
        for localized in [false, true] {
            var thrown = 0
            let result: String
            if localized {
                result = flatStringReturnValue(template, leadingIntArg: runtimeNullSentinelInt,
                    trailingIntArg: args, using: __kk_string_format_locale_flat, outThrown: &thrown)
            } else {
                result = flatStringReturnValue(template, intArg: args, using: __kk_string_format_flat, outThrown: &thrown)
            }
            #expect(result.isEmpty)
            let box = throwableBox(from: thrown)
            #expect(box?.exceptionFQName == "java.util.\(kind)", "\(template), localized=\(localized)")
            #expect(box?.exceptionHierarchyFQNames.contains("java.util.IllegalFormatException") == true)
            #expect(box?.exceptionHierarchyFQNames.contains("kotlin.IllegalArgumentException") == true)
            if let expectedMessage {
                #expect(box?.message == expectedMessage, "\(template), localized=\(localized)")
            }
        }
    }

    @Test
    func testStringFormatValidatesSpecifiersAndArguments() {
        let string = rawFromRuntimeString("s")
        expectFormatError("%.2x", [255], "IllegalFormatPrecisionException")
        expectFormatError("%d", [string], "IllegalFormatConversionException")
        expectFormatError("%s %s", [string], "MissingFormatArgumentException")
        expectFormatError("%+s", [string], "FormatFlagsConversionMismatchException")
        expectFormatError("%05s", [string], "FormatFlagsConversionMismatchException")
        expectFormatError("%c", [string], "IllegalFormatConversionException")
        expectFormatError("%.2d", [5], "IllegalFormatPrecisionException")
        expectFormatError("%8.3d", [5], "IllegalFormatPrecisionException")
        expectFormatError("%q", [5], "UnknownFormatConversionException")
        expectFormatError("%--5s", [string], "DuplicateFormatFlagsException")
        expectFormatError("%-s", [string], "MissingFormatWidthException")
        expectFormatError("%+ d", [1], "IllegalFormatFlagsException")
        expectFormatError("%f", [kk_box_int(1)], "IllegalFormatConversionException")
        expectFormatError("%d", [kk_box_double(Int(bitPattern: UInt(1.0.bitPattern)))], "IllegalFormatConversionException")
        expectFormatError("%tQ", [string], "IllegalFormatConversionException")
        expectFormatError("%c", [-1], "IllegalFormatCodePointException")
        expectFormatError("%c", [0x110000], "IllegalFormatCodePointException")
        expectFormatError("%i", [1], "UnknownFormatConversionException")
        expectFormatError("%.s", [string], "UnknownFormatConversionException")
        expectFormatError("%", [], "UnknownFormatConversionException")
        expectFormatError("%5n", [], "IllegalFormatWidthException")
        expectFormatError("%+%", [], "IllegalFormatFlagsException")
        expectFormatError("%s %q", [], "UnknownFormatConversionException")
        for template in ["%0s", "%0c", "%0tQ"] {
            expectFormatError(template, [1], "FormatFlagsConversionMismatchException")
        }
        expectFormatError("%0%", [], "IllegalFormatFlagsException")
        expectFormatError("%-.2d", [1], "MissingFormatWidthException")
        expectFormatError("%#s", [], "MissingFormatArgumentException")
        expectFormatError("%#s", [string], "FormatFlagsConversionMismatchException")
        expectFormatError("%100000sX%d", [string, string], "IllegalFormatConversionException")
        expectFormatError("%100000sX%s", [string], "MissingFormatArgumentException")
        let null = makeRuntimeArray([runtimeNullSentinelInt])
        #expect(flatStringReturnValue("%.2f", intArg: null, using: __kk_string_format_flat) == "nu")
    }

    @Test
    func testStringFormatUnknownConversionReportsFirstLogicalUTF16Unit() {
        let args = makeRuntimeArray([rawFromRuntimeString("abc")])
        let suffixes: [[UInt16]] = [
            [0x00E9, 0x0301], [0x03A9, 0x0301], [0xD83D, 0xDE00],
            [0xD83C, 0xDDEF, 0xD83C, 0xDDF5],
            [0xD83D, 0xDC69, 0x200D, 0x2764, 0xFE0F, 0x200D, 0xD83D, 0xDC69],
            [0xD800], [0xDC00], [0xE800], [0xE000],
            [0xE800, 0xE000], [0xE000, 0x0301], [0xD801, 0xDC00],
            [0xD800, 0x41], [0xDC00, 0x0301], [0xE800, 0x0301],
            [0x71], [0x31], [],
        ]
        for suffix in suffixes {
            let template = runtimeKotlinStringFromUTF16CodeUnits([0x25] + suffix)
            let expected = Array("Conversion = '".utf16) + [suffix.first ?? 0x25] + [0x27]
            for localized in [false, true] {
                var thrown = 0
                if localized {
                    _ = flatStringReturnValue(template, leadingIntArg: runtimeNullSentinelInt,
                        trailingIntArg: args, using: __kk_string_format_locale_flat, outThrown: &thrown)
                } else {
                    _ = flatStringReturnValue(template, intArg: args, using: __kk_string_format_flat, outThrown: &thrown)
                }
                #expect(throwableBox(from: thrown)?.exceptionFQName == "java.util.UnknownFormatConversionException")
                if thrown != 0 {
                    #expect(runtimeStringUTF16CodeUnits(__kk_throwable_message(thrown)) == expected)
                }
            }
        }
    }

    /// KUU-4146: java.util.Formatter only accepts Byte/Short/Integer/Long for
    /// %d/%o/%x (and Byte/Short/Integer for %c). UByte/UShort/UInt share
    /// RuntimeIntBox with the signed types and used to slip through as
    /// "integral"; they must throw IllegalFormatConversionException just like
    /// ULong (RuntimeULongBox) already did. The JVM message is
    /// "<conversion> != <argument class name>"; %t* reports the suffix char.
    @Test
    func testStringFormatRejectsUnsignedTypesForIntegralConversions() {
        let ubyte = kk_box_ubyte(255)
        let ushort = kk_box_ushort(65_535)
        let uint = kk_box_uint(Int(UInt32.max))
        let ulong = kk_box_ulong_nonnull(-1)
        for template in ["%d", "%o", "%x", "%X", "%5d", "%08x", "%#x", "%#o", "%1$d"] {
            for (arg, name) in [(ubyte, "UByte"), (ushort, "UShort"), (uint, "UInt"), (ulong, "ULong")] {
                let conversion = template.last == "X" ? "x" : String(template.last!)
                expectFormatError(template, [arg], "IllegalFormatConversionException",
                    expectedMessage: "\(conversion) != kotlin.\(name)")
            }
        }
        // %c rejects boxed unsigned types too (JVM: c != kotlin.U*).
        for (arg, name) in [(ubyte, "UByte"), (ushort, "UShort"), (uint, "UInt"), (ulong, "ULong")] {
            expectFormatError("%c", [arg], "IllegalFormatConversionException",
                expectedMessage: "c != kotlin.\(name)")
        }
        // %t* reports the date-time suffix, not 't'.
        expectFormatError("%tQ", [uint], "IllegalFormatConversionException",
            expectedMessage: "Q != kotlin.UInt")
        // %s/%b/%h still accept unsigned arguments like the JVM does.
        let args = makeRuntimeArray([ubyte, ushort, uint, ulong])
        #expect(flatStringReturnValue("%s %s %s %s", intArg: args, using: __kk_string_format_flat)
            == "255 65535 4294967295 18446744073709551615")
        #expect(flatStringReturnValue("%b %h", intArg: makeRuntimeArray([uint, uint]),
            using: __kk_string_format_flat) == "true ffffffff")
    }

    /// KUU-4146: IllegalFormatConversionException on JVM reports
    /// "<conversion> != <Java class name>". Class names come from the boxed
    /// argument's Kotlin type identity (primitiveTypeBase / enum classID /
    /// nominal metadata).
    @Test
    func testStringFormatConversionExceptionReportsArgumentClassName() {
        let string = rawFromRuntimeString("s")
        expectFormatError("%d", [string], "IllegalFormatConversionException",
            expectedMessage: "d != java.lang.String")
        expectFormatError("%d", [kk_box_double(Int(bitPattern: UInt(1.0.bitPattern)))],
            "IllegalFormatConversionException", expectedMessage: "d != java.lang.Double")
        expectFormatError("%d", [kk_box_bool(1)], "IllegalFormatConversionException",
            expectedMessage: "d != java.lang.Boolean")
        expectFormatError("%d", [kk_box_char(122)],
            "IllegalFormatConversionException", expectedMessage: "d != java.lang.Character")
        expectFormatError("%c", [kk_box_long_nonnull(5)], "IllegalFormatConversionException",
            expectedMessage: "c != java.lang.Long")
        expectFormatError("%f", [kk_box_int(1)], "IllegalFormatConversionException",
            expectedMessage: "f != java.lang.Integer")
        expectFormatError("%tQ", [kk_box_int(0)], "IllegalFormatConversionException",
            expectedMessage: "Q != java.lang.Integer")
        expectFormatError("%d", [kk_box_unit(0)], "IllegalFormatConversionException",
            expectedMessage: "d != kotlin.Unit")
        let className = "sample.FormatOwner"
        let classID = runtimeStableNominalTypeID(fqName: className)
        _ = __kk_kclass_register_metadata(runtimeNominalTypeToken(classID),
            rawFromRuntimeString(className), rawFromRuntimeString("FormatOwner"), 0, 0, 0, 0, 0)
        let object = kk_object_new(0, Int(classID))
        let enumName = "sample.FormatEnum"
        let enumID = runtimeStableNominalTypeID(fqName: enumName)
        _ = __kk_kclass_register_metadata(runtimeNominalTypeToken(enumID),
            rawFromRuntimeString(enumName), rawFromRuntimeString("FormatEnum"), 0, 1 << 5, 0, 0, 0)
        let enumValue = kk_enum_box_ordinal(0, rawFromRuntimeString("FIRST"), Int(enumID))
        expectFormatError("%d", [object], "IllegalFormatConversionException",
            expectedMessage: "d != sample.FormatOwner")
        expectFormatError("%d", [enumValue], "IllegalFormatConversionException",
            expectedMessage: "d != sample.FormatEnum")
    }

    /// KUU-4150: the remaining java.util format-exception kinds report the
    /// JVM's message text byte-for-byte. DuplicateFormatFlagsException
    /// reports only the first repeated flag; IllegalFormatFlagsException and
    /// FormatFlagsConversionMismatchException use the JVM's canonical flag
    /// order ("-#+ 0,(<"); MissingFormatWidthException and
    /// MissingFormatArgumentException report FormatSpecifier.toString()
    /// (flags before the argument index, '%'/'n' drop the index); width and
    /// precision exceptions report the bare digits (Int.MIN_VALUE on
    /// parseInt overflow); UnknownFormatConversionException reports the
    /// conversion text — the first character after '%' for incomplete
    /// specifiers. %o's and %x's sign/parenthesis flags are per-argument
    /// checks in java.util.Formatter's integer printing path.
    @Test
    func testStringFormatExceptionMessagesMatchJVM() {
        let string = rawFromRuntimeString("s")
        expectFormatError("%--5s", [string], "DuplicateFormatFlagsException",
            expectedMessage: "Flags = '-'")
        expectFormatError("%00d", [5], "DuplicateFormatFlagsException",
            expectedMessage: "Flags = '0'")
        expectFormatError("%<<s", [string], "DuplicateFormatFlagsException",
            expectedMessage: "Flags = '<'")

        expectFormatError("%+ d", [5], "IllegalFormatFlagsException",
            expectedMessage: "Flags = '+ '")
        expectFormatError("%0%", [], "IllegalFormatFlagsException",
            expectedMessage: "Flags = '0'")
        expectFormatError("%,n", [], "IllegalFormatFlagsException",
            expectedMessage: "Flags = ','")
        expectFormatError("%- %", [], "IllegalFormatFlagsException",
            expectedMessage: "Flags = '- '")
        expectFormatError("%-+0 5d", [5], "IllegalFormatFlagsException",
            expectedMessage: "Flags = '-+ 0'")

        expectFormatError("%#s", [string], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = s, Flags = #")
        expectFormatError("%0s", [string], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = s, Flags = 0")
        expectFormatError("%(s", [string], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = s, Flags = (")
        expectFormatError("%#S", [string], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = s, Flags = #")
        expectFormatError("%#h", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = h, Flags = #")
        for conversion in ["b", "B", "h", "H"] {
            // The # error precedes both missing width and other bad flags.
            expectFormatError("%#-+\(conversion)", [5], "FormatFlagsConversionMismatchException",
                expectedMessage: "Conversion = \(conversion.lowercased()), Flags = #")
        }
        for conversion in ["o", "x", "X", "e", "E"] {
            expectFormatError("%,\(conversion)", [5], "FormatFlagsConversionMismatchException",
                expectedMessage: "Conversion = \(conversion.lowercased()), Flags = ,")
        }
        expectFormatError("%+b", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = b, Flags = +")
        expectFormatError("%0c", [65], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = c, Flags = 0")
        expectFormatError("%#d", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = d, Flags = #")
        expectFormatError("%,o", [8], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = o, Flags = ,")
        expectFormatError("%+o", [8], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = o, Flags = +")
        expectFormatError("% o", [8], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = o, Flags =  ")
        expectFormatError("%+x", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = x, Flags = +")
        expectFormatError("%(x", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = x, Flags = (")
        expectFormatError("% (x", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = x, Flags =  (")
        expectFormatError("%,e", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = e, Flags = ,")
        expectFormatError("%(a", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = a, Flags = (")
        expectFormatError("%#g", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = g, Flags = #")
        expectFormatError("%#tQ", [5], "FormatFlagsConversionMismatchException",
            expectedMessage: "Conversion = Q, Flags = #")

        expectFormatError("%-d", [5], "MissingFormatWidthException", expectedMessage: "%-d")
        expectFormatError("%-0f", [5], "MissingFormatWidthException", expectedMessage: "%-0f")
        expectFormatError("%-+d", [5], "MissingFormatWidthException", expectedMessage: "%-+d")
        expectFormatError("%0+d", [5], "MissingFormatWidthException", expectedMessage: "%+0d")
        expectFormatError("%0#d", [5], "MissingFormatWidthException", expectedMessage: "%#0d")
        expectFormatError("%-+,s", [5], "MissingFormatWidthException", expectedMessage: "%-+,s")
        expectFormatError("%-%", [], "MissingFormatWidthException", expectedMessage: "%-%")
        expectFormatError("%-.2d", [5], "MissingFormatWidthException", expectedMessage: "%-.2d")
        expectFormatError("%1$-s", [5], "MissingFormatWidthException", expectedMessage: "%-1$s")
        expectFormatError("%1$-%", [], "MissingFormatWidthException", expectedMessage: "%-%")

        expectFormatError("%5n", [], "IllegalFormatWidthException", expectedMessage: "5")
        expectFormatError("%,5n", [], "IllegalFormatWidthException", expectedMessage: "5")
        expectFormatError("%2147483648d", [5], "IllegalFormatWidthException",
            expectedMessage: "-2147483648")
        expectFormatError("%99999999999d", [5], "IllegalFormatWidthException",
            expectedMessage: "-2147483648")

        // Formatter's argument indexes, widths, and precisions accept
        // ASCII digits only. A malformed specifier reports the first
        // conversion character rather than a numeric-overflow exception.
        for digit in ["\u{0661}", "\u{0967}", "\u{FF11}", "\u{2460}", "\u{00B2}"] {
            expectFormatError("%\(digit)s", [5], "UnknownFormatConversionException",
                              expectedMessage: "Conversion = '\(digit)'")
            expectFormatError("%\(digit)$s", [5], "UnknownFormatConversionException",
                              expectedMessage: "Conversion = '\(digit)'")
            expectFormatError("%.\(digit)s", [5], "UnknownFormatConversionException",
                              expectedMessage: "Conversion = '.'")
            expectFormatError("%1\(digit)s", [5], "UnknownFormatConversionException",
                              expectedMessage: "Conversion = '1'")
        }

        expectFormatError("%q", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 'q'")
        expectFormatError("%", [], "UnknownFormatConversionException",
            expectedMessage: "Conversion = '%'")
        expectFormatError("%.", [], "UnknownFormatConversionException",
            expectedMessage: "Conversion = '.'")
        expectFormatError("%-", [], "UnknownFormatConversionException",
            expectedMessage: "Conversion = '-'")
        expectFormatError("%t", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 't'")
        expectFormatError("%tq", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 'tq'")
        expectFormatError("%Tq", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 'tq'")
        expectFormatError("%t%", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 't%'")
        expectFormatError("%1$q", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 'q'")
        expectFormatError("%.2q", [5], "UnknownFormatConversionException",
            expectedMessage: "Conversion = 'q'")

        expectFormatError("%<s", [string], "MissingFormatArgumentException",
            expectedMessage: "Format specifier '%<s'")
        expectFormatError("%3$d", [5], "MissingFormatArgumentException",
            expectedMessage: "Format specifier '%3$d'")
        expectFormatError("%#s", [], "MissingFormatArgumentException",
            expectedMessage: "Format specifier '%#s'")
        // %o/%x's sign flags are per-argument checks on the JVM, so a
        // missing argument still reports MissingFormatArgumentException.
        expectFormatError("%+x", [], "MissingFormatArgumentException",
            expectedMessage: "Format specifier '%+x'")

        expectFormatError("%0$d", [5], "IllegalFormatArgumentIndexException",
            expectedMessage: "Illegal format argument index = 0")
        expectFormatError("%99999999999$d", [5], "IllegalFormatArgumentIndexException",
            expectedMessage: "Format argument index: (not representable as int)")
        expectFormatError("%.2n", [], "IllegalFormatPrecisionException", expectedMessage: "2")
        expectFormatError("%.2tq", [5], "IllegalFormatPrecisionException", expectedMessage: "2")
        expectFormatError("%.2147483648f", [5], "IllegalFormatPrecisionException",
            expectedMessage: "-2147483648")
    }

    /// KUU-4146: java.util.IllegalFormatCodePointException reports
    /// "Code point = 0x" + Integer.toHexString(codePoint) — the 32-bit pattern
    /// for sign-extended values, not the decimal rendering.
    @Test
    func testStringFormatIllegalCodePointMessageUsesHex() {
        expectFormatError("%c", [-1], "IllegalFormatCodePointException",
            expectedMessage: "Code point = 0xffffffff")
        expectFormatError("%c", [0x110000], "IllegalFormatCodePointException",
            expectedMessage: "Code point = 0x110000")
        expectFormatError("%c", [kk_box_byte(-29)], "IllegalFormatCodePointException",
            expectedMessage: "Code point = 0xffffffe3")
    }

    /// KUU-4147: java.util.Formatter keeps the alternate-form prefix on zero
    /// ("0x0"/"0X0" for %x/%X, "00" for %o); C's printf drops it. Byte/Short
    /// box through RuntimeIntBox with a distinct primitiveTypeBase, so their
    /// zero bit patterns are pinned too.
    @Test
    func testStringFormatAlternateFormKeepsPrefixOnZero() {
        let args = makeRuntimeArray([
            kk_box_int(0), kk_box_long_nonnull(0), kk_box_byte(0), kk_box_short(0),
        ])
        #expect(flatStringReturnValue("%1$#x|%1$#X|%1$#o|%1$#5x|%1$#05x|%1$#-6x!|%2$#x|%2$#o|%3$#x|%3$#o|%4$#x|%4$#o",
            intArg: args, using: __kk_string_format_flat)
            == "0x0|0X0|00|  0x0|0x000|0x0   !|0x0|00|0x0|00|0x0|00")
    }

    @Test
    func testStringFormatNullAndBooleanPrecision() {
        let args = makeRuntimeArray([runtimeNullSentinelInt, kk_box_bool(1)])
        #expect(flatStringReturnValue("%1$.2f|%1$.2h|%1$.2b|%2$.2B",
            intArg: args, using: __kk_string_format_flat) == "nu|nu|fa|TR")
    }

    @Test
    func testStringFormatRecognizesASCIISyntaxInsideGraphemeClusters() {
        let argument = rawFromRuntimeString("abc")
        let args = makeRuntimeArray([argument])
        let cases: [(String, String)] = [
            ("%%\u{0301}", "%\u{0301}"), ("%s\u{0301}", "abc\u{0301}"),
            ("%1$s\u{0301}", "abc\u{0301}"), ("%-5s\u{0301}", "abc  \u{0301}"),
            ("%.2s\u{0301}", "ab\u{0301}"), ("%n\u{0301}", "\n\u{0301}"),
            ("before e\u{0301} %s after", "before e\u{0301} abc after"),
            ("\u{0600}%s", "\u{0600}abc"), ("before \u{0600}%%", "before \u{0600}%"),
            ("%1$s\u{0301}%1$s", "abc\u{0301}abc"),
            ("%1$s\u{034F}", "abc\u{034F}"), ("%1$s\u{FE0F}", "abc\u{FE0F}"),
            ("%s", "abc"), ("a\u{0301}", "a\u{0301}"), ("%%", "%"), ("%5s", "  abc"),
        ]
        for (template, expected) in cases {
            var thrown = 0
            let actual = flatStringReturnValue(template, intArg: args, using: __kk_string_format_flat, outThrown: &thrown)
            #expect(thrown == 0)
            #expect(Array(actual.utf16) == Array(expected.utf16))
            thrown = 0
            let localized = flatStringReturnValue(template, leadingIntArg: runtimeNullSentinelInt,
                trailingIntArg: args, using: __kk_string_format_locale_flat, outThrown: &thrown)
            #expect(thrown == 0)
            #expect(Array(localized.utf16) == Array(expected.utf16))
        }
        expectFormatError("%\u{0301}", [argument], "UnknownFormatConversionException",
                          expectedMessage: "Conversion = '\u{0301}'")
        expectFormatError("%1\u{0301}s", [argument], "UnknownFormatConversionException",
                          expectedMessage: "Conversion = '1'")
        expectFormatError("%\r\n", [argument], "UnknownFormatConversionException",
                          expectedMessage: "Conversion = '\r'")

        // Preserve the intentional byte budget at literal grapheme boundaries,
        // even when tokenization must split another ASCII-containing cluster.
        let prefix = String(repeating: "x", count: runtimeFormatMaxOutputBudget - 2)
        let limited = flatStringReturnValue(prefix + "a\u{0301}%s", intArg: args, using: __kk_string_format_flat)
        #expect(Array(limited.utf8) == Array(prefix.utf8))
    }

    @Test
    func testStringFormatReformsMixedClusterLiteralByteSlices() {
        let args = makeRuntimeArray([rawFromRuntimeString("abc")])
        let template = "\u{0600}%s\u{0301}🏳️‍🌈|%%\u{0301}🇯🇵"
        let expected = "\u{0600}abc\u{0301}🏳️‍🌈|%\u{0301}🇯🇵"
        var thrown = 0
        let actual = flatStringReturnValue(template, intArg: args, using: __kk_string_format_flat, outThrown: &thrown)
        #expect(thrown == 0)
        #expect(Array(actual.utf16) == Array(expected.utf16))

        let limit = runtimeFormatMaxOutputBudget
        // The literal combining grapheme fits exactly; the later argument
        // is omitted by the existing output cap.
        let prefix = String(repeating: "x", count: limit - 3)
        let fits = flatStringReturnValue(prefix + "a\u{0301}%s", intArg: args, using: __kk_string_format_flat)
        #expect(Array(fits.utf8) == Array((prefix + "a\u{0301}").utf8))

        // Here the percent conversion fills the budget before its following
        // literal mark. Preserve the earlier corrected split-token behavior.
        let almostFull = String(repeating: "x", count: limit - 1)
        let capped = flatStringReturnValue(almostFull + "%%\u{0301}", intArg: args, using: __kk_string_format_flat)
        #expect(Array(capped.utf8) == Array((almostFull + "%").utf8))
    }

    @Test
    func testStringFormatSupportsStringIntAndDoubleSpecifiers() {
        let args = makeRuntimeArray([
            rawFromRuntimeString("age"),
            7,
            Int(bitPattern: UInt(truncatingIfNeeded: 3.5.bitPattern)),
        ])

        let formatted = flatStringReturnValue("%s:%d %.2f", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "age:7 3.50")
    }

    @Test
    func testStringFormatUsesAggregateArgumentStorageWithoutLegacyStringBoxes() {
        let args = makeRuntimeValueArray([
            runtimeStringAggregateValue("age"),
            RuntimeValue(raw: 7),
            RuntimeValue(raw: kk_box_double(Int(bitPattern: UInt(3.5.bitPattern)))),
        ])
        let baselineObjectCount = kk_debugging_global_object_count()

        let formatted = flatStringReturnValue("%s:%d %.1f", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "age:7 3.5")

        let formattedWithLocale = flatStringReturnValue(
            "%1$s %3$.1f",
            leadingIntArg: runtimeNullSentinelInt,
            trailingIntArg: args,
            using: __kk_string_format_locale_flat
        )
        #expect(formattedWithLocale == "age 3.5")
        #expect(kk_debugging_global_object_count() == baselineObjectCount, "String.format must not materialize RuntimeStringBox values from aggregate argument storage")
    }

    @Test
    func testStringFormatSupportsLegacyRawFloatingValuesAndBoxedFloats() {
        let args = makeRuntimeArray([
            3,
            kk_box_float(Int(Float(1.5).bitPattern)),
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: 2.5.bitPattern))),
        ])

        let formatted = flatStringReturnValue("%.1f %.1f %.1f", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "3.0 1.5 2.5")
    }

    @Test
    func testStringFormatFloatingRoundingMatchesJavaFormatter() {
        let boxDouble: (Double) -> Int = { value in
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern)))
        }
        let args = makeRuntimeArray([
            boxDouble(1.005),
            boxDouble(0.25),
            boxDouble(0.35),
            boxDouble(0.5),
            boxDouble(2.5),
            boxDouble(2.675),
            boxDouble(1.0005),
        ])

        let formatted = flatStringReturnValue(
            "%.2f %.1f %.1f %.0f %.0f %.2f %.3f",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "1.01 0.3 0.4 1 3 2.68 1.001")
    }

    @Test
    func testStringFormatFloatingPrecisionUsesShortestDecimalRepresentation() {
        let boxDouble: (Double) -> Int = { value in
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern)))
        }
        let args = makeRuntimeArray([
            boxDouble(0.1),
            boxDouble(0.1),
            boxDouble(1.005),
            boxDouble(0.0001),
            boxDouble(0.00001),
            boxDouble(999999.5),
        ])

        let formatted = flatStringReturnValue(
            "%.20f %.17g %.2e %.6g %.6g %.6g",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "0.10000000000000000000 0.10000000000000000 1.01e+00 0.000100000 1.00000e-05 1.00000e+06")
    }

    @Test
    func testStringFormatGeneralAndNonFiniteFloatsMatchJavaFormatter() {
        let boxDouble: (Double) -> Int = { value in
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern)))
        }
        let args = makeRuntimeArray([
            boxDouble(0.0001234),
            boxDouble(.nan),
            boxDouble(.infinity),
            boxDouble(-.infinity),
            boxDouble(.nan),
        ])

        let formatted = flatStringReturnValue(
            "%g|%f|%.2f|%(f|%010E",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "0.000123400|NaN|Infinity|(Infinity)|       NAN")
    }

    @Test
    func testStringFormatParenthesizesNegativeDecimalValues() {
        let args = makeRuntimeArray([
            -5,
            -5,
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: (-1234.5).bitPattern))),
        ])

        let formatted = flatStringReturnValue(
            "%(d|%(05d|%(,.1f",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "(5)|(005)|(1,234.5)")
    }

    @Test
    func testStringFormatParenthesesPreserveNonNegativeValuesAndIntegerLimits() {
        let args = makeRuntimeArray([
            kk_box_int(-42),
            kk_box_int(42),
            kk_box_int(0),
            kk_box_int(Int(Int32.min)),
            kk_box_long_nonnull(Int(Int64.min)),
            kk_box_long(Int(Int64.max)),
        ])

        let formatted = flatStringReturnValue(
            "%(d|%(d|%(d|%(d|%(d|%(d",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "(42)|42|0|(2147483648)|(9223372036854775808)|9223372036854775807")
    }

    @Test
    func testStringFormatParenthesesCombineWithWidthSignsAndArgumentReuse() {
        let cases: [(String, Int, String)] = [
            ("%(6d", -42, "  (42)"),
            ("%-(6d", -42, "(42)  "),
            ("%(06d", -42, "(0042)"),
            ("%(3d", -42, "(42)"),
            ("%(06d", 42, "000042"),
            ("%+(06d", -42, "(0042)"),
            ("%+(06d", 42, "+00042"),
            ("% (06d", -42, "(0042)"),
            ("% (06d", 42, " 00042"),
            ("%(,012d", -1234, "(000001,234)"),
            ("%(,012d", 1234, "00000001,234"),
            ("%1$(d|%<(06d", -42, "(42)|(0042)"),
        ]
        for (template, value, expected) in cases {
            let formatted = flatStringReturnValue(
                template,
                intArg: makeRuntimeArray([kk_box_int(value)]),
                using: __kk_string_format_flat
            )
            #expect(formatted == expected, "Template: \(template), value: \(value)")
        }
    }

    @Test
    func testStringFormatParenthesesCoverFloatingPointSignsAndSpecialValues() {
        let cases: [(String, Double, String)] = [
            ("%(010.2f", -42.5, "(00042.50)"),
            ("%(010.2f", 42.5, "0000042.50"),
            ("%(010.2f", -0.0, "(00000.00)"),
            ("%(010.2f", 0.0, "0000000.00"),
            ("%(.2e", -42.5, "(4.25e+01)"),
            ("%(.2E", -42.5, "(4.25E+01)"),
            ("%(.4g", -42.5, "(42.50)"),
            ("%(012f", -.infinity, "  (Infinity)"),
            ("%(012E", -.infinity, "  (INFINITY)"),
            ("%(012f", .infinity, "    Infinity"),
            ("%(012f", .nan, "         NaN"),
        ]
        for (template, value, expected) in cases {
            let argument = kk_box_double_nonnull(Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern)))
            let formatted = flatStringReturnValue(
                template,
                intArg: makeRuntimeArray([argument]),
                using: __kk_string_format_flat
            )
            #expect(formatted == expected, "Template: \(template), value: \(value)")
        }
    }

    @Test
    func testStringFormatParenthesesApplyAfterLocaleGroupingBeforePadding() {
        let formatted = flatStringReturnValue(
            "%(,012d|%(,012.2f",
            leadingIntArg: makeLocale(language: "de", country: "DE"),
            trailingIntArg: makeRuntimeArray([
                kk_box_int(-1234),
                kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: (-1234.5).bitPattern))),
            ]),
            using: __kk_string_format_locale_flat
        )
        #expect(formatted == "(000001.234)|(001.234,50)")
    }

    @Test
    func testStringFormatSupportsJavaHexFloatingPoint() {
        let boxDouble: (Double) -> Int = { value in
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: value.bitPattern)))
        }
        let args = makeRuntimeArray([
            boxDouble(1.0),
            boxDouble(3.0),
            boxDouble(0.1),
            boxDouble(.leastNonzeroMagnitude),
            boxDouble(.leastNonzeroMagnitude),
            boxDouble(1.0),
        ])

        let formatted = flatStringReturnValue(
            "%a|%A|%.2a|%a|%.1a|%010a",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "0x1.0p0|0X1.8P1|0x1.9ap-4|0x0.0000000000001p-1022|0x1.0p-1074|0x0001.0p0")
    }

    @Test
    func testStringFormatSupportsPositionalArguments() {
        let args = makeRuntimeArray([
            7,
            rawFromRuntimeString("age"),
        ])

        let formatted = flatStringReturnValue("%2$s:%1$d", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "age:7")
    }

    @Test
    func testStringFormatSupportsPreviousArgumentReuseFlag() {
        func format(_ template: String, _ args: [Int]) -> String {
            flatStringReturnValue(template, intArg: makeRuntimeArray(args), using: __kk_string_format_flat)
        }

        // `java.util.Formatter` `<` flag: reuse the argument selected by the
        // previous specifier without consuming the ordinary index.
        #expect(format("%s %<s", [rawFromRuntimeString("x")]) == "x x")
        #expect(format("%d|%03d|%<d", [7, 8]) == "7|008|8")
        #expect(format("%1$s %<s", [rawFromRuntimeString("a")]) == "a a")
        #expect(format("%s %s %<s %<s", [
            rawFromRuntimeString("a"),
            rawFromRuntimeString("b"),
            rawFromRuntimeString("c"),
        ]) == "a b b b")
        #expect(format("%s %<s %s", [
            rawFromRuntimeString("a"),
            rawFromRuntimeString("b"),
        ]) == "a a b")
        #expect(format("%2$s %s %<s", [
            rawFromRuntimeString("a"),
            rawFromRuntimeString("b"),
            rawFromRuntimeString("c"),
        ]) == "b a a")
        #expect(format("%d %<05d %<d", [42]) == "42 00042 42")
        #expect(format("%s %<d", [7]) == "7 7")
        #expect(format("%s|%<5s|%-<5s", [rawFromRuntimeString("x")]) == "x|    x|x    ")

        // The `<` flag overrides an explicit `%n$` index, matching
        // `java.util.Formatter`.
        #expect(format("%s %2$<s", [
            rawFromRuntimeString("a"),
            rawFromRuntimeString("b"),
        ]) == "a a")

        expectFormatError("%<s", [rawFromRuntimeString("x")], "MissingFormatArgumentException")
    }

    @Test
    func testStringFormatSupportsBooleanSpecifiers() {
        let args = makeRuntimeArray([
            kk_box_bool(1),
            kk_box_bool(0),
            runtimeNullSentinelInt,
        ])

        let formatted = flatStringReturnValue("%b %B %b", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "true FALSE false")
    }

    @Test
    func testStringFormatBooleanSpecifierUsesJavaTruthinessForNonBooleans() {
        let args = makeRuntimeValueArray([
            runtimeStringAggregateValue(""),
            RuntimeValue(raw: 0),
            RuntimeValue(raw: 1),
            RuntimeValue(raw: kk_box_bool(0)),
            RuntimeValue(raw: kk_box_bool(1)),
            RuntimeValue(raw: runtimeNullSentinelInt),
        ])

        let formatted = flatStringReturnValue(
            "%b %b %b %b %b %b",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "true true true false true false")
    }

    @Test
    func testStringFormatStringPrecisionUsesUTF16CodeUnits() {
        func format(_ template: String, _ argument: String) -> String {
            let args = makeRuntimeArray([rawFromRuntimeString(argument)])
            return flatStringReturnValue(template, intArg: args, using: __kk_string_format_flat)
        }

        // U+10000 (𐀀) is one grapheme / two UTF-16 units. Precision 3 keeps the
        // high surrogate; precision 2 stops before the pair; precision 4 keeps it.
        let supplementary = "ab\u{10000}cd"
        #expect(runtimeKotlinStringUTF16CodeUnits(format("%.3s", supplementary)) == [0x61, 0x62, 0xD800])
        #expect(runtimeKotlinStringUTF16CodeUnits(format("%.2s", supplementary)) == [0x61, 0x62])
        #expect(runtimeKotlinStringUTF16CodeUnits(format("%.4s", supplementary)) == [0x61, 0x62, 0xD800, 0xDC00])

        // NFD "é" is two UTF-16 units (e + combining acute). Precision 3 is e, ◌́, a.
        let combining = "e\u{0301}abc"
        #expect(runtimeKotlinStringUTF16CodeUnits(format("%.3s", combining)) == [0x65, 0x0301, 0x61])
        #expect(runtimeKotlinStringUTF16CodeUnits(format("%.1s", combining)) == [0x65])

        #expect(format("%.3s", "hello") == "hel")
        #expect(format("%.0s", "hello") == "")
        #expect(format("%.10s", "hi") == "hi")
        #expect(format("%.2S", "abcd") == "AB")
    }

    @Test
    func testStringFormatPreservesSixtyFourBitIntegerWidth() {
        let signed = Int(Int64.max)
        let unsigned = Int(bitPattern: UInt(truncatingIfNeeded: UInt64.max))
        let args = makeRuntimeArray([signed, unsigned])

        let formatted = flatStringReturnValue("%d %x", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "9223372036854775807 ffffffffffffffff")
    }

    @Test
    func testStringFormatSupportsBoxedIntegerSpecifiers() {
        let boxedSigned = kk_box_long(Int(Int64.max))
        let boxedUnsigned = kk_box_long(Int(bitPattern: UInt(truncatingIfNeeded: UInt64.max)))
        let args = makeRuntimeArray([boxedSigned, boxedUnsigned])

        let formatted = flatStringReturnValue("%d %x", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "9223372036854775807 ffffffffffffffff")
    }

    @Test
    func testStringFormatUsesKotlinIntegerWidthsForHexAndOctal() {
        let args = makeRuntimeArray([
            kk_box_int(-1),
            kk_box_long(-1),
            kk_box_int(-1),
            kk_box_int(-8),
            kk_box_long(-8),
        ])

        let formatted = flatStringReturnValue(
            "%x %x %X %o %o",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(
            formatted ==
                "ffffffff ffffffffffffffff FFFFFFFF 37777777770 1777777777777777777770"
        )
    }

    @Test
    func testStringFormatSupportsBoxedScalarStringSpecifiers() {
        let args = makeRuntimeArray([
            kk_box_long(Int(Int64.max)),
            kk_box_float(Int(Float(1.5).bitPattern)),
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: 2.5.bitPattern))),
            kk_box_char(Int(Character("A").unicodeScalars.first?.value ?? 0)),
            kk_box_bool(1),
        ])

        let formatted = flatStringReturnValue("%s %s %s %s %s", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "9223372036854775807 1.5 2.5 A true")
    }

    @Test
    func testStringFormatSupportsEscapedPercentWithoutArguments() {
        let formatted = flatStringReturnValue("progress=100%%", intArg: kk_array_new(0), using: __kk_string_format_flat)
        #expect(formatted == "progress=100%")
    }

    @Test
    func testStringFormatRejectsUnsupportedUnsignedConversion() {
        expectFormatError("%u", [7], "UnknownFormatConversionException")
    }

    @Test
    func testStringFormatGroupsIntegersForGroupingFlag() {
        let args = makeRuntimeArray([1234567])
        let formatted = flatStringReturnValue("%,d", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "1,234,567")
    }

    @Test
    func testStringFormatZeroPadsGroupedIntegersAfterGrouping() {
        let args = makeRuntimeArray([1234])
        let formatted = flatStringReturnValue("%,012d", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "00000001,234")
    }

    @Test
    func testStringFormatSupportsScientificNotationForDouble() {
        let args = makeRuntimeArray([kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: 1234.5.bitPattern)))])
        let formatted = flatStringReturnValue("%.2e", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "1.23e+03")
    }

    @Test
    func testStringFormatLocaleUsesLocaleDecimalSeparator() {
        let locale = makeLocale(language: "de", country: "DE")
        let args = makeRuntimeArray([
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: 3.5.bitPattern))),
        ])
        let formatted = flatStringReturnValue(
            "%.1f",
            leadingIntArg: locale,
            trailingIntArg: args,
            using: __kk_string_format_locale_flat
        )
        #expect(formatted == "3,5")
    }

    @Test
    func testStringFormatLocaleGroupsOnlyWithGroupingFlag() {
        let locale = makeLocale(language: "de", country: "DE")
        let ungrouped = flatStringReturnValue(
            "%d",
            leadingIntArg: locale,
            trailingIntArg: makeRuntimeArray([1234567]),
            using: __kk_string_format_locale_flat
        )
        #expect(ungrouped == "1234567")

        let grouped = flatStringReturnValue(
            "%,d",
            leadingIntArg: makeLocale(language: "de", country: "DE"),
            trailingIntArg: makeRuntimeArray([1234567]),
            using: __kk_string_format_locale_flat
        )
        #expect(grouped == "1.234.567")
    }

    @Test
    func testStringFormatNullLocaleKeepsNonLocalizedFormatting() {
        let args = makeRuntimeArray([
            kk_box_double(Int(bitPattern: UInt(truncatingIfNeeded: 3.5.bitPattern))),
        ])
        let formatted = flatStringReturnValue(
            "%.1f",
            leadingIntArg: runtimeNullSentinelInt,
            trailingIntArg: args,
            using: __kk_string_format_locale_flat
        )
        #expect(formatted == "3.5")
    }

    @Test
    func testStringFormatRejectsIntMaxPrecisionWithoutTrap() {
        expectFormatError("%.9223372036854775807f", [], "IllegalFormatPrecisionException")
        expectFormatError("%.99999999999999999999f", [], "IllegalFormatPrecisionException")
    }

    @Test
    func testStringFormatRejectsLargeWidthWithoutAllocationFailure() {
        expectFormatError("%9223372036854775807d", [], "IllegalFormatWidthException")
        expectFormatError("%100001d", [], "IllegalFormatWidthException")
    }

    @Test
    func testStringFormatEnforcesCumulativeBudgetAcrossMultipleSpecifiers() {
        let str = rawFromRuntimeString("x")
        let args = makeRuntimeArray([str, str])
        let formatted = flatStringReturnValue("%60000s%60000s", intArg: args, using: __kk_string_format_flat)
        #expect(formatted.count <= 100_000)
        #expect(formatted.count == 60_000)
    }

    @Test
    func testStringFormatExactBoundaryHandling() {
        let str = rawFromRuntimeString("x")
        let args1 = makeRuntimeArray([str])
        let formattedWidthBoundary = flatStringReturnValue("%100000s", intArg: args1, using: __kk_string_format_flat)
        #expect(formattedWidthBoundary.count == 100_000)
        #expect(formattedWidthBoundary.hasSuffix("x"))

        let args2 = makeRuntimeArray([str, str])
        let formattedBudgetBoundary = flatStringReturnValue("%50000s%50000s", intArg: args2, using: __kk_string_format_flat)
        #expect(formattedBudgetBoundary.count == 100_000)
    }

    @Test
    func testStringFormatSupportsHexHashCodeConversion() {
        let args = makeRuntimeArray([
            rawFromRuntimeString("abc"),
            runtimeNullSentinelInt,
            42,
        ])
        let formatted = flatStringReturnValue(
            "%1$h %2$h %3$h %1$H %1$8h",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "17862 null 2a 17862    17862")
    }

    @Test
    func testStringFormatSupportsDateTimeEpochConversions() {
        let millis = 1_700_000_000_123
        let args = makeRuntimeArray([millis, runtimeNullSentinelInt])
        let formatted = flatStringReturnValue(
            "%1$tQ %1$ts %2$tQ",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "1700000000123 1700000000 null")
    }

    @Test
    func testStringFormatDateTimeUsesLocalCalendarFields() {
        let millis: Int64 = 1_704_067_200_000
        let date = Date(timeIntervalSince1970: TimeInterval(millis) / 1000.0)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let args = makeRuntimeArray([Int(millis)])
        let formatted = flatStringReturnValue(
            "%1$tY %1$tm %1$td %1$tF",
            intArg: args,
            using: __kk_string_format_flat
        )
        let expected = String(format: "%04d %02d %02d %04d-%02d-%02d", year, month, day, year, month, day)
        #expect(formatted == expected)
    }

    @Test
    func testStringFormatDateTimeSupportsInstantBox() {
        let millis = 1_700_000_000_123
        let instant = kk_instant_from_epoch_millis(millis)
        let args = makeRuntimeArray([instant])
        let formatted = flatStringReturnValue("%1$tQ %1$ts", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "1700000000123 1700000000")
    }

    @Test
    func testStringFormatMixedStringAndHashConversions() {
        let args = makeRuntimeArray([42, 42])
        let formatted = flatStringReturnValue("%s %h", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "42 2a")
    }

    /// KUU-3985: JVM Formatter masks %x/%o to the boxed type's own width
    /// (Byte -> 8 bits, Short -> 16 bits, Int -> 32 bits, Long -> 64 bits).
    /// Byte/Short share RuntimeIntBox, so the mask must come from
    /// `primitiveTypeBase`, not a flat 32-bit truncation.
    @Test
    func testStringFormatMasksHexAndOctalToBoxedIntegerWidth() {
        let args = makeRuntimeArray([
            kk_box_byte(-29),        // 1
            kk_box_byte(-1),         // 2
            kk_box_byte(Int(Int8.min)), // 3
            kk_box_byte(0x7f),       // 4
            kk_box_short(-1),        // 5
            kk_box_short(-30000),    // 6
            kk_box_short(Int(Int16.min)), // 7
            kk_box_short(0x7fff),    // 8
            kk_box_int(-29),         // 9
            kk_box_long(-29),        // 10
            kk_box_long(-1),         // 11
        ])
        let formatted = flatStringReturnValue(
            "%1$x|%1$02x|%2$04x|%2$X|%2$08x|%2$#x|%2$o|%2$#o|%2$5x|%2$-8x!|%3$x|%3$o|%4$x|"
                + "%5$x|%6$02x|%7$x|%5$04x|%5$08x|%5$o|%8$X|"
                + "%9$x|%9$o|%10$x|%10$o|%11$016x",
            intArg: args,
            using: __kk_string_format_flat
        )
        #expect(formatted == "e3|e3|00ff|FF|000000ff|0xff|377|0377|   ff|ff      !|80|200|7f|"
            + "ffff|8ad0|8000|ffff|0000ffff|177777|7FFF|"
            + "ffffffe3|37777777743|ffffffffffffffe3|1777777777777777777743|ffffffffffffffff")
    }

    /// KUU-3985: %d keeps the sign-extended decimal value for Byte/Short.
    @Test
    func testStringFormatDecimalKeepsSignedByteShortValues() {
        let args = makeRuntimeArray([
            kk_box_byte(-29),
            kk_box_byte(-56),
            kk_box_short(-1),
        ])
        let formatted = flatStringReturnValue("%d|%05d|%d", intArg: args, using: __kk_string_format_flat)
        #expect(formatted == "-29|-0056|-1")
    }

    private func doubleFromRuntimeBits(_ raw: Int) -> Double {
        Double(bitPattern: UInt64(bitPattern: Int64(raw)))
    }

    private func floatFromRuntimeBits(_ raw: Int) -> Float {
        Float(bitPattern: UInt32(truncatingIfNeeded: UInt(bitPattern: raw)))
    }
}
#endif
