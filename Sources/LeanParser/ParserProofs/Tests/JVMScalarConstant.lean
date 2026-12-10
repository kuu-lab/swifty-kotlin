/-
Exact decision matrix for JVM scalar constant selection.

These examples pin every primitive against every recognized member kind,
the companion-stripping shapes, the qualified and unqualified receiver
spelling outcomes, and the `java.lang.Math` origin rule. They are the
reference the Swift migration tests mirror through the generated bridge.
-/
import ParserProofs.JVMScalarConstant
import ParserProofs.Runtime.JVMScalarConstant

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
example : planAt (kotlinType "Byte") "MIN_VALUE" = some ⟨.int32, .byte, 0xFFFFFF80⟩ := by native_decide
example : planAt (kotlinType "Byte") "MAX_VALUE" = some ⟨.int32, .byte, 0x7F⟩ := by native_decide
example : planAt (kotlinType "Short") "MIN_VALUE" = some ⟨.int32, .short, 0xFFFF8000⟩ := by native_decide
example : planAt (kotlinType "Short") "MAX_VALUE" = some ⟨.int32, .short, 0x7FFF⟩ := by native_decide
example : planAt (kotlinType "Int") "MIN_VALUE" = some ⟨.int32, .int, 0x80000000⟩ := by native_decide
example : planAt (kotlinType "Int") "MAX_VALUE" = some ⟨.int32, .int, 0x7FFFFFFF⟩ := by native_decide
example : planAt (kotlinType "Long") "MIN_VALUE" = some ⟨.long64, .long, 0x8000000000000000⟩ := by native_decide
example : planAt (kotlinType "Long") "MAX_VALUE" = some ⟨.long64, .long, 0x7FFFFFFFFFFFFFFF⟩ := by native_decide

-- Unsigned boundaries: the UByte and UShort maxima sign extend through
-- their signed carriers, exactly like the legacy Int32(Int8/Int16) chain.
example : planAt (kotlinType "UByte") "MIN_VALUE" = some ⟨.int32, .ubyte, 0⟩ := by native_decide
example : planAt (kotlinType "UByte") "MAX_VALUE" = some ⟨.int32, .ubyte, 0xFFFFFFFF⟩ := by native_decide
example : planAt (kotlinType "UShort") "MIN_VALUE" = some ⟨.int32, .ushort, 0⟩ := by native_decide
example : planAt (kotlinType "UShort") "MAX_VALUE" = some ⟨.int32, .ushort, 0xFFFFFFFF⟩ := by native_decide
example : planAt (kotlinType "UInt") "MIN_VALUE" = some ⟨.int32, .uint, 0⟩ := by native_decide
example : planAt (kotlinType "UInt") "MAX_VALUE" = some ⟨.int32, .uint, 0xFFFFFFFF⟩ := by native_decide
example : planAt (kotlinType "ULong") "MIN_VALUE" = some ⟨.long64, .ulong, 0⟩ := by native_decide
example : planAt (kotlinType "ULong") "MAX_VALUE" = some ⟨.long64, .ulong, 0xFFFFFFFFFFFFFFFF⟩ := by native_decide

-- Char follows the unsigned boundary rule and owns the surrogate table.
example : planAt (kotlinType "Char") "MIN_VALUE" = some ⟨.int32, .char, 0⟩ := by native_decide
example : planAt (kotlinType "Char") "MAX_VALUE" = some ⟨.int32, .char, 0xFFFF⟩ := by native_decide
example : planAt (kotlinType "Char") "MIN_HIGH_SURROGATE" = some ⟨.int32, .char, 0xD800⟩ := by native_decide
example : planAt (kotlinType "Char") "MAX_HIGH_SURROGATE" = some ⟨.int32, .char, 0xDBFF⟩ := by native_decide
example : planAt (kotlinType "Char") "MIN_LOW_SURROGATE" = some ⟨.int32, .char, 0xDC00⟩ := by native_decide
example : planAt (kotlinType "Char") "MAX_LOW_SURROGATE" = some ⟨.int32, .char, 0xDFFF⟩ := by native_decide
example : planAt (kotlinType "Char") "MIN_SURROGATE" = some ⟨.int32, .char, 0xD800⟩ := by native_decide
example : planAt (kotlinType "Char") "MAX_SURROGATE" = some ⟨.int32, .char, 0xDFFF⟩ := by native_decide

-- Surrogate and floating members never leak onto other primitives.
example : planAt (kotlinType "Int") "MIN_SURROGATE" = none := by native_decide
example : planAt (kotlinType "Double") "MIN_SURROGATE" = none := by native_decide
example : planAt (kotlinType "Int") "NaN" = none := by native_decide
example : planAt (kotlinType "Long") "POSITIVE_INFINITY" = none := by native_decide
example : planAt (kotlinType "Char") "NaN" = none := by native_decide

-- Floating-point constants in emission width; MIN_VALUE is the least
-- nonzero magnitude, MAX_VALUE the greatest finite magnitude.
example : planAt (kotlinType "Float") "NaN" = some ⟨.float32, .float, 0x7FC00000⟩ := by native_decide
example : planAt (kotlinType "Float") "POSITIVE_INFINITY" = some ⟨.float32, .float, 0x7F800000⟩ := by native_decide
example : planAt (kotlinType "Float") "NEGATIVE_INFINITY" = some ⟨.float32, .float, 0xFF800000⟩ := by native_decide
example : planAt (kotlinType "Float") "MIN_VALUE" = some ⟨.float32, .float, 0x1⟩ := by native_decide
example : planAt (kotlinType "Float") "MAX_VALUE" = some ⟨.float32, .float, 0x7F7FFFFF⟩ := by native_decide
example : planAt (kotlinType "Double") "NaN" = some ⟨.double64, .double, 0x7FF8000000000000⟩ := by native_decide
example : planAt (kotlinType "Double") "POSITIVE_INFINITY" = some ⟨.double64, .double, 0x7FF0000000000000⟩ := by native_decide
example : planAt (kotlinType "Double") "NEGATIVE_INFINITY" = some ⟨.double64, .double, 0xFFF0000000000000⟩ := by native_decide
example : planAt (kotlinType "Double") "MIN_VALUE" = some ⟨.double64, .double, 0x1⟩ := by native_decide
example : planAt (kotlinType "Double") "MAX_VALUE" = some ⟨.double64, .double, 0x7FEFFFFFFFFFFFFF⟩ := by native_decide

-- Size members exist on every primitive, including the floating types,
-- and always carry the int type in the int32 form.
example : planAt (kotlinType "Byte") "SIZE_BITS" = some ⟨.int32, .int, 8⟩ := by native_decide
example : planAt (kotlinType "UByte") "SIZE_BITS" = some ⟨.int32, .int, 8⟩ := by native_decide
example : planAt (kotlinType "Char") "SIZE_BITS" = some ⟨.int32, .int, 16⟩ := by native_decide
example : planAt (kotlinType "Short") "SIZE_BITS" = some ⟨.int32, .int, 16⟩ := by native_decide
example : planAt (kotlinType "UShort") "SIZE_BITS" = some ⟨.int32, .int, 16⟩ := by native_decide
example : planAt (kotlinType "Int") "SIZE_BITS" = some ⟨.int32, .int, 32⟩ := by native_decide
example : planAt (kotlinType "UInt") "SIZE_BITS" = some ⟨.int32, .int, 32⟩ := by native_decide
example : planAt (kotlinType "Float") "SIZE_BITS" = some ⟨.int32, .int, 32⟩ := by native_decide
example : planAt (kotlinType "Long") "SIZE_BITS" = some ⟨.int32, .int, 64⟩ := by native_decide
example : planAt (kotlinType "ULong") "SIZE_BITS" = some ⟨.int32, .int, 64⟩ := by native_decide
example : planAt (kotlinType "Double") "SIZE_BITS" = some ⟨.int32, .int, 64⟩ := by native_decide
example : planAt (kotlinType "Int") "SIZE_BYTES" = some ⟨.int32, .int, 4⟩ := by native_decide
example : planAt (kotlinType "Long") "SIZE_BYTES" = some ⟨.int32, .int, 8⟩ := by native_decide
example : planAt (kotlinType "Byte") "SIZE_BYTES" = some ⟨.int32, .int, 1⟩ := by native_decide
example : planAt (kotlinType "Char") "SIZE_BYTES" = some ⟨.int32, .int, 2⟩ := by native_decide

-- The java.lang.Math path answers PI and E as double constants, requires
-- a non-user declaration site, and nothing else.
example : planAt mathPath "PI" true = some ⟨.double64, .double, 0x400921FB54442D18⟩ := by native_decide
example : planAt mathPath "E" true = some ⟨.double64, .double, 0x4005BF0A8B145769⟩ := by native_decide
example : planAt mathPath "PI" false = none := by native_decide
example : planAt mathPath "PI" = none := by native_decide
example : planAt mathPath "MAX_VALUE" true = none := by native_decide
example : planAt mathPath "pi" true = none := by native_decide

-- Companion stripping accepts exactly one trailing component; both the
-- plain and the companion-spelled receivers fold to the same constant.
example : planAt (kotlinCompanion "Int") "MAX_VALUE" = some ⟨.int32, .int, 0x7FFFFFFF⟩ := by native_decide
example : planAt (kotlinCompanion "Double") "NaN" = some ⟨.double64, .double, 0x7FF8000000000000⟩ := by native_decide
example : planAt [lit "java", lit "lang", lit "Math", lit "Companion"] "PI" true =
    some ⟨.double64, .double, 0x400921FB54442D18⟩ := by native_decide
example : planAt [lit "kotlin", lit "Int", lit "Companion", lit "Companion"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "Companion"] "MAX_VALUE" = none := by native_decide

-- Qualified-name shape and byte-exact case sensitivity: only exactly two
-- components headed by kotlin fold, so neither shadowing user packages nor
-- case variants or misspellings can produce a constant.
example : planAt [lit "kotlin"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "kotlin", lit "Int", lit "Extra"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "Kotlin", lit "Int"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "kotlin", lit "int"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "kotlin", lit "Integer"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "kotlin", lit "Boolean"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "kotlin", lit "String"] "MAX_VALUE" = none := by native_decide
example : planAt [lit "foo", lit "Int"] "MAX_VALUE" = none := by native_decide
example : planAt [] "MAX_VALUE" = none := by native_decide
example : planAt (kotlinType "Int") "max_value" = none := by native_decide
example : planAt (kotlinType "Int") "Max_Value" = none := by native_decide
example : planAt (kotlinType "Int") "MAX_VALUE " = none := by native_decide
example : planAt (kotlinType "Int") "" = none := by native_decide
example : planAt (kotlinType "Int") "SIZE_BITS_EXTRA" = none := by native_decide

-- Unknown member kinds never fold even on the floating types whose member
-- switch returns early.
example : planAt (kotlinType "Float") "INFINITY" = none := by native_decide
example : planAt (kotlinType "Double") "MIN" = none := by native_decide
example : planAt (kotlinType "Char") "MIN_HIGH" = none := by native_decide

-- The word-binding frame round trip: length-prefixed components plus the
-- trailing member bytes decode back to the same inputs, and the generated
-- `run` entrypoint answers the packed decision.
def frameByte (value : Nat) : List UInt8 :=
  [(value / 16777216).toUInt8, (value / 65536 % 256).toUInt8, (value / 256 % 256).toUInt8, (value % 256).toUInt8]

def frame (components : List (List UInt8)) (member : List UInt8) : ByteArray :=
  let body := frameByte components.length ++
    (components.flatMap fun component => frameByte component.length ++ component) ++ member
  ByteArray.mk body.toArray

example : decodeFrame (frame (kotlinType "Int") (lit "MAX_VALUE")).toList =
    some (kotlinType "Int", lit "MAX_VALUE") := by native_decide

example : run ⟨frame (kotlinType "Int") (lit "MAX_VALUE"), false⟩ = ⟨1, 0, 0x7FFFFFFF⟩ := by native_decide
example : run ⟨frame (kotlinType "ULong") (lit "MAX_VALUE"), false⟩ = ⟨2, 9, 0xFFFFFFFFFFFFFFFF⟩ := by native_decide
example : run ⟨frame (kotlinType "UShort") (lit "MAX_VALUE"), false⟩ = ⟨1, 11, 0xFFFFFFFF⟩ := by native_decide
example : run ⟨frame (kotlinType "Double") (lit "POSITIVE_INFINITY"), false⟩ =
    ⟨4, 3, 0x7FF0000000000000⟩ := by native_decide
example : run ⟨frame mathPath (lit "PI"), true⟩ = ⟨4, 3, 0x400921FB54442D18⟩ := by native_decide
example : run ⟨frame mathPath (lit "PI"), false⟩ = ⟨0, 0, 0⟩ := by native_decide
example : run ⟨frame (kotlinType "Int") (lit "UNKNOWN"), false⟩ = ⟨0, 0, 0⟩ := by native_decide
example : run ⟨ByteArray.mk #[0, 0], false⟩ = ⟨0, 0, 0⟩ := by native_decide

end ParserProofs.Tests.JVMScalarConstant
