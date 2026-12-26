section

namespace ParserProofs.WasmReceiverShim

/-- Arity includes the receiver. Lazy delegation supplies the property
    owner and metadata as well, unlike a direct property read. -/
def select (owner member : String) (arity : Nat) : Option String :=
  match owner with
  | "kotlin.Lazy" | "kotlin.LazyImpl" | "kotlin.SynchronizedLazyImpl" | "kotlin.UnsafeLazyImpl" =>
    match member, arity with
    | "getValue", 3 | "get", 1 | "value", 1 => some "kk_lazy_get_value"
    | "isInitialized", 1 => some "kk_lazy_is_initialized"
    | _, _ => none
  | "kotlin.Result" =>
    match member, arity with
    | "isSuccess", 1 => some "kk_runtime_result_is_success"
    | "isFailure", 1 => some "kk_runtime_result_is_failure"
    | "getOrNull", 1 => some "kk_runtime_result_value_or_null"
    | "exceptionOrNull", 1 => some "kk_runtime_result_exception_or_null"
    | "getOrThrow", 1 => some "kk_runtime_result_get_or_throw"
    | "getOrDefault", 2 => some "kk_runtime_result_get_or_default"
    | "equals", 2 => some "kk_runtime_result_equals"
    | _, _ => none
  | _ => none

end ParserProofs.WasmReceiverShim

end

section

namespace ParserProofs.WasmStringShim

/-- The receiver and any trailing default-argument mask count towards arity.
    The first explicit argument selects Char vs String overloads. -/
def select (name : String) (arity : Nat) (isChar : Bool) : Option String := do
  let overload := fun (stem : String) => if isChar then stem ++ "_char" else stem
  match name with
  | "joinToString" | "joinToString$default" =>
    return if arity >= 7 then "__kk_wasm_join_to_string_full" else "__kk_string_joinToString"
  | _ =>
    let suffix ← match name with
      | "indexOf$default" => some (overload "index_of")
      | "lastIndexOf$default" =>
        some (overload "last_index_of" ++ if arity >= 5 then "" else "_nostart")
      | "contains$default" => some (overload "contains" ++ "_ic")
      | "startsWith$default" =>
        some (if arity >= 5 then "starts_with_at" else overload "starts_with")
      | "endsWith$default" => some (overload "ends_with")
      | "replace$default" => some (overload "replace")
      | "replaceFirst$default" => some (overload "replace_first")
      | "split$default" => some "split"
      | "repeat$default" => some "repeat"
      | "substring$default" => some "substring_to"
      | "substringAfter$default" => some (overload "substring_after")
      | "substringBefore$default" => some (overload "substring_before")
      | "substringAfterLast$default" => some (overload "substring_after_last")
      | "substringBeforeLast$default" => some (overload "substring_before_last")
      | "capitalize$default" => some "capitalize"
      | "decapitalize$default" => some "decapitalize"
      | _ => none
    return "__kk_wasm_string_" ++ suffix

end ParserProofs.WasmStringShim

end

section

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

end

section

namespace ParserProofs.WasmUnsignedRangeIntrinsic

inductive Receiver where
  | uint | ubyte | ushort | ulong
  | nominal (componentCount : Nat) (qualifiedName : String)

inductive Width where
  | uint | ulong
  deriving DecidableEq

def receiverWidth : Receiver → Option Width
  | .uint | .ubyte | .ushort => some .uint
  | .ulong => some .ulong
  | .nominal 3 "kotlin.ranges.UIntRange"
  | .nominal 3 "kotlin.ranges.UIntProgression"
  | .nominal 4 "kotlin.ranges.UIntProgression.Companion" => some .uint
  | .nominal 3 "kotlin.ranges.ULongRange"
  | .nominal 3 "kotlin.ranges.ULongProgression"
  | .nominal 4 "kotlin.ranges.ULongProgression.Companion" => some .ulong
  | .nominal _ _ => none

def helperName (width : Width) (member : String) (arity : Nat) : Option String :=
  let namePrefix := if width = .uint then "__kk_uint_" else "__kk_ulong_"
  match member, arity with
  | "iterator", 1 => some (namePrefix ++ "range_iterator")
  | "step", 1 => some (namePrefix ++ "range_step")
  | "step", 2 => some (namePrefix ++ "step")
  | "rangeTo", 2 => some (namePrefix ++ "rangeTo")
  | "until", 2 | "rangeUntil", 2 =>
    some (if width = .uint then "__kk_uint_rangeUntil" else "__kk_op_ulong_rangeUntil")
  | "downTo", 2 => some (namePrefix ++ "downTo")
  | "fromClosedRange", 4 => some (namePrefix ++ "progression_fromClosedRange")
  | _, _ => none

def select (receiver : Receiver) (member : String) (arity : Nat) : Option String :=
  (receiverWidth receiver).bind fun width => helperName width member arity

theorem noHelperWithoutUnsignedWidth (receiver : Receiver) (member : String) (arity : Nat)
    (h : receiverWidth receiver = none) : select receiver member arity = none := by
  simp [select, h]

theorem untilMatchesRangeUntil (receiver : Receiver) :
    select receiver "until" 2 = select receiver "rangeUntil" 2 := by
  cases h : receiverWidth receiver with
  | none => simp [select, h]
  | some width => simp [select, h, helperName]

end ParserProofs.WasmUnsignedRangeIntrinsic

end
