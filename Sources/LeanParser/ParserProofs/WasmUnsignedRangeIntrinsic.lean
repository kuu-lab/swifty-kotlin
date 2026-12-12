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
