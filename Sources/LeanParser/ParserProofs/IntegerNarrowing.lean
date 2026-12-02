set_option warningAsError true

namespace ParserProofs.IntegerNarrowing

inductive Operation where
  | other | add | sub | arithmetic | inv | shl | shr | ushr
deriving DecidableEq

inductive ResultKind where
  | other | byte | short | int | long | ubyte | ushort | uint | ulong | char
deriving DecidableEq

inductive ShiftCallee where
  | ishl | ishr | iushr | lshl | lshr | lushr
deriving DecidableEq

inductive Wrapper where
  | intNarrow | uintNarrow | intToUByte | intToUShort | intToChar
deriving DecidableEq

structure Plan where
  shift : Option ShiftCallee := none
  wrapper : Option Wrapper := none
deriving DecidableEq

/-- The operation stays as emitted unless the plan selects a width-specific shift. -/
def selectPlan (op : Operation) (kind : ResultKind) : Plan :=
  match op, kind with
  | .shl, .int => { shift := some .ishl }
  | .shr, .int => { shift := some .ishr }
  | .ushr, .int => { shift := some .iushr }
  | .shl, .uint => { shift := some .ishl, wrapper := some .uintNarrow }
  | .shr, .uint => { shift := some .iushr, wrapper := some .uintNarrow }
  | .shl, .long | .shl, .ulong => { shift := some .lshl }
  | .shr, .long => { shift := some .lshr }
  | .ushr, .long | .shr, .ulong => { shift := some .lushr }
  | .add, .int | .sub, .int | .arithmetic, .int | .inv, .int =>
    { wrapper := some .intNarrow }
  | .add, .uint | .sub, .uint | .arithmetic, .uint | .inv, .uint =>
    { wrapper := some .uintNarrow }
  | .inv, .ubyte => { wrapper := some .intToUByte }
  | .inv, .ushort => { wrapper := some .intToUShort }
  | .add, .char | .sub, .char => { wrapper := some .intToChar }
  | _, _ => {}

-- The previous Swift pass selected a shift from per-type tables and then
-- selected a wrapper using callee membership and the result type.
private def legacyShift (op : Operation) (kind : ResultKind) : Option ShiftCallee :=
  match kind with
  | .int => match op with
    | .shl => some .ishl | .shr => some .ishr | .ushr => some .iushr | _ => none
  | .long => match op with
    | .shl => some .lshl | .shr => some .lshr | .ushr => some .lushr | _ => none
  | .uint => match op with
    | .shl => some .ishl | .shr => some .iushr | _ => none
  | .ulong => match op with
    | .shl => some .lshl | .shr => some .lushr | _ => none
  | _ => none

private def isLegacyArithmetic : Operation → Bool
  | .add | .sub | .arithmetic | .inv => true
  | _ => false

private def legacyWrapper (op : Operation) (kind : ResultKind) : Option Wrapper :=
  match kind with
  | .int => if isLegacyArithmetic op then some .intNarrow else none
  | .uint =>
    if isLegacyArithmetic op || (legacyShift op kind).isSome then some .uintNarrow else none
  | .char => if op = .add ∨ op = .sub then some .intToChar else none
  | .ubyte => if op = .inv then some .intToUByte else none
  | .ushort => if op = .inv then some .intToUShort else none
  | _ => none

theorem selects_legacy_callees (op : Operation) (kind : ResultKind) :
    selectPlan op kind = ⟨legacyShift op kind, legacyWrapper op kind⟩ := by
  cases op <;> cases kind <;> rfl

def ResultKind.bitWidth : ResultKind → Option Nat
  | .byte | .ubyte => some 8
  | .short | .ushort | .char => some 16
  | .int | .uint => some 32
  | .long | .ulong => some 64
  | .other => none

def ShiftCallee.bitWidth : ShiftCallee → Nat
  | .ishl | .ishr | .iushr => 32
  | .lshl | .lshr | .lushr => 64

def Wrapper.resultKind : Wrapper → ResultKind
  | .intNarrow => .int
  | .uintNarrow => .uint
  | .intToUByte => .ubyte
  | .intToUShort => .ushort
  | .intToChar => .char

theorem wrapper_preserves_result_kind (op : Operation) (kind : ResultKind) (wrapper : Wrapper)
    (selected : (selectPlan op kind).wrapper = some wrapper) : wrapper.resultKind = kind := by
  cases op <;> cases kind <;> cases wrapper <;> simp_all [selectPlan, Wrapper.resultKind]

theorem shift_preserves_result_width (op : Operation) (kind : ResultKind) (shift : ShiftCallee)
    (selected : (selectPlan op kind).shift = some shift) : some shift.bitWidth = kind.bitWidth := by
  cases op <;> cases kind <;> cases shift <;>
    simp_all [selectPlan, ResultKind.bitWidth, ShiftCallee.bitWidth]

theorem unrelated_operation_is_unchanged (kind : ResultKind) :
    selectPlan .other kind = {} := by
  cases kind <;> rfl

theorem non_target_results_are_unchanged (op : Operation) :
    selectPlan op .other = {} ∧ selectPlan op .byte = {} ∧ selectPlan op .short = {} := by
  cases op <;> exact ⟨rfl, rfl, rfl⟩

end ParserProofs.IntegerNarrowing
