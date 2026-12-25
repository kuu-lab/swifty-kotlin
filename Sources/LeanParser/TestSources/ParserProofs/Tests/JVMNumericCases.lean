import ParserProofs.JVMNumeric
import ParserProofs.Runtime.JVMNumericRuntime

/- Original module: JVMNullableFloatingEquality. -/

namespace ParserProofs.Tests.JVMNullableFloatingEquality

open ParserProofs.JVMNullableFloatingEquality

example : decide .equal .floatWrapper .floatWrapper =
    { route := .nullableIEEE, kind := some .float, inverted := false } := by decide
example : decide .notEqual .doubleWrapper .primitiveDouble =
    { route := .nullableIEEE, kind := some .double, inverted := true } := by decide
example : (decide .equal .otherReference .floatWrapper).route = .fallback := by decide
example : (decide .equal .primitiveFloat .primitiveFloat).route = .fallback := by decide
example : (decide .nonEquality .floatWrapper .floatWrapper).route = .fallback := by decide

end ParserProofs.Tests.JVMNullableFloatingEquality

/- Original module: JVMScalarConstant. -/

/-
Exact decision matrix for JVM scalar constant selection.

These examples pin every primitive against every recognized member kind,
the companion-stripping shapes, the qualified and unqualified receiver
spelling outcomes, and the `java.lang.Math` origin rule. They are the
reference the Swift migration tests mirror through the generated bridge.
-/

namespace ParserProofs.Tests.JVMScalarConstant

open ParserProofs.JVMScalarConstant
open ParserProofs.Runtime.JVMScalarConstant

def kotlinType (name : String) : List (List UInt8) := [lit "kotlin", lit name]
def kotlinCompanion (name : String) : List (List UInt8) := [lit "kotlin", lit name, lit "Companion"]
def mathPath : List (List UInt8) := [lit "java", lit "lang", lit "Math"]

def planAt (components : List (List UInt8)) (member : String) (origin : Bool := false) :
    Option ConstantPlan :=
  selectConstant components (lit member) origin

-- Integral signed boundaries: byte, short, int, long keep two's complement
-- truncation in the int32 form, long emits the full 64-bit pattern.
example : planAt (kotlinType "Byte") "MIN_VALUE" = some ⟨.int32, .byte, 0xFFFFFF80⟩ := by decide +kernel
example : planAt (kotlinType "Byte") "MAX_VALUE" = some ⟨.int32, .byte, 0x7F⟩ := by decide +kernel
example : planAt (kotlinType "Short") "MIN_VALUE" = some ⟨.int32, .short, 0xFFFF8000⟩ := by decide +kernel
example : planAt (kotlinType "Short") "MAX_VALUE" = some ⟨.int32, .short, 0x7FFF⟩ := by decide +kernel
example : planAt (kotlinType "Int") "MIN_VALUE" = some ⟨.int32, .int, 0x80000000⟩ := by decide +kernel
example : planAt (kotlinType "Int") "MAX_VALUE" = some ⟨.int32, .int, 0x7FFFFFFF⟩ := by decide +kernel
example : planAt (kotlinType "Long") "MIN_VALUE" = some ⟨.long64, .long, 0x8000000000000000⟩ := by decide +kernel
example : planAt (kotlinType "Long") "MAX_VALUE" = some ⟨.long64, .long, 0x7FFFFFFFFFFFFFFF⟩ := by decide +kernel

-- Unsigned boundaries: the UByte and UShort maxima sign extend through
-- their signed carriers, exactly like the legacy Int32(Int8/Int16) chain.
example : planAt (kotlinType "UByte") "MIN_VALUE" = some ⟨.int32, .ubyte, 0⟩ := by decide +kernel
example : planAt (kotlinType "UByte") "MAX_VALUE" = some ⟨.int32, .ubyte, 0xFFFFFFFF⟩ := by decide +kernel
example : planAt (kotlinType "UShort") "MIN_VALUE" = some ⟨.int32, .ushort, 0⟩ := by decide +kernel
example : planAt (kotlinType "UShort") "MAX_VALUE" = some ⟨.int32, .ushort, 0xFFFFFFFF⟩ := by decide +kernel
example : planAt (kotlinType "UInt") "MIN_VALUE" = some ⟨.int32, .uint, 0⟩ := by decide +kernel
example : planAt (kotlinType "UInt") "MAX_VALUE" = some ⟨.int32, .uint, 0xFFFFFFFF⟩ := by decide +kernel
example : planAt (kotlinType "ULong") "MIN_VALUE" = some ⟨.long64, .ulong, 0⟩ := by decide +kernel
example : planAt (kotlinType "ULong") "MAX_VALUE" = some ⟨.long64, .ulong, 0xFFFFFFFFFFFFFFFF⟩ := by decide +kernel

-- Char follows the unsigned boundary rule and owns the surrogate table.
example : planAt (kotlinType "Char") "MIN_VALUE" = some ⟨.int32, .char, 0⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MAX_VALUE" = some ⟨.int32, .char, 0xFFFF⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MIN_HIGH_SURROGATE" = some ⟨.int32, .char, 0xD800⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MAX_HIGH_SURROGATE" = some ⟨.int32, .char, 0xDBFF⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MIN_LOW_SURROGATE" = some ⟨.int32, .char, 0xDC00⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MAX_LOW_SURROGATE" = some ⟨.int32, .char, 0xDFFF⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MIN_SURROGATE" = some ⟨.int32, .char, 0xD800⟩ := by decide +kernel
example : planAt (kotlinType "Char") "MAX_SURROGATE" = some ⟨.int32, .char, 0xDFFF⟩ := by decide +kernel

-- Surrogate and floating members never leak onto other primitives.
example : planAt (kotlinType "Int") "MIN_SURROGATE" = none := by decide +kernel
example : planAt (kotlinType "Double") "MIN_SURROGATE" = none := by decide +kernel
example : planAt (kotlinType "Int") "NaN" = none := by decide +kernel
example : planAt (kotlinType "Long") "POSITIVE_INFINITY" = none := by decide +kernel
example : planAt (kotlinType "Char") "NaN" = none := by decide +kernel

-- Floating-point constants in emission width; MIN_VALUE is the least
-- nonzero magnitude, MAX_VALUE the greatest finite magnitude.
example : planAt (kotlinType "Float") "NaN" = some ⟨.float32, .float, 0x7FC00000⟩ := by decide +kernel
example : planAt (kotlinType "Float") "POSITIVE_INFINITY" = some ⟨.float32, .float, 0x7F800000⟩ := by decide +kernel
example : planAt (kotlinType "Float") "NEGATIVE_INFINITY" = some ⟨.float32, .float, 0xFF800000⟩ := by decide +kernel
example : planAt (kotlinType "Float") "MIN_VALUE" = some ⟨.float32, .float, 0x1⟩ := by decide +kernel
example : planAt (kotlinType "Float") "MAX_VALUE" = some ⟨.float32, .float, 0x7F7FFFFF⟩ := by decide +kernel
example : planAt (kotlinType "Double") "NaN" = some ⟨.double64, .double, 0x7FF8000000000000⟩ := by decide +kernel
example : planAt (kotlinType "Double") "POSITIVE_INFINITY" = some ⟨.double64, .double, 0x7FF0000000000000⟩ := by decide +kernel
example : planAt (kotlinType "Double") "NEGATIVE_INFINITY" = some ⟨.double64, .double, 0xFFF0000000000000⟩ := by decide +kernel
example : planAt (kotlinType "Double") "MIN_VALUE" = some ⟨.double64, .double, 0x1⟩ := by decide +kernel
example : planAt (kotlinType "Double") "MAX_VALUE" = some ⟨.double64, .double, 0x7FEFFFFFFFFFFFFF⟩ := by decide +kernel

-- Size members exist on every primitive, including the floating types,
-- and always carry the int type in the int32 form.
example : planAt (kotlinType "Byte") "SIZE_BITS" = some ⟨.int32, .int, 8⟩ := by decide +kernel
example : planAt (kotlinType "UByte") "SIZE_BITS" = some ⟨.int32, .int, 8⟩ := by decide +kernel
example : planAt (kotlinType "Char") "SIZE_BITS" = some ⟨.int32, .int, 16⟩ := by decide +kernel
example : planAt (kotlinType "Short") "SIZE_BITS" = some ⟨.int32, .int, 16⟩ := by decide +kernel
example : planAt (kotlinType "UShort") "SIZE_BITS" = some ⟨.int32, .int, 16⟩ := by decide +kernel
example : planAt (kotlinType "Int") "SIZE_BITS" = some ⟨.int32, .int, 32⟩ := by decide +kernel
example : planAt (kotlinType "UInt") "SIZE_BITS" = some ⟨.int32, .int, 32⟩ := by decide +kernel
example : planAt (kotlinType "Float") "SIZE_BITS" = some ⟨.int32, .int, 32⟩ := by decide +kernel
example : planAt (kotlinType "Long") "SIZE_BITS" = some ⟨.int32, .int, 64⟩ := by decide +kernel
example : planAt (kotlinType "ULong") "SIZE_BITS" = some ⟨.int32, .int, 64⟩ := by decide +kernel
example : planAt (kotlinType "Double") "SIZE_BITS" = some ⟨.int32, .int, 64⟩ := by decide +kernel
example : planAt (kotlinType "Int") "SIZE_BYTES" = some ⟨.int32, .int, 4⟩ := by decide +kernel
example : planAt (kotlinType "Long") "SIZE_BYTES" = some ⟨.int32, .int, 8⟩ := by decide +kernel
example : planAt (kotlinType "Byte") "SIZE_BYTES" = some ⟨.int32, .int, 1⟩ := by decide +kernel
example : planAt (kotlinType "Char") "SIZE_BYTES" = some ⟨.int32, .int, 2⟩ := by decide +kernel

-- The java.lang.Math path answers PI and E as double constants, requires
-- a non-user declaration site, and nothing else.
example : planAt mathPath "PI" true = some ⟨.double64, .double, 0x400921FB54442D18⟩ := by decide +kernel
example : planAt mathPath "E" true = some ⟨.double64, .double, 0x4005BF0A8B145769⟩ := by decide +kernel
example : planAt mathPath "PI" false = none := by decide +kernel
example : planAt mathPath "PI" = none := by decide +kernel
example : planAt mathPath "MAX_VALUE" true = none := by decide +kernel
example : planAt mathPath "pi" true = none := by decide +kernel

-- Companion stripping accepts exactly one trailing component; both the
-- plain and the companion-spelled receivers fold to the same constant.
example : planAt (kotlinCompanion "Int") "MAX_VALUE" = some ⟨.int32, .int, 0x7FFFFFFF⟩ := by decide +kernel
example : planAt (kotlinCompanion "Double") "NaN" = some ⟨.double64, .double, 0x7FF8000000000000⟩ := by decide +kernel
example : planAt [lit "java", lit "lang", lit "Math", lit "Companion"] "PI" true =
    some ⟨.double64, .double, 0x400921FB54442D18⟩ := by decide +kernel
example : planAt [lit "kotlin", lit "Int", lit "Companion", lit "Companion"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "Companion"] "MAX_VALUE" = none := by decide +kernel

-- Qualified-name shape and byte-exact case sensitivity: only exactly two
-- components headed by kotlin fold, so neither shadowing user packages nor
-- case variants or misspellings can produce a constant.
example : planAt [lit "kotlin"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "kotlin", lit "Int", lit "Extra"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "Kotlin", lit "Int"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "kotlin", lit "int"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "kotlin", lit "Integer"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "kotlin", lit "Boolean"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "kotlin", lit "String"] "MAX_VALUE" = none := by decide +kernel
example : planAt [lit "foo", lit "Int"] "MAX_VALUE" = none := by decide +kernel
example : planAt [] "MAX_VALUE" = none := by decide
example : planAt (kotlinType "Int") "max_value" = none := by decide +kernel
example : planAt (kotlinType "Int") "Max_Value" = none := by decide +kernel
example : planAt (kotlinType "Int") "MAX_VALUE " = none := by decide +kernel
example : planAt (kotlinType "Int") "" = none := by decide +kernel
example : planAt (kotlinType "Int") "SIZE_BITS_EXTRA" = none := by decide +kernel

-- Unknown member kinds never fold even on the floating types whose member
-- switch returns early.
example : planAt (kotlinType "Float") "INFINITY" = none := by decide +kernel
example : planAt (kotlinType "Double") "MIN" = none := by decide +kernel
example : planAt (kotlinType "Char") "MIN_HIGH" = none := by decide +kernel

-- The word-binding frame round trip: length-prefixed components plus the
-- trailing member bytes decode back to the same inputs, and the generated
-- `run` entrypoint answers the packed decision.
def frameByte (value : Nat) : List UInt8 :=
  [(value / 16777216).toUInt8, (value / 65536 % 256).toUInt8, (value / 256 % 256).toUInt8, (value % 256).toUInt8]

def frame (components : List (List UInt8)) (member : List UInt8) : ByteArray :=
  let body := frameByte components.length ++
    (components.flatMap fun component => frameByte component.length ++ component) ++ member
  body.toByteArray

example : decodeFrame (frame (kotlinType "Int") (lit "MAX_VALUE")).toList =
    some (kotlinType "Int", lit "MAX_VALUE") := by decide +kernel

-- Preserve component order, empty components, member tail, and strict truncation.
example : decodeFrame (frame [[], lit "A", [], lit "B"] (lit "tail")).toList =
    some ([[], lit "A", [], lit "B"], lit "tail") := by decide +kernel
example : decodeFrame (frame [] (lit "member")).toList = some ([], lit "member") := by decide +kernel
example : readComponents 0 [255, 1] = some ([], [255, 1]) := by decide +kernel
example : readComponents 1 [0, 0, 0] = none := by decide +kernel
example : readComponents 1 [0, 0, 0, 2, 65] = none := by decide +kernel
example : readComponents 2 [0, 0, 0, 1, 65, 0, 0, 0] = none := by decide +kernel
example : decodeFrame [255, 255, 255, 255] = none := by decide +kernel

example : run ⟨frame (kotlinType "Int") (lit "MAX_VALUE"), false⟩ = ⟨1, 0, 0x7FFFFFFF⟩ := by decide +kernel
example : run ⟨frame (kotlinType "ULong") (lit "MAX_VALUE"), false⟩ = ⟨2, 9, 0xFFFFFFFFFFFFFFFF⟩ := by decide +kernel
example : run ⟨frame (kotlinType "UShort") (lit "MAX_VALUE"), false⟩ = ⟨1, 11, 0xFFFFFFFF⟩ := by decide +kernel
example : run ⟨frame (kotlinType "Double") (lit "POSITIVE_INFINITY"), false⟩ =
    ⟨4, 3, 0x7FF0000000000000⟩ := by decide +kernel
example : run ⟨frame mathPath (lit "PI"), true⟩ = ⟨4, 3, 0x400921FB54442D18⟩ := by decide +kernel
example : run ⟨frame mathPath (lit "PI"), false⟩ = ⟨0, 0, 0⟩ := by decide +kernel
example : run ⟨frame (kotlinType "Int") (lit "UNKNOWN"), false⟩ = ⟨0, 0, 0⟩ := by decide +kernel
example : run ⟨ByteArray.mk #[0, 0], false⟩ = ⟨0, 0, 0⟩ := by decide +kernel

end ParserProofs.Tests.JVMScalarConstant

namespace ParserProofs.Tests.JVMBitIntrinsics

open ParserProofs.Runtime.JVMBitIntrinsics

example : select "kotlin.toRawBits" 2 .bundledStdlib .float "" 0 0 false = some .floatToRawIntBits := by decide
example : select "kotlin.toBits" 2 .bundledStdlib .float "" 0 0 false = some .floatToIntBits := by decide
example : select "kotlin.toRawBits" 2 .residualStdlib .double "" 0 0 false = some .doubleToRawLongBits := by decide
example : select "kotlin.toBits" 2 .residualStdlib .double "" 0 0 false = some .doubleToLongBits := by decide
example : select "kotlin.fromBits" 2 .residualStdlib .other "kotlin.Float.Companion" 3 1 false = some .intBitsToFloat := by decide
example : select "kotlin.fromBits" 2 .synthetic .other "kotlin.Double.Companion" 3 1 false = some .longBitsToDouble := by decide
example : select "kotlin.fromBits" 2 .residualStdlib .other "other.Float.Companion" 3 1 false = none := by decide
example : select "kotlin.toBits" 1 .bundledStdlib .float "" 0 0 false = none := by decide
example : select "ext.toBits" 2 .residualStdlib .float "" 0 0 false = none := by decide


-- The generated scan has one byte sequence and an explicit split.
example : (run ⟨"kotlin.toBits".toUTF8, 13, 2, 1, 1, 0, 0, false⟩).tag = 2 := by decide
example : (run ⟨"kotlin.fromBitskotlin.Double.Companion".toUTF8, 15, 2, 1, 0, 3, 1, false⟩).tag = 6 := by decide
example : (run ⟨⟨#[255]⟩, 1, 2, 1, 1, 0, 0, false⟩).tag = 0 := by decide
example : (run ⟨⟨#[]⟩, 1, 2, 1, 1, 0, 0, false⟩).tag = 255 := by decide
end ParserProofs.Tests.JVMBitIntrinsics
