import ParserProofs.Runtime.FrontendLiteralsRuntime
import ParserProofs.FrontendLiterals
import ParserProofs.ConstantEvaluationPlans
import ParserProofs.PlatformInterop
import ParserProofs.FrontendOperators

section

/- Original module: ComparableCharCompareToComponents. -/


-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Tests.ComparableCharCompareTo

open ParserProofs.ComparableCharCompareTo

private def cleanFacts (safeCall receiverNullable : Bool) : Facts := {
  singleArgument := true
  compareToName := true
  knownComparableCallee := true
  receiverShape := .directName
  receiverNonEscaping := true
  safeCall := safeCall
  receiverNullable := receiverNullable
}

example : route (cleanFacts false false) = .directPrimitiveCompare := by decide
example : route (cleanFacts true false) = .nullMergedPrimitiveCompare := by decide
example : unwrapReceiver (cleanFacts true true) = true := by decide
example : unwrapReceiver (cleanFacts true false) = false := by decide
example : usesNullableResult (cleanFacts true true) = true := by decide
example : defersArgumentEvaluation (cleanFacts true true) = true := by decide
example : usesNullableResult (cleanFacts false false) = false := by decide
example : defersArgumentEvaluation (cleanFacts false false) = false := by decide

example : route { cleanFacts false false with compareToName := false } = .fallback := by decide
example : route { cleanFacts false false with knownComparableCallee := false } = .fallback := by decide
example : route { cleanFacts false false with receiverShape := .other } = .fallback := by decide
example : route { cleanFacts false false with receiverNonEscaping := false } = .fallback := by decide
example : route { cleanFacts false false with singleArgument := false } = .fallback := by decide

example : route { cleanFacts true true with receiverShape := .nullAssertedName } =
    .nullMergedPrimitiveCompare := by decide
example : receiverShapeFromCode 99 = .other := by decide
example : routeCode .fallback = 0 := by decide
example : routeCode .directPrimitiveCompare = 1 := by decide
example : routeCode .nullMergedPrimitiveCompare = 2 := by decide

end ParserProofs.Tests.ComparableCharCompareTo
end

section
namespace ParserProofs.Tests.ComparableCharComponents

open ParserProofs.ComparableCharComponents

example : selectIndices 4 [(0, 1), (1, 2)] [] = [0, 1, 2, 3] := by decide
example : selectIndices 4 [(0, 1), (1, 2), (2, 0)] [1] = [3] := by decide
example : selectIndices 3 [(0, 1)] [2] = [0, 1] := by decide
example : selectIndices 4 [(0, 1), (1, 2)] [2] = [3] := by decide
example : selectIndices 5 [(2, 1), (0, 1), (3, 4)] [4] =
    selectIndices 5 [(3, 4), (1, 2), (1, 0)] [4] := by decide

private def componentWire (count edges bad : UInt64) (bytes : ByteArray) : Array UInt64 :=
  (ParserProofs.Runtime.ComparableCharComponents.run ⟨bytes, count, edges, bad⟩).words

#guard componentWire 0 0 0 ByteArray.empty == #[0]
#guard componentWire 1 0 0 ByteArray.empty == #[1, 0]
#guard componentWire 2 1 1 (ByteArray.mk #[0, 0, 1, 0, 1, 0]) == #[0]
#guard componentWire 4 0 0 ByteArray.empty == #[4, 0, 1, 2, 3]
#guard componentWire 4 2 1 (ByteArray.mk #[0, 0, 1, 0, 1, 0, 2, 0, 2, 0]) == #[1, 3]
#guard componentWire 4 3 1 (ByteArray.mk #[0, 0, 1, 0, 1, 0, 2, 0, 2, 0, 0, 0, 1, 0]) ==
  #[1, 3]
#guard componentWire 3 2 1 (ByteArray.mk #[0, 0, 1, 0, 2]) == #[3, 0, 1, 2]
#guard componentWire 3 0 1 (ByteArray.mk #[3, 0]) == #[3, 0, 1, 2]
#guard componentWire 3 0 1 (ByteArray.mk #[1, 0]) == #[2, 0, 2]

end ParserProofs.Tests.ComparableCharComponents
end

end

section

/- Original module: ConstantFloatingPointComparison. -/

namespace ParserProofs.Tests.ConstantFloatingPointComparison

open ParserProofs.ConstantFloatingPointComparison

theorem totalOrder_nan_equal {format : Format} {lhs rhs : UInt64}
    (left : isNaN format lhs = true) (right : isNaN format rhs = true) :
    totalOrder format lhs rhs = .eq := by
  simp [totalOrder, left, right]

theorem totalOrder_nan_last {format : Format} {lhs rhs : UInt64}
    (left : isNaN format lhs = true) (right : isNaN format rhs = false) :
    totalOrder format lhs rhs = .gt ∧ totalOrder format rhs lhs = .lt := by
  simp [totalOrder, left, right]

theorem ieee_nan_unordered {format : Format} {lhs rhs : UInt64}
    (nan : (isNaN format lhs || isNaN format rhs) = true) :
    order .ieee754 format lhs rhs = none := by
  simp [order, nan]

theorem unordered_only_matches_inequality (op : Comparison) :
    op.matches none = true ↔ op = .notEqual := by
  cases op <;> simp [Comparison.matches]

theorem const_signed_zero_order (format : Format) :
    order .constantEvaluation format format.signMask 0 = some .lt ∧
    order .constantEvaluation format 0 format.signMask = some .gt := by
  cases format <;> decide

theorem ieee_signed_zero_equal (format : Format) :
    order .ieee754 format format.signMask 0 = some .eq ∧
    order .ieee754 format 0 format.signMask = some .eq := by
  cases format <;> decide

theorem infinities_bound_finite_endpoints (format : Format) (semantics : Semantics) :
    let infinity := format.infinityMagnitude
    let sign := format.signMask
    order semantics format (sign ||| infinity) (sign ||| (infinity - 1)) = some .lt ∧
    order semantics format (infinity - 1) infinity = some .lt ∧
    order semantics format infinity infinity = some .eq := by
  cases format <;> cases semantics <;> decide

theorem smallest_subnormals_order (format : Format) (semantics : Semantics) :
    order semantics format (format.signMask ||| 1) format.signMask = some .lt ∧
    order semantics format 0 1 = some .lt := by
  cases format <;> cases semantics <;> decide

end ParserProofs.Tests.ConstantFloatingPointComparison

end

section

/- Original module: PlatformNumericCases. -/

section
namespace ParserProofs.Tests.ConstantIntegerArithmetic

open ParserProofs.ConstantIntegerArithmetic

private theorem width_le (width : Width) : width.bits ≤ 64 := by
  cases width <;> decide

theorem result_in_signed_range {width : Width} {op : Operation}
    {lhs rhs : BitVec 64} {result : BitVec width.bits}
    (_ : evaluate width op lhs rhs = some result) :
    -2 ^ (width.bits - 1) ≤ result.toInt ∧ result.toInt < 2 ^ (width.bits - 1) :=
  ⟨BitVec.le_toInt result, BitVec.toInt_lt⟩

private theorem narrow_wrapped (width : Width) (value : Int) :
    (value.bmod (2 ^ 64)).bmod (2 ^ width.bits) = value.bmod (2 ^ width.bits) :=
  Int.bmod_bmod_of_dvd (Nat.pow_dvd_pow _ (width_le width))

theorem add_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .add lhs rhs).map BitVec.toInt =
      some ((lhs.toInt + rhs.toInt).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_add, narrow_wrapped]

theorem subtract_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .subtract lhs rhs).map BitVec.toInt =
      some ((lhs.toInt - rhs.toInt).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_sub, narrow_wrapped]

theorem multiply_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .multiply lhs rhs).map BitVec.toInt =
      some ((lhs.toInt * rhs.toInt).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_mul, narrow_wrapped]

theorem fails_iff_zero_divisor (width : Width) (op : Operation) (lhs rhs : BitVec 64) :
    evaluate width op lhs rhs = none ↔ rhs = 0 ∧ (op = .divide ∨ op = .remainder) := by
  cases op <;> by_cases h : rhs = 0 <;> simp [evaluate, h]

theorem division_truncates (width : Width) (lhs rhs : BitVec 64) (h : rhs ≠ 0) :
    (evaluate width .divide lhs rhs).map BitVec.toInt =
      some ((lhs.toInt.tdiv rhs.toInt).bmod (2 ^ width.bits)) := by
  rw [evaluate, ite_eq_right h]
  simp

theorem remainder_truncates (width : Width) (lhs rhs : BitVec 64) (h : rhs ≠ 0) :
    (evaluate width .remainder lhs rhs).map BitVec.toInt =
      some ((lhs.toInt.tmod rhs.toInt).bmod (2 ^ width.bits)) := by
  rw [evaluate, ite_eq_right h]
  simp

theorem shift_count_is_masked (width : Width) (rhs : BitVec 64) :
    shiftCount width rhs = rhs.toNat &&& (width.bits - 1) := by
  cases width
  · exact (Nat.and_two_pow_sub_one_eq_mod rhs.toNat 5).symm
  · exact (Nat.and_two_pow_sub_one_eq_mod rhs.toNat 6).symm

theorem shift_count_in_range (width : Width) (rhs : BitVec 64) :
    shiftCount width rhs < width.bits :=
  Nat.mod_lt _ (by cases width <;> decide)

theorem left_shift_wraps (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .shl lhs rhs).map BitVec.toInt =
      some ((lhs.toNat <<< shiftCount width rhs : Int).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_shiftLeft, narrow_wrapped]

theorem arithmetic_shift_preserves_sign_before_narrowing (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .shr lhs rhs).map BitVec.toInt =
      some ((lhs.toInt >>> shiftCount width rhs).bmod (2 ^ width.bits)) := by
  simp only [evaluate, Option.map_some,
    BitVec.toInt_signExtend_eq_toInt_bmod_of_le _ (width_le width), BitVec.toInt_sshiftRight]

theorem logical_shift_uses_operand_width (width : Width) (lhs rhs : BitVec 64) :
    (evaluate width .ushr lhs rhs).map BitVec.toNat =
      some ((lhs.toNat % (2 ^ width.bits)) >>> shiftCount width rhs) := by
  simp [evaluate]

theorem min_divided_by_minus_one (width : Width) :
    (evaluate width .divide (BitVec.ofInt 64 (-2 ^ (width.bits - 1))) (-1)).map BitVec.toInt =
      some (-2 ^ (width.bits - 1)) := by
  cases width <;> decide

theorem min_remainder_by_minus_one (width : Width) :
    (evaluate width .remainder (BitVec.ofInt 64 (-2 ^ (width.bits - 1))) (-1)).map BitVec.toInt =
      some 0 := by
  cases width <;> decide

end ParserProofs.Tests.ConstantIntegerArithmetic

end

section
namespace ParserProofs.Tests.FloatingPointRangeContains

open ParserProofs.FloatingPointRangeContains

example : plan ⟨true, 10, 10, 10, 11, 0⟩ = .floatDirect := by decide
example : plan ⟨true, 10, 11, 10, 11, 17⟩ = .promoteFloatBoundsInclusive := by decide
example : plan ⟨true, 10, 11, 10, 11, 18⟩ = .promoteFloatBoundsExclusive := by decide
example : plan ⟨true, 10, 11, 10, 11, 0⟩ = .truncateValueToFloat := by decide
example : plan ⟨true, 10, 11, 10, 11, 19⟩ = .truncateValueToFloat := by decide
example : plan ⟨true, 11, 10, 10, 11, 0⟩ = .doubleDirect := by decide
example : plan ⟨true, 11, 11, 10, 11, 18⟩ = .doubleDirect := by decide
example : plan ⟨true, 12, 10, 10, 11, 0⟩ = .none := by decide
example : plan ⟨true, 10, 12, 10, 11, 0⟩ = .none := by decide
example : plan ⟨false, 10, 10, 10, 11, 0⟩ = .none := by decide
example : decodePlan (encodePlan .promoteFloatBoundsExclusive) = some .promoteFloatBoundsExclusive := by decide

end ParserProofs.Tests.FloatingPointRangeContains

end

end

section

/- Original module: PrefixUnaryDispatch. -/

namespace ParserProofs.Tests.PrefixUnaryDispatch

open ParserProofs

def bit (n : Nat) : Nat := 2 ^ n

#guard puDispatch (bit 0) 0 == puActionAnnotated
#guard puDispatch (bit 1) 0 == puActionDoubleNot
#guard puDispatch (bit 2) (bit 7) == puActionPostfixOrPrimary
#guard puDispatch (bit 2) (bit 8) == puActionPostfixOrPrimary
#guard puDispatch (bit 2) 0 == puActionLogicalNot
#guard puDispatch (bit 3) (bit 9) == puActionNegativeIntMin
#guard puDispatch (bit 3) 0 == puActionUnaryMinus
#guard puDispatch (bit 4) 0 == puActionUnaryPlus
#guard puDispatch (bit 6) 0 == puActionPrefixMutation
#guard puDispatch 0 0 == puActionPostfixOrPrimary

theorem plusplus_selects_prefix_mutation :
    puDispatch (bit 5) 0 = puActionPrefixMutation := by
  decide

end ParserProofs.Tests.PrefixUnaryDispatch

end

section

/-! ## FrontendLiteralCases -/

section
namespace ParserProofs.IntegerLiteral

private abbrev check (kind : Kind) (spelling : String) (expected : Result) : Prop :=
  decode kind spelling.toUTF8.toList = expected

example : check .int "2_147_483_647" (.int 2147483647) := by decide +kernel
example : check .int "0X8000_0000" (.long 2147483648) := by decide +kernel
example : check .int "-0x8000_0000" (.int (-2147483648)) := by decide +kernel
example : check .int "-2147483649" (.long (-2147483649)) := by decide +kernel
example : check .long "0B1l" (.long 1) := by decide +kernel
example : check .int "9223372036854775807" (.long 9223372036854775807) := by decide +kernel
example : check .int "9223372036854775808" .signedOverflow := by decide +kernel
example : check .long "-0x8000_0000_0000_0000L" (.long (-9223372036854775808)) := by decide +kernel
example : check .long "-9223372036854775809L" .signedOverflow := by decide +kernel
example : check .uint "0xFFFF_FFFFu" (.uint 4294967295) := by decide +kernel
example : check .uint "4294967296U" (.ulong 4294967296) := by decide +kernel
example : check .ulong "0b1uL" (.ulong 1) := by decide +kernel
example : check .ulong "0xFFFF_FFFF_FFFF_FFFFUL" (.ulong 18446744073709551615) := by decide +kernel
example : check .ulong "0x1_0000_0000_0000_0000uL" .invalidMagnitude := by decide +kernel
example : check .int "18446744073709551616" .invalidMagnitude := by decide +kernel
example : check .int "0x_" .invalidMagnitude := by decide +kernel
example : check .ulong "0B_UL" .invalidMagnitude := by decide +kernel
example : check .long "1.2e-3L" (.long 123) := by decide +kernel
example : isIntMinMagnitude "0X8000_0000".toUTF8.toList = true := by decide +kernel
example : isIntMinMagnitude "0o2147483648".toUTF8.toList = false := by decide +kernel

end ParserProofs.IntegerLiteral

end

section
namespace ParserProofs.Tests.RawStringLineEndings

open _root_.RawStringLineEndings

example :
    (normalize ⟨#[0x0A, 0x0D, 0x0D, 0x0A, 0x0A, 0x0D]⟩).data =
      #[0x0A, 0x0A, 0x0A, 0x0A, 0x0A] := by decide

example :
    (normalize ⟨#[0xC3, 0xA9, 0x00, 0x0D, 0x0A, 0xE2, 0x80, 0xA8]⟩).data =
      #[0xC3, 0xA9, 0x00, 0x0A, 0xE2, 0x80, 0xA8] := by decide

end ParserProofs.Tests.RawStringLineEndings

end

section
namespace ParserProofs.Tests.TemplateScan

open ParserProofs

private def bytes (s : String) : List UInt8 := s.toUTF8.toList

-- A lone `}` at depth 1 closes the template body at its exact position.
example : tsScanBody (bytes "}") 0 1 = .terminal [(3, 0, 1)] := by decide +kernel

-- Nested braces produce open/mid-close/final-close in order with exact ranges.
example : tsScanBody (bytes "{}}") 0 1 =
    .terminal [(1, 0, 1), (2, 1, 2), (3, 2, 3)] := by decide +kernel

-- A `}` inside a line comment never closes the template; scanning stops at the
-- real closing brace after the newline.
example : tsScanBody (bytes "// }\n}") 0 1 = .terminal [(3, 5, 6)] := by decide +kernel
example : tsScanBody (bytes "// }\r}") 0 1 = .terminal [(3, 5, 6)] := by decide +kernel
example : tsScanBody (bytes "// }\r\n}") 0 1 = .terminal [(3, 6, 7)] := by decide +kernel
example : tsScanBody (bytes "// }") 0 1 = .terminal [(4, 4, 4)] := by decide +kernel

-- A `}` inside a block comment never closes the template.
example : tsScanBody (bytes "/* } */ }") 0 1 = .terminal [(3, 8, 9)] := by decide +kernel

-- Nested block comments: the close inside the inner comment is inert and the
-- outer comment must close before scanning resumes.
example : tsScanBody (bytes "/* /* } */ } */ }") 0 1 = .terminal [(3, 16, 17)] := by decide +kernel

-- An unterminated block comment consumes to EOF; the template is unterminated
-- and stops exactly at the end of input.
example : tsScanBody (bytes "/* }") 0 1 = .terminal [(4, 4, 4)] := by decide +kernel

-- A `}` inside a backticked identifier never closes the template.
example : tsScanBody (bytes "`}` }") 0 1 = .terminal [(3, 4, 5)] := by decide +kernel

-- Quotes pause the scan *before* any byte inside the string is examined, so a
-- `}` inside a string can never be observed as a closing brace.
example : tsScanBody (bytes "\"}") 0 1 = .pause 1 [(5, 0, 1)] := by decide +kernel

-- Three quotes open a raw string pause of width 3.
example : tsScanBody (bytes "\"\"\"x") 0 1 = .pause 1 [(6, 0, 3)] := by decide +kernel

-- Exactly two quotes are still a normal string pause of width 1.
example : tsScanBody (bytes "\"\"x") 0 1 = .pause 1 [(5, 0, 1)] := by decide +kernel

-- A char literal quote pauses with width 1.
example : tsScanBody (bytes "'") 0 1 = .pause 1 [(7, 0, 1)] := by decide +kernel

-- `${` pauses for the nested template recursion.
example : tsScanBody (bytes "${") 0 1 = .pause 1 [(8, 0, 2)] := by decide +kernel

-- `$` not followed by `{` is plain content; scanning continues past it.
example : tsScanBody (bytes "$x}") 0 1 = .terminal [(3, 2, 3)] := by decide +kernel

-- EOF in normal mode is an unterminated stop exactly at the end of input.
example : tsScanBody (bytes "abc") 0 1 = .terminal [(4, 3, 3)] := by decide +kernel

-- Braces opened before a pause are reported in the paused depth so the host
-- can resume the scan with the correct depth.
example : tsScanBody (bytes "{ \"") 0 1 = .pause 2 [(1, 0, 1), (5, 2, 3)] := by decide +kernel

-- Resuming at depth 2: the first `}` is a mid-close, the second the final close.
example : tsScanBody (bytes "}}") 0 2 = .terminal [(2, 0, 1), (3, 1, 2)] := by decide +kernel

-- Content bytes including operator characters never close.
example : tsScanBody (bytes "a + b}") 0 1 = .terminal [(3, 5, 6)] := by decide +kernel

end ParserProofs.Tests.TemplateScan

end

end

section
namespace ParserProofs.Tests.SharedBracketScanner

open TypeArguments.FFI

private def traceElement (input : Input) (index : Nat) : StateM (List Nat) BracketResult := do
  modify fun seen => seen ++ [index]
  pure (identifierElement input index)

private def traceScan (kinds : List Kind) (start fuel : Nat) : BracketResult × List Nat :=
  let input := bracketInput kinds
  (scanBracket (m := StateM (List Nat)) input (traceElement input) start fuel).run []

#guard decide (traceScan [.closeBracket] 0 2 = (⟨true, 1⟩, []))
#guard decide (traceScan [.identifier, .comma, .identifier, .closeBracket] 0 5 = (⟨true, 4⟩, [0, 2]))
#guard decide (traceScan [.identifier, .comma, .identifier, .closeBracket] 0 1 = (⟨false, 2⟩, [0]))
#guard decide (traceScan [.identifier, .identifier, .closeBracket] 0 4 = (⟨false, 1⟩, [0]))
#guard decide (traceScan [.comma, .closeBracket] 0 3 = (⟨false, 0⟩, [0]))
#guard decide (traceScan [.identifier] 0 0 = (⟨false, 0⟩, []))
#guard decide (traceScan [.identifier] 1 2 = (⟨false, 1⟩, []))

end ParserProofs.Tests.SharedBracketScanner
end
