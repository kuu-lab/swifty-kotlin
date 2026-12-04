namespace ParserProofs.WasmRangeBoxType

def helperType : String → Option String
  | "__kk_op_rangeTo" | "__kk_op_rangeUntil" => some "IntRange"
  | "__kk_long_rangeTo" | "__kk_long_rangeUntil" => some "LongRange"
  | "__kk_char_rangeTo" | "__kk_char_rangeUntil" => some "CharRange"
  | "__kk_uint_rangeTo" | "__kk_uint_rangeUntil" => some "UIntRange"
  | "__kk_ulong_rangeTo" | "__kk_op_ulong_rangeUntil" => some "ULongRange"
  | "__kk_op_downTo" | "__kk_op_step" | "__kk_int_progression_fromClosedRange" =>
    some "IntProgression"
  | "__kk_long_progression_fromClosedRange" => some "LongProgression"
  | "__kk_char_range_step" | "__kk_char_progression_fromClosedRange" => some "CharProgression"
  | "__kk_uint_downTo" | "__kk_uint_step" | "__kk_uint_progression_fromClosedRange" =>
    some "UIntProgression"
  | "__kk_ulong_downTo" | "__kk_ulong_step" | "__kk_ulong_progression_fromClosedRange" =>
    some "ULongProgression"
  | _ => none

def classify (helper : String) : String :=
  "kotlin.ranges." ++ (helperType helper).getD "IntProgression"

theorem classify_unrecognized {helper : String} (h : helperType helper = none) :
    classify helper = "kotlin.ranges.IntProgression" := by
  simp [classify, h]

theorem unsignedStepConstructsProgression :
    classify "__kk_uint_step" = "kotlin.ranges.UIntProgression" ∧
    classify "__kk_ulong_step" = "kotlin.ranges.ULongProgression" ∧
    helperType "__kk_uint_range_step" = none ∧
    helperType "__kk_ulong_range_step" = none := by decide

theorem unsignedExclusiveRange :
    classify "__kk_uint_rangeUntil" = "kotlin.ranges.UIntRange" ∧
    classify "__kk_op_ulong_rangeUntil" = "kotlin.ranges.ULongRange" := by decide

end ParserProofs.WasmRangeBoxType
