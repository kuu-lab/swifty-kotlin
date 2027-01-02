@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstNumericConversionTests {
    @Test
    func foldsEverySignedNumericAndCharConversionLikeKotlinc() throws {
        let ctx = makeContextFromSource("""
        package conversionConstants
        const val S_Byte: Byte = (-7).toByte()
        const val S_Short: Short = (-30000).toShort()
        const val S_Int: Int = 305419896
        const val S_Long: Long = -81985529216486896L
        const val S_Float: Float = -3.9e9f
        const val S_Double: Double = 1.0e20
        const val S_Char: Char = '\\uFFFE'
        const val Byte_toByte = S_Byte.toByte()
        const val Byte_toShort = S_Byte.toShort()
        const val Byte_toInt = S_Byte.toInt()
        const val Byte_toLong = S_Byte.toLong()
        const val Byte_toFloat = S_Byte.toFloat()
        const val Byte_toDouble = S_Byte.toDouble()
        const val Short_toByte = S_Short.toByte()
        const val Short_toShort = S_Short.toShort()
        const val Short_toInt = S_Short.toInt()
        const val Short_toLong = S_Short.toLong()
        const val Short_toFloat = S_Short.toFloat()
        const val Short_toDouble = S_Short.toDouble()
        const val Int_toByte = S_Int.toByte()
        const val Int_toShort = S_Int.toShort()
        const val Int_toInt = S_Int.toInt()
        const val Int_toLong = S_Int.toLong()
        const val Int_toFloat = S_Int.toFloat()
        const val Int_toDouble = S_Int.toDouble()
        const val Int_toChar = S_Int.toChar()
        const val Long_toByte = S_Long.toByte()
        const val Long_toShort = S_Long.toShort()
        const val Long_toInt = S_Long.toInt()
        const val Long_toLong = S_Long.toLong()
        const val Long_toFloat = S_Long.toFloat()
        const val Long_toDouble = S_Long.toDouble()
        const val Float_toInt = S_Float.toInt()
        const val Float_toLong = S_Float.toLong()
        const val Float_toFloat = S_Float.toFloat()
        const val Float_toDouble = S_Float.toDouble()
        const val Double_toInt = S_Double.toInt()
        const val Double_toLong = S_Double.toLong()
        const val Double_toFloat = S_Double.toFloat()
        const val Double_toDouble = S_Double.toDouble()
        const val Char_toByte = S_Char.toByte()
        const val Char_toShort = S_Char.toShort()
        const val Char_toInt = S_Char.toInt()
        const val Char_toLong = S_Char.toLong()
        const val Char_toFloat = S_Char.toFloat()
        const val Char_toDouble = S_Char.toDouble()
        const val Char_toChar = S_Char.toChar()
        const val Char_code = S_Char.code
        const val lit_code_toLong = 'a'.code.toLong()
        const val uffff_code_toLong = '\\uFFFF'.code.toLong()
        const val add_toLong = (5L.mod(3) + Int.MAX_VALUE).toLong()
        const val chain_toByte_toLong = 1000.toByte().toLong()
        const val lit_int_toLong = 7.toLong()
        const val neg_lit_toByte = (-129).toByte()
        const val lit_float_toInt = 3.9f.toInt()
        const val lit_double_toFloat = 0.1.toFloat()
        const val lit_char_toInt = 'z'.toInt()
        const val Typed_Byte_toByte: Byte = S_Byte.toByte()
        const val Typed_Byte_toShort: Short = S_Byte.toShort()
        const val Typed_Byte_toInt: Int = S_Byte.toInt()
        const val Typed_Byte_toLong: Long = S_Byte.toLong()
        const val Typed_Byte_toFloat: Float = S_Byte.toFloat()
        const val Typed_Byte_toDouble: Double = S_Byte.toDouble()
        const val Typed_Short_toByte: Byte = S_Short.toByte()
        const val Typed_Short_toShort: Short = S_Short.toShort()
        const val Typed_Short_toInt: Int = S_Short.toInt()
        const val Typed_Short_toLong: Long = S_Short.toLong()
        const val Typed_Short_toFloat: Float = S_Short.toFloat()
        const val Typed_Short_toDouble: Double = S_Short.toDouble()
        const val Typed_Int_toByte: Byte = S_Int.toByte()
        const val Typed_Int_toShort: Short = S_Int.toShort()
        const val Typed_Int_toInt: Int = S_Int.toInt()
        const val Typed_Int_toLong: Long = S_Int.toLong()
        const val Typed_Int_toFloat: Float = S_Int.toFloat()
        const val Typed_Int_toDouble: Double = S_Int.toDouble()
        const val Typed_Int_toChar: Char = S_Int.toChar()
        const val Typed_Long_toByte: Byte = S_Long.toByte()
        const val Typed_Long_toShort: Short = S_Long.toShort()
        const val Typed_Long_toInt: Int = S_Long.toInt()
        const val Typed_Long_toLong: Long = S_Long.toLong()
        const val Typed_Long_toFloat: Float = S_Long.toFloat()
        const val Typed_Long_toDouble: Double = S_Long.toDouble()
        const val Typed_Float_toInt: Int = S_Float.toInt()
        const val Typed_Float_toLong: Long = S_Float.toLong()
        const val Typed_Float_toFloat: Float = S_Float.toFloat()
        const val Typed_Float_toDouble: Double = S_Float.toDouble()
        const val Typed_Double_toInt: Int = S_Double.toInt()
        const val Typed_Double_toLong: Long = S_Double.toLong()
        const val Typed_Double_toFloat: Float = S_Double.toFloat()
        const val Typed_Double_toDouble: Double = S_Double.toDouble()
        const val Typed_Char_toByte: Byte = S_Char.toByte()
        const val Typed_Char_toShort: Short = S_Char.toShort()
        const val Typed_Char_toInt: Int = S_Char.toInt()
        const val Typed_Char_toLong: Long = S_Char.toLong()
        const val Typed_Char_toFloat: Float = S_Char.toFloat()
        const val Typed_Char_toDouble: Double = S_Char.toDouble()
        const val Typed_Char_toChar: Char = S_Char.toChar()
        const val Typed_Char_code: Int = S_Char.code
        const val Typed_lit_code_toLong: Long = 'a'.code.toLong()
        const val Typed_uffff_code_toLong: Long = '\\uFFFF'.code.toLong()
        const val Typed_add_toLong: Long = (5L.mod(3) + Int.MAX_VALUE).toLong()
        const val Typed_chain_toByte_toLong: Long = 1000.toByte().toLong()
        const val Typed_lit_int_toLong: Long = 7.toLong()
        const val Typed_neg_lit_toByte: Byte = (-129).toByte()
        const val Typed_lit_float_toInt: Int = 3.9f.toInt()
        const val Typed_lit_double_toFloat: Float = 0.1.toFloat()
        const val Typed_lit_char_toInt: Int = 'z'.toInt()
        """, includeStdlib: true)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let expected: [(String, KIRExprKind)] = [
            ("Byte_toByte", .intLiteral(-7)),
            ("Byte_toShort", .intLiteral(-7)),
            ("Byte_toInt", .intLiteral(-7)),
            ("Byte_toLong", .longLiteral(-7)),
            ("Byte_toFloat", .floatLiteral(Double(Float(-7.0)))),
            ("Byte_toDouble", .doubleLiteral(-7.0)),
            ("Short_toByte", .intLiteral(-48)),
            ("Short_toShort", .intLiteral(-30000)),
            ("Short_toInt", .intLiteral(-30000)),
            ("Short_toLong", .longLiteral(-30000)),
            ("Short_toFloat", .floatLiteral(Double(Float(-30000.0)))),
            ("Short_toDouble", .doubleLiteral(-30000.0)),
            ("Int_toByte", .intLiteral(120)),
            ("Int_toShort", .intLiteral(22136)),
            ("Int_toInt", .intLiteral(305419896)),
            ("Int_toLong", .longLiteral(305419896)),
            ("Int_toFloat", .floatLiteral(Double(Float(3.054199E8)))),
            ("Int_toDouble", .doubleLiteral(3.05419896E8)),
            ("Int_toChar", .charLiteral(22136)),
            ("Long_toByte", .intLiteral(16)),
            ("Long_toShort", .intLiteral(12816)),
            ("Long_toInt", .intLiteral(1985229328)),
            ("Long_toLong", .longLiteral(-81985529216486896)),
            ("Long_toFloat", .floatLiteral(Double(Float(-8.198553E16)))),
            ("Long_toDouble", .doubleLiteral(-8.19855292164869E16)),
            ("Float_toInt", .intLiteral(-2147483648)),
            ("Float_toLong", .longLiteral(-3900000000)),
            ("Float_toFloat", .floatLiteral(Double(Float(-3.9E9)))),
            ("Float_toDouble", .doubleLiteral(-3.9E9)),
            ("Double_toInt", .intLiteral(2147483647)),
            ("Double_toLong", .longLiteral(9223372036854775807)),
            ("Double_toFloat", .floatLiteral(Double(Float(1.0E20)))),
            ("Double_toDouble", .doubleLiteral(1.0E20)),
            ("Char_toByte", .intLiteral(-2)),
            ("Char_toShort", .intLiteral(-2)),
            ("Char_toInt", .intLiteral(65534)),
            ("Char_toLong", .longLiteral(65534)),
            ("Char_toFloat", .floatLiteral(Double(Float(65534.0)))),
            ("Char_toDouble", .doubleLiteral(65534.0)),
            ("Char_toChar", .charLiteral(65534)),
            ("Char_code", .intLiteral(65534)),
            ("lit_code_toLong", .longLiteral(97)),
            ("uffff_code_toLong", .longLiteral(65535)),
            ("add_toLong", .longLiteral(-2147483647)),
            ("chain_toByte_toLong", .longLiteral(-24)),
            ("lit_int_toLong", .longLiteral(7)),
            ("neg_lit_toByte", .intLiteral(127)),
            ("lit_float_toInt", .intLiteral(3)),
            ("lit_double_toFloat", .floatLiteral(Double(Float(0.1)))),
            ("lit_char_toInt", .intLiteral(122)),
            ("Typed_Byte_toByte", .intLiteral(-7)),
            ("Typed_Byte_toShort", .intLiteral(-7)),
            ("Typed_Byte_toInt", .intLiteral(-7)),
            ("Typed_Byte_toLong", .longLiteral(-7)),
            ("Typed_Byte_toFloat", .floatLiteral(Double(Float(-7.0)))),
            ("Typed_Byte_toDouble", .doubleLiteral(-7.0)),
            ("Typed_Short_toByte", .intLiteral(-48)),
            ("Typed_Short_toShort", .intLiteral(-30000)),
            ("Typed_Short_toInt", .intLiteral(-30000)),
            ("Typed_Short_toLong", .longLiteral(-30000)),
            ("Typed_Short_toFloat", .floatLiteral(Double(Float(-30000.0)))),
            ("Typed_Short_toDouble", .doubleLiteral(-30000.0)),
            ("Typed_Int_toByte", .intLiteral(120)),
            ("Typed_Int_toShort", .intLiteral(22136)),
            ("Typed_Int_toInt", .intLiteral(305419896)),
            ("Typed_Int_toLong", .longLiteral(305419896)),
            ("Typed_Int_toFloat", .floatLiteral(Double(Float(3.054199E8)))),
            ("Typed_Int_toDouble", .doubleLiteral(3.05419896E8)),
            ("Typed_Int_toChar", .charLiteral(22136)),
            ("Typed_Long_toByte", .intLiteral(16)),
            ("Typed_Long_toShort", .intLiteral(12816)),
            ("Typed_Long_toInt", .intLiteral(1985229328)),
            ("Typed_Long_toLong", .longLiteral(-81985529216486896)),
            ("Typed_Long_toFloat", .floatLiteral(Double(Float(-8.198553E16)))),
            ("Typed_Long_toDouble", .doubleLiteral(-8.19855292164869E16)),
            ("Typed_Float_toInt", .intLiteral(-2147483648)),
            ("Typed_Float_toLong", .longLiteral(-3900000000)),
            ("Typed_Float_toFloat", .floatLiteral(Double(Float(-3.9E9)))),
            ("Typed_Float_toDouble", .doubleLiteral(-3.9E9)),
            ("Typed_Double_toInt", .intLiteral(2147483647)),
            ("Typed_Double_toLong", .longLiteral(9223372036854775807)),
            ("Typed_Double_toFloat", .floatLiteral(Double(Float(1.0E20)))),
            ("Typed_Double_toDouble", .doubleLiteral(1.0E20)),
            ("Typed_Char_toByte", .intLiteral(-2)),
            ("Typed_Char_toShort", .intLiteral(-2)),
            ("Typed_Char_toInt", .intLiteral(65534)),
            ("Typed_Char_toLong", .longLiteral(65534)),
            ("Typed_Char_toFloat", .floatLiteral(Double(Float(65534.0)))),
            ("Typed_Char_toDouble", .doubleLiteral(65534.0)),
            ("Typed_Char_toChar", .charLiteral(65534)),
            ("Typed_Char_code", .intLiteral(65534)),
            ("Typed_lit_code_toLong", .longLiteral(97)),
            ("Typed_uffff_code_toLong", .longLiteral(65535)),
            ("Typed_add_toLong", .longLiteral(-2147483647)),
            ("Typed_chain_toByte_toLong", .longLiteral(-24)),
            ("Typed_lit_int_toLong", .longLiteral(7)),
            ("Typed_neg_lit_toByte", .intLiteral(127)),
            ("Typed_lit_float_toInt", .intLiteral(3)),
            ("Typed_lit_double_toFloat", .floatLiteral(Double(Float(0.1)))),
            ("Typed_lit_char_toInt", .intLiteral(122)),
        ]
        var mismatches: [String] = []
        for (name, value) in expected {
            let symbol = try #require(sema.symbols.lookup(
                fqName: ["conversionConstants", name].map { ctx.interner.intern($0) }
            ))
            let actual = sema.symbols.constValueExprKind(for: symbol)
            if actual != value {
                mismatches.append("MISMATCH \(name) expected=\(value) actual=\(String(describing: actual))")
            }
        }
        #expect(mismatches.isEmpty, "\(mismatches.joined(separator: "\n"))")
        #expect(ctx.errorDiagnostics.isEmpty)
    }
}
