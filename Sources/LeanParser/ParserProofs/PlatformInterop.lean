import Init.Data.BitVec.Lemmas
import Init.Omega
import ParserProofs.FrontendOperators
import ParserProofs.OverrideVisibility

namespace ParserProofs.CollectionFallbackElement

structure Nominal where
  isMap : Bool
  argumentCount : Nat
  firstArgument : Option UInt64
  secondArgument : Option UInt64
  primitiveElement : Option UInt64

inductive Node where
  | ignored
  | intersection (parts : List Nat)
  | parameter (bounds : List Nat)
  | nominal (candidate : Nominal)

inductive Selection where
  | element (type : UInt64)
  | entry (key value : UInt64)
  deriving DecidableEq

private def firstNominal (nodes : Array Node) :
    Nat → List Nat → Array (Option Nat) → Nat → Option Nominal
  | 0, _, _, _ => none
  | _ + 1, [], _, _ => none
  | fuel + 1, index :: pending, visited, generation =>
    match nodes[index]? with
    | some (.nominal candidate) => some candidate
    | some (.intersection parts) =>
      if visited[index]?.join == some generation then
        firstNominal nodes fuel pending visited generation
      else
        firstNominal nodes fuel (parts ++ pending) (visited.set! index (some generation)) generation
    | some (.parameter bounds) =>
      if visited[index]?.join.isSome then
        firstNominal nodes fuel pending visited generation
      else
        firstNominal nodes fuel (bounds ++ pending) (visited.set! index (some generation)) (generation + 1)
    | _ => firstNominal nodes fuel pending visited generation

private def selectNominal (candidate : Nominal) (any : UInt64) (hasEntry : Bool) : Selection :=
  if candidate.isMap && candidate.argumentCount == 2 then
    if hasEntry then
      .entry (candidate.firstArgument.getD any) (candidate.secondArgument.getD any)
    else
      .element any
  else if candidate.argumentCount == 0 then
    .element (candidate.primitiveElement.getD any)
  else
    .element (candidate.firstArgument.getD any)

def select (nodes : Array Node) (any : UInt64) (rangeElement : Option UInt64)
    (hasEntry : Bool) : Selection :=
  match rangeElement with
  | some type => .element type
  | none =>
    let (edges, parameters) := nodes.foldl (fun (edges, parameters) node =>
      match node with
      | .intersection parts => (edges + parts.length, parameters)
      | .parameter bounds => (edges + bounds.length, parameters + 1)
      | _ => (edges, parameters)) (0, 0)
    -- Intersections can be re-entered after visiting another parameter.
    -- Each edge enters the worklist at most once per set of seen parameters.
    let visits := 1 + edges * (parameters + 1)
    match firstNominal nodes visits [0] (Array.replicate nodes.size none) 0 with
    | some candidate => selectNominal candidate any hasEntry
    | none => .element any

theorem range_precedes_nominal (nodes : Array Node) (any type : UInt64) (hasEntry : Bool) :
    select nodes any (some type) hasEntry = .element type := rfl

example : select #[.parameter [1, 3], .parameter [0, 2],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

example : select #[.intersection [1, 2], .nominal ⟨false, 1, none, none, none⟩,
    .nominal ⟨false, 1, some 9, none, none⟩] 0 none false = .element 0 := by decide

example : select #[.nominal ⟨true, 2, none, some 9, none⟩] 0 none true = .entry 0 9 := by decide

example : select #[.nominal ⟨true, 2, some 5, some 9, none⟩] 0 none false = .element 0 := by decide

example : select #[.intersection [1, 2], .parameter [0, 3],
    .nominal ⟨false, 1, some 5, none, none⟩, .nominal ⟨false, 1, some 9, none, none⟩]
    0 none false = .element 5 := by decide

end ParserProofs.CollectionFallbackElement

namespace ParserProofs.ConstantIntegerArithmetic

inductive Width where
  | int32 | int64

def Width.bits : Width → Nat
  | .int32 => 32
  | .int64 => 64

inductive Operation where
  | add | subtract | multiply | divide | remainder
  | bitwiseAnd | bitwiseOr | bitwiseXor | shl | shr | ushr
  | signedNarrow | unsignedNarrow | narrowedShr

def shiftCount (width : Width) (rhs : BitVec 64) : Nat :=
  rhs.toNat % width.bits

-- KIR carries signed operands in 64-bit slots. Signed division, remainder,
-- and arithmetic right shift consume those slots before narrowing the result.
def evaluate (width : Width) (op : Operation) (lhs rhs : BitVec 64) :
    Option (BitVec width.bits) :=
  match op with
  | .add => some ((lhs + rhs).signExtend width.bits)
  | .subtract => some ((lhs - rhs).signExtend width.bits)
  | .multiply => some ((lhs * rhs).signExtend width.bits)
  | .divide =>
    if rhs = 0 then none else some (BitVec.ofInt width.bits (lhs.toInt.tdiv rhs.toInt))
  | .remainder =>
    if rhs = 0 then none else some (BitVec.ofInt width.bits (lhs.toInt.tmod rhs.toInt))
  | .bitwiseAnd => some ((lhs &&& rhs).signExtend width.bits)
  | .bitwiseOr => some ((lhs ||| rhs).signExtend width.bits)
  | .bitwiseXor => some ((lhs ^^^ rhs).signExtend width.bits)
  | .shl => some ((lhs <<< shiftCount width rhs).signExtend width.bits)
  | .shr => some ((lhs.sshiftRight (shiftCount width rhs)).signExtend width.bits)
  | .ushr => some ((lhs.setWidth width.bits) >>> shiftCount width rhs)
  | .signedNarrow | .unsignedNarrow => some (lhs.setWidth width.bits)
  | .narrowedShr => some ((lhs.setWidth width.bits).sshiftRight (shiftCount width rhs))

def evaluateWord (width : Width) (op : Operation) (lhs rhs : BitVec 64) : Option (BitVec 64) :=
  (evaluate width op lhs rhs).map fun result =>
    match op with
    | .unsignedNarrow => result.zeroExtend 64
    | _ => result.signExtend 64

end ParserProofs.ConstantIntegerArithmetic

namespace ParserProofs.FloatingPointRangeContains

open ParserProofs.BinaryOperators

/-- The membership lowering plan selected for a floating-point range.
    `promoteFloatBounds` keeps a Double operand at Double precision for a
    syntactic Float range literal; stored ranges use the source overload's
    narrowing conversion instead. -/
inductive Plan where
  | none
  | floatDirect
  | truncateValueToFloat
  | doubleDirect
  | promoteFloatBoundsInclusive
  | promoteFloatBoundsExclusive
  deriving DecidableEq, Repr

structure Input where
  hasElementType : Bool
  elementType : UInt64
  valueType : UInt64
  floatType : UInt64
  doubleType : UInt64
  rangeOperator : UInt8
  deriving DecidableEq, Repr

def encodePlan : Plan → UInt8
  | .none => 0
  | .floatDirect => 1
  | .truncateValueToFloat => 2
  | .doubleDirect => 3
  | .promoteFloatBoundsInclusive => 4
  | .promoteFloatBoundsExclusive => 5

def decodePlan : UInt8 → Option Plan
  | 0 => some .none
  | 1 => some .floatDirect
  | 2 => some .truncateValueToFloat
  | 3 => some .doubleDirect
  | 4 => some .promoteFloatBoundsInclusive
  | 5 => some .promoteFloatBoundsExclusive
  | _ => none

def rangeToCode : UInt8 := UInt8.ofNat (operatorCode .rangeTo)
def rangeUntilCode : UInt8 := UInt8.ofNat (operatorCode .rangeUntil)

def plan (input : Input) : Plan :=
  if !input.hasElementType then
    .none
  else if input.elementType == input.floatType then
    if input.valueType == input.floatType then
      .floatDirect
    else if input.valueType == input.doubleType then
      if input.rangeOperator == rangeToCode then
        .promoteFloatBoundsInclusive
      else if input.rangeOperator == rangeUntilCode then
        .promoteFloatBoundsExclusive
      else
        .truncateValueToFloat
    else
      .none
  else if input.elementType == input.doubleType then
    if input.valueType == input.doubleType || input.valueType == input.floatType then
      .doubleDirect
    else
      .none
  else
    .none

theorem decode_encode_plan (result : Plan) :
    decodePlan (encodePlan result) = some result := by
  cases result <;> rfl

theorem missing_element_type_has_no_plan (input : Input)
    (h : input.hasElementType = false) :
    plan input = .none := by
  simp [plan, h]

theorem float_range_with_float_value_is_direct (input : Input)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.floatType) :
    plan input = .floatDirect := by
  simp [plan, present, element, value]

theorem float_range_with_other_value_has_no_plan (input : Input)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (notFloat : input.valueType ≠ input.floatType)
    (notDouble : input.valueType ≠ input.doubleType) :
    plan input = .none := by
  simp [plan, present, element, notFloat, notDouble]

theorem direct_float_range_to_promotes_bounds_inclusively (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.doubleType)
    (op : input.rangeOperator = rangeToCode) :
    plan input = .promoteFloatBoundsInclusive := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, op, distinctReverse]

theorem direct_float_range_until_promotes_bounds_exclusively (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.doubleType)
    (op : input.rangeOperator = rangeUntilCode) :
    plan input = .promoteFloatBoundsExclusive := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, op, rangeToCode, rangeUntilCode, operatorCode, distinctReverse]

theorem stored_float_range_truncates_double_value (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.floatType)
    (value : input.valueType = input.doubleType)
    (notRangeTo : input.rangeOperator ≠ rangeToCode)
    (notRangeUntil : input.rangeOperator ≠ rangeUntilCode) :
    plan input = .truncateValueToFloat := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, notRangeTo, notRangeUntil, distinctReverse]

theorem double_range_with_double_value_is_direct (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.doubleType)
    (value : input.valueType = input.doubleType) :
    plan input = .doubleDirect := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, distinctReverse]

theorem double_range_widens_float_value (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.doubleType)
    (value : input.valueType = input.floatType) :
    plan input = .doubleDirect := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, value, distinctReverse]

theorem double_range_with_other_value_has_no_plan (input : Input)
    (distinctTypes : input.floatType ≠ input.doubleType)
    (present : input.hasElementType = true)
    (element : input.elementType = input.doubleType)
    (notFloat : input.valueType ≠ input.floatType)
    (notDouble : input.valueType ≠ input.doubleType) :
    plan input = .none := by
  have distinctReverse : input.doubleType ≠ input.floatType := fun h => distinctTypes h.symm
  simp [plan, present, element, notFloat, notDouble, distinctReverse]

theorem non_floating_element_type_has_no_plan (input : Input)
    (present : input.hasElementType = true)
    (notFloat : input.elementType ≠ input.floatType)
    (notDouble : input.elementType ≠ input.doubleType) :
    plan input = .none := by
  simp [plan, present, notFloat, notDouble]

theorem canonical_decision_matrix :
    plan ⟨true, 10, 10, 10, 11, 0⟩ = .floatDirect ∧
    plan ⟨true, 10, 11, 10, 11, UInt8.ofNat (operatorCode .rangeTo)⟩ = .promoteFloatBoundsInclusive ∧
    plan ⟨true, 10, 11, 10, 11, UInt8.ofNat (operatorCode .rangeUntil)⟩ = .promoteFloatBoundsExclusive ∧
    plan ⟨true, 10, 11, 10, 11, 0⟩ = .truncateValueToFloat ∧
    plan ⟨true, 11, 11, 10, 11, 0⟩ = .doubleDirect ∧
    plan ⟨true, 11, 10, 10, 11, 0⟩ = .doubleDirect ∧
    plan ⟨true, 12, 10, 10, 11, 0⟩ = .none ∧
    plan ⟨false, 10, 10, 10, 11, 0⟩ = .none := by
  decide

end ParserProofs.FloatingPointRangeContains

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

set_option warningAsError true

namespace ParserProofs.IntroducedAtPlans

structure Parameter where
  versionCode : Nat
  hasDefault : Bool
  isVararg : Bool
  deriving Repr, DecidableEq

structure Plan where
  indices : List Nat
  preservesDefaults : Bool
  deriving Repr, DecidableEq

def parseParams : List UInt8 → Nat → List Parameter
  | _, 0 => []
  | flags :: rankLo :: rankHi :: rest, count + 1 =>
    let flagsNat := flags.toNat
    ⟨if flagsNat % 2 == 1 then rankLo.toNat + rankHi.toNat * 256 else 0,
     (flagsNat / 2) % 2 == 1,
     (flagsNat / 4) % 2 == 1⟩ :: parseParams rest count
  | _, _ + 1 => []

def validParameters (params : List Parameter) : Bool :=
  params.all fun param => param.versionCode == 0 || (param.hasDefault && !param.isVararg)

def retainAt (threshold : Option Nat) (param : Parameter) : Bool :=
  if param.versionCode == 0 then
    true
  else
    match threshold with
    | none => false
    | some rank => param.versionCode != 0 && param.versionCode - 1 ≤ rank

def retainedIndicesFrom (params : List Parameter) (threshold : Option Nat) (index : Nat) : List Nat :=
  match params with
  | [] => []
  | param :: rest =>
    if retainAt threshold param then
      index :: retainedIndicesFrom rest threshold (index + 1)
    else
      retainedIndicesFrom rest threshold (index + 1)

def retainedIndices (params : List Parameter) (threshold : Option Nat) : List Nat :=
  retainedIndicesFrom params threshold 0

def containsNat (values : List Nat) (needle : Nat) : Bool :=
  values.contains needle

def stableDefaultIndicesFrom (params : List Parameter) (retained : List Nat) (sourceIndex wrapperIndex : Nat) : Bool :=
  match params with
  | [] => true
  | param :: rest =>
    if containsNat retained sourceIndex then
      (!param.hasDefault || wrapperIndex == sourceIndex) &&
        stableDefaultIndicesFrom rest retained (sourceIndex + 1) (wrapperIndex + 1)
    else
      stableDefaultIndicesFrom rest retained (sourceIndex + 1) wrapperIndex

def stableDefaultIndices (params : List Parameter) (retained : List Nat) : Bool :=
  stableDefaultIndicesFrom params retained 0 0

def thresholds (versionCount : Nat) : List (Option Nat) :=
  none :: ((List.range (versionCount - 1)).map some)

def versionPlansFor : List Parameter → List (Option Nat) → List Plan
  | _, [] => []
  | params, threshold :: rest =>
    let retained := retainedIndices params threshold
    let tail := versionPlansFor params rest
    if stableDefaultIndices params retained then
      ⟨retained, true⟩ :: tail
    else
      tail

def trailingDefaultCount (params : List Parameter) : Nat :=
  let rec loop (remaining : List Parameter) (count : Nat) : Nat :=
    match remaining with
    | [] => count
    | param :: rest =>
      if param.hasDefault then loop rest (count + 1) else count
  loop params.reverse 0

def prefixIndices (count : Nat) : List Nat :=
  List.range count

def jvmPlans (params : List Parameter) : List Plan :=
  let trailing := trailingDefaultCount params
  (List.range trailing).map fun offset =>
    ⟨prefixIndices (params.length - 1 - offset), false⟩

def upsertPlan (plan : Plan) (plans : List Plan) : List Plan :=
  if plans.any fun existing => existing.indices == plan.indices then
    plans.map fun existing =>
      if existing.indices == plan.indices && plan.preservesDefaults && !existing.preservesDefaults then
        plan
      else
        existing
  else
    plans ++ [plan]

def deduplicatePlansFrom (plans acc : List Plan) : List Plan :=
  match plans with
  | [] => acc
  | plan :: rest => deduplicatePlansFrom rest (upsertPlan plan acc)

def deduplicatePlans (plans : List Plan) : List Plan :=
  deduplicatePlansFrom plans []

def overloadPlans (params : List Parameter) (versionCount : Nat) (includeJvmOverloads : Bool) : List Plan :=
  if !validParameters params then
    []
  else
    let base := versionPlansFor params (thresholds versionCount)
    let withJvm := if includeJvmOverloads then base ++ jvmPlans params else base
    deduplicatePlans withJvm

def encodePlan (plan : Plan) : List Nat :=
  [if plan.preservesDefaults then 1 else 0, plan.indices.length] ++ plan.indices

def encodePlans (plans : List Plan) : List Nat :=
  [plans.length] ++ (plans.map encodePlan).flatten

def encodeOverloadPlans (params : List Parameter) (versionCount : Nat) (includeJvmOverloads : Bool) : List Nat :=
  encodePlans (overloadPlans params versionCount includeJvmOverloads)

theorem invalid_parameters_have_no_plans
    (params : List Parameter) (versionCount : Nat) (includeJvmOverloads : Bool)
    (hInvalid : validParameters params = false) :
    overloadPlans params versionCount includeJvmOverloads = [] := by
  simp [overloadPlans, hInvalid]

theorem upsertPlan_preserves_length_when_duplicate (plan : Plan) (plans : List Plan)
    (hDup : (plans.any fun existing => existing.indices == plan.indices) = true) :
    (upsertPlan plan plans).length = plans.length := by
  simp [upsertPlan, hDup]

theorem upsertPlan_appends_new_indices (plan : Plan) (plans : List Plan)
    (hFresh : (plans.any fun existing => existing.indices == plan.indices) = false) :
    upsertPlan plan plans = plans ++ [plan] := by
  simp [upsertPlan, hFresh]

theorem jvmPlans_length (params : List Parameter) :
    (jvmPlans params).length = trailingDefaultCount params := by
  simp [jvmPlans]

theorem encodeOverloadPlans_head (params : List Parameter) (versionCount : Nat) (includeJvmOverloads : Bool) :
    (encodeOverloadPlans params versionCount includeJvmOverloads).head? =
      some (overloadPlans params versionCount includeJvmOverloads).length := by
  simp [encodeOverloadPlans, encodePlans]

end ParserProofs.IntroducedAtPlans

set_option warningAsError true

namespace ParserProofs.IntroducedAtVersion

inductive VToken where
  | number (digits : List UInt8)
  | qualifier (letters : List UInt8)
  deriving Repr, DecidableEq

structure ScanState where
  tokens : List VToken
  current : List UInt8
  currentIsNumber : Option Bool

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def normalizeNumber (digits : List UInt8) : List UInt8 :=
  let stripped := digits.dropWhile (· == 48)
  if stripped.isEmpty then [48] else stripped

def normalizeQualifier (letters : List UInt8) : List UInt8 :=
  if letters == asciiBytes "a" then asciiBytes "alpha"
  else if letters == asciiBytes "b" then asciiBytes "beta"
  else if letters == asciiBytes "m" then asciiBytes "milestone"
  else if letters == asciiBytes "cr" then asciiBytes "rc"
  else if letters == asciiBytes "ga" || letters == asciiBytes "final" || letters == asciiBytes "release" then []
  else letters

def flushCurrent (state : ScanState) : ScanState :=
  match state.currentIsNumber with
  | some true =>
    if state.current.isEmpty then ⟨state.tokens, [], none⟩
    else ⟨.number (normalizeNumber state.current.reverse) :: state.tokens, [], none⟩
  | some false =>
    if state.current.isEmpty then ⟨state.tokens, [], none⟩
    else ⟨.qualifier (normalizeQualifier state.current.reverse) :: state.tokens, [], none⟩
  | none => ⟨state.tokens, [], none⟩

def isDigit (byte : UInt8) : Bool := 48 ≤ byte.toNat && byte.toNat ≤ 57
def isAsciiLetter (byte : UInt8) : Bool :=
  (65 ≤ byte.toNat && byte.toNat ≤ 90) || (97 ≤ byte.toNat && byte.toNat ≤ 122)
def lowerAscii (byte : UInt8) : UInt8 :=
  if 65 ≤ byte.toNat && byte.toNat ≤ 90 then UInt8.ofNat (byte.toNat + 32) else byte

def scanStep (state : ScanState) (rawByte : UInt8) : ScanState :=
  let byte := lowerAscii rawByte
  if isDigit byte then
    match state.currentIsNumber with
    | some false => let flushed := flushCurrent state
      ⟨flushed.tokens, [byte], some true⟩
    | _ => ⟨state.tokens, byte :: state.current, some true⟩
  else if isAsciiLetter byte then
    match state.currentIsNumber with
    | some true => let flushed := flushCurrent state
      ⟨flushed.tokens, [byte], some false⟩
    | _ => ⟨state.tokens, byte :: state.current, some false⟩
  else
    flushCurrent state

def tokenize (bytes : List UInt8) : List VToken :=
  (flushCurrent (bytes.foldl scanStep ⟨[], [], none⟩)).tokens.reverse

def compareBytes : List UInt8 → List UInt8 → Int
  | [], [] => 0
  | [], _ :: _ => -1
  | _ :: _, [] => 1
  | x :: xs, y :: ys =>
    if x < y then -1 else if x > y then 1 else compareBytes xs ys

def qualifierRank (letters : List UInt8) : Nat :=
  if letters == asciiBytes "alpha" then 0
  else if letters == asciiBytes "beta" then 1
  else if letters == asciiBytes "milestone" then 2
  else if letters == asciiBytes "rc" then 3
  else if letters == asciiBytes "snapshot" then 4
  else if letters == [] then 5
  else if letters == asciiBytes "sp" then 6
  else 4

def compareToken (left right : VToken) : Int :=
  match left, right with
  | .number l, .number r =>
    if l.length != r.length then
      if l.length < r.length then -1 else 1
    else
      compareBytes l r
  | .number _, .qualifier _ => 1
  | .qualifier _, .number _ => -1
  | .qualifier l, .qualifier r =>
    let lrank := qualifierRank l
    let rrank := qualifierRank r
    if lrank != rrank then
      if lrank < rrank then -1 else 1
    else
      compareBytes l r

def implicitDefault : VToken → VToken
  | .number _ => .number [48]
  | .qualifier _ => .qualifier []

def nthToken : List VToken → Nat → Option VToken
  | [], _ => none
  | token :: _, 0 => some token
  | _ :: rest, index + 1 => nthToken rest index

def compareAt (left right : List VToken) (index : Nat) : Int :=
  match nthToken left index, nthToken right index with
  | some l, some r => compareToken l r
  | some l, none => compareToken l (implicitDefault l)
  | none, some r => -compareToken r (implicitDefault r)
  | none, none => 0

private def compareTrailingRight : List VToken → Int
  | [] => 0
  | token :: rest =>
    let result := -compareToken token (implicitDefault token)
    if result != 0 then result else compareTrailingRight rest

def compareTokens : List VToken → List VToken → Int
  | [], right => compareTrailingRight right
  | token :: rest, [] =>
    let result := compareToken token (implicitDefault token)
    if result != 0 then result else compareTokens rest []
  | leftToken :: leftRest, rightToken :: rightRest =>
    let result := compareToken leftToken rightToken
    if result != 0 then result else compareTokens leftRest rightRest

def compareVersions (left right : List UInt8) : Int :=
  compareTokens (tokenize left) (tokenize right)

private theorem compareBytes_refl (xs : List UInt8) : compareBytes xs xs = 0 := by
  induction xs with
  | nil => rfl
  | cons x rest ih =>
    simp [compareBytes, ih]

theorem compareToken_refl (token : VToken) : compareToken token token = 0 := by
  cases token with
  | number ds => simp [compareToken, compareBytes_refl]
  | qualifier qs => simp [compareToken, compareBytes_refl]

theorem compareTokens_refl (tokens : List VToken) : compareTokens tokens tokens = 0 := by
  induction tokens with
  | nil => simp [compareTokens, compareTrailingRight]
  | cons t rest ih =>
    simp [compareTokens, compareToken_refl, ih]

theorem compareVersions_refl (version : List UInt8) : compareVersions version version = 0 :=
  compareTokens_refl (tokenize version)

theorem compareToken_number_shorter_is_less (l r : List UInt8) (hLt : l.length < r.length) :
    compareToken (.number l) (.number r) = -1 := by
  have hNe : l.length ≠ r.length := Nat.ne_of_lt hLt
  simp [compareToken, hNe, hLt]

theorem compareToken_qualifier_rank_order (l r : List UInt8) (hLt : qualifierRank l < qualifierRank r) :
    compareToken (.qualifier l) (.qualifier r) = -1 := by
  have hNe : qualifierRank l ≠ qualifierRank r := Nat.ne_of_lt hLt
  simp [compareToken, hNe, hLt]

theorem compareToken_number_greater_than_qualifier (n q : List UInt8) :
    compareToken (.number n) (.qualifier q) = 1 ∧
    compareToken (.qualifier q) (.number n) = -1 := ⟨rfl, rfl⟩

end ParserProofs.IntroducedAtVersion

set_option warningAsError true

namespace ParserProofs.IterableElementPlan

private def utf8 (text : String) : List UInt8 := text.toUTF8.toList

/-- The Iterable element-access family recognized by the collection fast path. -/
inductive CalleeKind where
  | elementAt
  | elementAtOrElse
  | elementAtOrNull
  | other
  deriving DecidableEq

/-- The only non-trivial callback type shape in this family. Swift owns the
    type-system nodes for `Int` and the receiver element type; Lean selects
    which shape, if any, the callee requires. -/
inductive DefaultLambdaShape where
  | none
  | intToElement
  deriving DecidableEq

/-- Source overloads are attempted in declaration-family order. -/
inductive SourceBindPolicy where
  | none
  | listThenIterable
  deriving DecidableEq

structure ReceiverFacts where
  isSequenceReceiver : Bool
  isCollectionReceiver : Bool
  isIterableReceiver : Bool
  argumentCount : Nat
  safeCall : Bool

structure Plan where
  applies : Bool
  arityAccepted : Bool
  expectedArgumentCount : Nat
  defaultLambdaShape : DefaultLambdaShape
  nullableElementResult : Bool
  wrapResultForSafeCall : Bool
  sourceBindPolicy : SourceBindPolicy
  unmarkHOFArgumentsAfterBind : Bool

def calleeKind (bytes : List UInt8) : CalleeKind :=
  if bytes == utf8 "elementAt" then .elementAt
  else if bytes == utf8 "elementAtOrElse" then .elementAtOrElse
  else if bytes == utf8 "elementAtOrNull" then .elementAtOrNull
  else .other

def isFamilyCallee : CalleeKind → Bool
  | .elementAt | .elementAtOrElse | .elementAtOrNull => true
  | .other => false

def receiverEligible (facts : ReceiverFacts) : Bool :=
  !facts.isSequenceReceiver && (facts.isCollectionReceiver || facts.isIterableReceiver)

def expectedArgumentCount : CalleeKind → Nat
  | .elementAtOrElse => 2
  | .elementAt | .elementAtOrNull => 1
  | .other => 0

def defaultLambdaShape : CalleeKind → DefaultLambdaShape
  | .elementAtOrElse => .intToElement
  | _ => .none

def nullableElementResult (kind : CalleeKind) : Bool :=
  match kind with
  | .elementAtOrNull => true
  | _ => false

def selectPlan (kind : CalleeKind) (facts : ReceiverFacts) : Plan :=
  let applies := isFamilyCallee kind && receiverEligible facts
  {
    applies := applies
    arityAccepted := applies && facts.argumentCount == expectedArgumentCount kind
    expectedArgumentCount := expectedArgumentCount kind
    defaultLambdaShape := defaultLambdaShape kind
    nullableElementResult := nullableElementResult kind
    wrapResultForSafeCall := applies && facts.safeCall
    sourceBindPolicy := if applies then .listThenIterable else .none
    unmarkHOFArgumentsAfterBind := applies
  }

theorem exact_family_spellings_are_recognized (bytes : List UInt8) :
    (bytes = utf8 "elementAt" → calleeKind bytes = .elementAt) ∧
    (bytes = utf8 "elementAtOrElse" → calleeKind bytes = .elementAtOrElse) ∧
    (bytes = utf8 "elementAtOrNull" → calleeKind bytes = .elementAtOrNull) ∧
    (bytes ≠ utf8 "elementAt" → bytes ≠ utf8 "elementAtOrElse" → bytes ≠ utf8 "elementAtOrNull" →
      calleeKind bytes = .other) := by
  refine ⟨?_, ?_, ?_, ?_⟩
  · intro h; simp [calleeKind, h]
  · intro h
    have hNe : utf8 "elementAtOrElse" ≠ utf8 "elementAt" := by native_decide
    simp [calleeKind, h, hNe]
  · intro h
    have hNe1 : utf8 "elementAtOrNull" ≠ utf8 "elementAt" := by native_decide
    have hNe2 : utf8 "elementAtOrNull" ≠ utf8 "elementAtOrElse" := by native_decide
    simp [calleeKind, h, hNe1, hNe2]
  · intro h1 h2 h3
    simp [calleeKind, h1, h2, h3]

theorem applies_iff_family_and_receiver_eligible (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).applies = true ↔
      isFamilyCallee kind = true ∧ receiverEligible facts = true := by
  simp [selectPlan, Bool.and_eq_true]

theorem receiver_eligibility_excludes_sequence_and_requires_collection_or_iterable
    (facts : ReceiverFacts) :
    receiverEligible facts = true ↔
      facts.isSequenceReceiver = false ∧
        (facts.isCollectionReceiver = true ∨ facts.isIterableReceiver = true) := by
  cases facts with
  | mk sequence collection iterable argumentCount safeCall =>
      cases sequence <;> cases collection <;> cases iterable <;> simp [receiverEligible]

theorem family_arities (kind : CalleeKind) :
    expectedArgumentCount kind =
      match kind with
      | .elementAtOrElse => 2
      | .elementAt | .elementAtOrNull => 1
      | .other => 0 := by
  cases kind <;> rfl

theorem arity_acceptance_requires_applicable_exact_count (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).arityAccepted = true ↔
      (selectPlan kind facts).applies = true ∧
        facts.argumentCount = expectedArgumentCount kind := by
  simp [selectPlan, Bool.and_eq_true, beq_iff_eq]

theorem int_to_element_default_only_for_or_else (kind : CalleeKind) :
    defaultLambdaShape kind = .intToElement ↔ kind = .elementAtOrElse := by
  cases kind <;> simp [defaultLambdaShape]

theorem nullable_element_result_only_for_or_null (kind : CalleeKind) :
    nullableElementResult kind = true ↔ kind = .elementAtOrNull := by
  cases kind <;> simp [nullableElementResult]

theorem safe_call_wraps_only_applicable_calls (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).wrapResultForSafeCall = true ↔
      (selectPlan kind facts).applies = true ∧ facts.safeCall = true := by
  simp [selectPlan, Bool.and_eq_true]

theorem source_policy_is_list_then_iterable_exactly_when_applicable
    (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).sourceBindPolicy = .listThenIterable ↔
      (selectPlan kind facts).applies = true := by
  by_cases applies : isFamilyCallee kind && receiverEligible facts <;> simp [selectPlan, applies]

theorem hof_unmarking_follows_applicability (kind : CalleeKind) (facts : ReceiverFacts) :
    (selectPlan kind facts).unmarkHOFArgumentsAfterBind = true ↔
      (selectPlan kind facts).applies = true := by
  simp [selectPlan]

end ParserProofs.IterableElementPlan

namespace ParserProofs.JavaPlatformNullReturningSignatures

inductive TypeKind where
  | other
  | typeParameter
  | classType
  | stringOrAny
  deriving DecidableEq

inductive ReturnAdjustment where
  | keep
  | makePlatform
  | makePlatformWithArguments
  deriving DecidableEq

def returnAdjustment (kind : TypeKind) (nullable isClassParameter : Bool) : ReturnAdjustment :=
  if !nullable then .keep else
    match kind with
    | .other => .keep
    | .typeParameter => if isClassParameter then .makePlatform else .keep
    | .classType => .makePlatformWithArguments
    | .stringOrAny => .makePlatform

def adjustArgument (kind : TypeKind) : Bool :=
  match kind with
  | .typeParameter => true
  | _ => false

theorem rewritesArgumentsIffNullableClass (kind : TypeKind) (nullable isClassParameter : Bool) :
    returnAdjustment kind nullable isClassParameter = .makePlatformWithArguments ↔
      kind = .classType ∧ nullable = true := by
  cases kind <;> cases nullable <;> cases isClassParameter <;> decide

theorem adjustsReturnOnlyIffNullableStringAnyOrClassParameter
    (kind : TypeKind) (nullable isClassParameter : Bool) :
    returnAdjustment kind nullable isClassParameter = .makePlatform ↔
      nullable = true ∧ (kind = .stringOrAny ∨ (kind = .typeParameter ∧ isClassParameter = true)) := by
  cases kind <;> cases nullable <;> cases isClassParameter <;> decide

theorem adjustsArgumentIffTypeParameter (kind : TypeKind) :
    adjustArgument kind = true ↔ kind = .typeParameter := by
  cases kind <;> decide

end ParserProofs.JavaPlatformNullReturningSignatures

set_option warningAsError true

namespace ParserProofs.JavaProperties

def javaPropertiesBackslash : Nat := 92
def javaPropertiesLineFeed : Nat := 10
def javaPropertiesCarriageReturn : Nat := 13
def javaPropertiesTab : Nat := 9
def javaPropertiesFormFeed : Nat := 12
def javaPropertiesSpace : Nat := 32
def javaPropertiesColon : Nat := 58
def javaPropertiesEquals : Nat := 61

inductive JavaPropertiesError where
  | malformedUnicodeEscape
  deriving DecidableEq, Repr

structure JavaProperty where
  key : List Nat
  value : List Nat
  deriving DecidableEq, Repr

def javaPropertiesIsWhitespace (unit : Nat) : Bool :=
  unit == javaPropertiesSpace || unit == javaPropertiesTab || unit == javaPropertiesFormFeed

def javaPropertiesIsKeyDelimiter (unit : Nat) : Bool :=
  unit == javaPropertiesEquals || unit == javaPropertiesColon || javaPropertiesIsWhitespace unit

def javaPropertiesDropLeadingWhitespace : List Nat → List Nat
  | [] => []
  | unit :: rest =>
    if javaPropertiesIsWhitespace unit then
      javaPropertiesDropLeadingWhitespace rest
    else
      unit :: rest

/-- Split CR, LF, and CRLF terminated physical lines. As in Swift's
    `split(omittingEmptySubsequences: false)`, a trailing terminator produces
    a final empty physical line. -/
def javaPropertiesSplitLinesLoop : List Nat → List Nat → List (List Nat) → List (List Nat)
  | [], current, completed => (current.reverse :: completed).reverse
  | 13 :: 10 :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest [] (current.reverse :: completed)
  | 13 :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest [] (current.reverse :: completed)
  | 10 :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest [] (current.reverse :: completed)
  | unit :: rest, current, completed =>
    javaPropertiesSplitLinesLoop rest (unit :: current) completed

def javaPropertiesSplitLines (units : List Nat) : List (List Nat) :=
  javaPropertiesSplitLinesLoop units [] []

def javaPropertiesCountLeadingBackslashes : List Nat → Nat
  | [] => 0
  | 92 :: rest => javaPropertiesCountLeadingBackslashes rest + 1
  | _ :: _ => 0

def javaPropertiesTrailingBackslashes (line : List Nat) : Nat :=
  javaPropertiesCountLeadingBackslashes line.reverse

def javaPropertiesHasContinuation (line : List Nat) : Bool :=
  javaPropertiesTrailingBackslashes line % 2 == 1

private def javaPropertiesScanKey : List Nat → Bool → List Nat → List Nat × List Nat
  | [], _, reversedKey => (reversedKey.reverse, [])
  | unit :: rest, escaped, reversedKey =>
    if escaped then
      javaPropertiesScanKey rest false (unit :: reversedKey)
    else if unit == javaPropertiesBackslash then
      javaPropertiesScanKey rest true (unit :: reversedKey)
    else if javaPropertiesIsKeyDelimiter unit then
      (reversedKey.reverse, unit :: rest)
    else
      javaPropertiesScanKey rest false (unit :: reversedKey)

private def javaPropertiesValueStart (units : List Nat) : List Nat :=
  match javaPropertiesDropLeadingWhitespace units with
  | 61 :: rest => javaPropertiesDropLeadingWhitespace rest
  | 58 :: rest => javaPropertiesDropLeadingWhitespace rest
  | other => other

def javaPropertiesHexValue (unit : Nat) : Option Nat :=
  if 48 ≤ unit ∧ unit ≤ 57 then some (unit - 48)
  else if 65 ≤ unit ∧ unit ≤ 70 then some (unit - 55)
  else if 97 ≤ unit ∧ unit ≤ 102 then some (unit - 87)
  else none

/-- Decode the escapes of `java.util.Properties`. A backslash before any other
    character quotes that character; only malformed `\uXXXX` input is an error. -/
def javaPropertiesUnescape : List Nat → Except JavaPropertiesError (List Nat)
  | [] => .ok []
  | [92] => .ok [92]
  | 92 :: 116 :: rest =>
    (javaPropertiesUnescape rest).map (9 :: ·)
  | 92 :: 110 :: rest =>
    (javaPropertiesUnescape rest).map (10 :: ·)
  | 92 :: 114 :: rest =>
    (javaPropertiesUnescape rest).map (13 :: ·)
  | 92 :: 102 :: rest =>
    (javaPropertiesUnescape rest).map (12 :: ·)
  | 92 :: 117 :: first :: second :: third :: fourth :: rest =>
    match javaPropertiesHexValue first, javaPropertiesHexValue second,
        javaPropertiesHexValue third, javaPropertiesHexValue fourth with
    | some high, some upper, some lower, some low =>
      (javaPropertiesUnescape rest).map ((high * 4096 + upper * 256 + lower * 16 + low) :: ·)
    | _, _, _, _ => .error .malformedUnicodeEscape
  | 92 :: 117 :: _ => .error .malformedUnicodeEscape
  | 92 :: unit :: rest =>
    (javaPropertiesUnescape rest).map (unit :: ·)
  | unit :: rest =>
    (javaPropertiesUnescape rest).map (unit :: ·)

def javaPropertiesSplitProperty (line : List Nat) :
    Except JavaPropertiesError JavaProperty := do
  let (rawKey, rest) := javaPropertiesScanKey line false []
  let rawValue := javaPropertiesValueStart rest
  let key ← javaPropertiesUnescape rawKey
  let value ← javaPropertiesUnescape rawValue
  return ⟨key, value⟩

structure JavaPropertiesLogicalScanState where
  current : List Nat
  continuation : Bool
  completed : List (List Nat)

private def javaPropertiesFinishLogical (logical : List Nat) (completed : List (List Nat)) :
    JavaPropertiesLogicalScanState :=
  if javaPropertiesHasContinuation logical then
    ⟨logical.dropLast, true, completed⟩
  else
    ⟨[], false, completed ++ [logical]⟩

private def javaPropertiesConsumePhysicalLine (state : JavaPropertiesLogicalScanState)
    (physical : List Nat) : JavaPropertiesLogicalScanState :=
  if state.continuation then
    javaPropertiesFinishLogical (state.current ++ javaPropertiesDropLeadingWhitespace physical) state.completed
  else
    let line := javaPropertiesDropLeadingWhitespace physical
    match line with
    | [] => state
    | 35 :: _ => state
    | 33 :: _ => state
    | _ => javaPropertiesFinishLogical line state.completed

private def javaPropertiesCollectLogicalLinesLoop :
    List (List Nat) → JavaPropertiesLogicalScanState → JavaPropertiesLogicalScanState
  | [], state => state
  | physical :: rest, state =>
    javaPropertiesCollectLogicalLinesLoop rest (javaPropertiesConsumePhysicalLine state physical)

/-- Assemble logical lines. Comment recognition applies only to the first
    physical line of a property; inside a continuation `#` and `!` are data. -/
def javaPropertiesLogicalLines (units : List Nat) : List (List Nat) :=
  let state := javaPropertiesCollectLogicalLinesLoop (javaPropertiesSplitLines units) ⟨[], false, []⟩
  if state.continuation && !state.current.isEmpty then
    state.completed ++ [state.current]
  else
    state.completed

def javaPropertiesParseLogicalLines : List (List Nat) → Except JavaPropertiesError (List JavaProperty)
  | [] => .ok []
  | line :: rest =>
    match javaPropertiesSplitProperty line with
    | .error error => .error error
    | .ok property =>
      match javaPropertiesParseLogicalLines rest with
      | .error error => .error error
      | .ok properties => .ok (property :: properties)

def javaPropertiesParse (units : List Nat) : Except JavaPropertiesError (List JavaProperty) :=
  javaPropertiesParseLogicalLines (javaPropertiesLogicalLines units)

/-- Encoded word-plan payload for a successful parse. -/
def javaPropertiesEncodePairs (properties : List JavaProperty) : List Nat :=
  [0, properties.length] ++ properties.flatMap fun property =>
    [property.key.length] ++ property.key ++ [property.value.length] ++ property.value

theorem javaPropertiesContinuation_parity (line : List Nat) :
    javaPropertiesHasContinuation line =
      (javaPropertiesTrailingBackslashes line % 2 == 1) := rfl

theorem javaPropertiesTrailingBackslashes_append (line : List Nat) :
    javaPropertiesTrailingBackslashes (line ++ [javaPropertiesBackslash]) =
      javaPropertiesTrailingBackslashes line + 1 := by
  simp [javaPropertiesBackslash, javaPropertiesTrailingBackslashes, javaPropertiesCountLeadingBackslashes]

theorem javaPropertiesContinuation_examples :
    ([[], [javaPropertiesBackslash], [javaPropertiesBackslash, javaPropertiesBackslash],
      [javaPropertiesBackslash, javaPropertiesBackslash, javaPropertiesBackslash]].map
        javaPropertiesHasContinuation) = [false, true, false, true] := by
  decide

theorem javaPropertiesEscapedSeparator_decodes_in_key
    (separator : Nat) (rest tail : List Nat)
    (isSeparator : javaPropertiesIsKeyDelimiter separator = true)
    (restDecoded : javaPropertiesUnescape rest = .ok tail) :
    javaPropertiesUnescape ([javaPropertiesBackslash, separator] ++ rest) = .ok (separator :: tail) := by
  simp [javaPropertiesIsKeyDelimiter, javaPropertiesIsWhitespace, Bool.or_eq_true, beq_iff_eq]
    at isSeparator
  rcases isSeparator with (rfl | rfl) | ((rfl | rfl) | rfl) <;>
    simp [javaPropertiesUnescape, javaPropertiesBackslash, javaPropertiesEquals, javaPropertiesColon,
      javaPropertiesSpace, javaPropertiesTab, javaPropertiesFormFeed, Except.map, restDecoded]

theorem javaPropertiesParseLogicalLines_cons (line : List Nat) (rest : List (List Nat))
    (property : JavaProperty) (properties : List JavaProperty) :
    javaPropertiesParseLogicalLines (line :: rest) = .ok (property :: properties) ↔
      javaPropertiesSplitProperty line = .ok property ∧
        javaPropertiesParseLogicalLines rest = .ok properties := by
  cases head : javaPropertiesSplitProperty line with
  | error error => simp [javaPropertiesParseLogicalLines, head]
  | ok parsed =>
    cases tail : javaPropertiesParseLogicalLines rest with
    | error error => simp [javaPropertiesParseLogicalLines, head, tail]
    | ok parsedTail => simp [javaPropertiesParseLogicalLines, head, tail]

/-- Parsing logical lines is a cons-preserving map, so repeated keys cannot be
    reordered or coalesced by the migration. This instance uses `a=1` then
    `a=2`; both entries remain in exactly that occurrence order. -/
theorem javaPropertiesDuplicateKeys_keepOccurrenceOrder :
    javaPropertiesParseLogicalLines [[97, javaPropertiesEquals, 49], [97, javaPropertiesEquals, 50]] =
      .ok [⟨[97], [49]⟩, ⟨[97], [50]⟩] := by
  rfl

end ParserProofs.JavaProperties

namespace ParserProofs.JsExportDeclarationPlan

open ParserProofs.OverrideVisibility (Visibility)

inductive Kind where
  | function
  | property
  | classLike
  | constructor
  | other
  deriving DecidableEq

inductive Site where
  | declaration (isTopLevel fileExported explicitlyExported : Bool)
  | member (visibility : Visibility)

inductive Check where
  | function
  | property
  | members
  | constructorParameters
  deriving DecidableEq

def declarationCheck (kind : Kind) (site : Site) : Option Check :=
  match site with
  | .declaration isTopLevel fileExported explicitlyExported =>
    if explicitlyExported || (isTopLevel && fileExported) then
      match kind with
      | .function => some .function
      | .property => some .property
      | .classLike => some .members
      | .constructor | .other => none
    else none
  | .member .publicMember =>
    match kind with
    | .function => some .function
    | .property => some .property
    | .constructor => some .constructorParameters
    | .classLike | .other => none
  | .member _ => none

inductive FunctionCheck where
  | suspendDiagnostic
  | parameters
  | returnType
  deriving DecidableEq

def functionChecks (isSuspend : Bool) : List FunctionCheck :=
  if isSuspend then [.suspendDiagnostic, .parameters, .returnType]
  else [.parameters, .returnType]

theorem fileExportDoesNotSelectNestedDeclaration (kind : Kind) :
    declarationCheck kind (.declaration false true false) = none := rfl

theorem explicitExportDoesNotDependOnFile (kind : Kind) (topLevel fileExported : Bool) :
    declarationCheck kind (.declaration topLevel fileExported true) =
      declarationCheck kind (.declaration false false true) := rfl

theorem nonPublicMemberHasNoChecks (kind : Kind) (visibility : Visibility)
    (notPublic : visibility ≠ .publicMember) :
    declarationCheck kind (.member visibility) = none := by
  cases visibility <;> simp_all [declarationCheck]

theorem functionChecksEndWithParametersThenReturn (isSuspend : Bool) :
    functionChecks isSuspend = (if isSuspend then [.suspendDiagnostic] else []) ++
      [.parameters, .returnType] := by
  cases isSuspend <;> rfl

end ParserProofs.JsExportDeclarationPlan

set_option warningAsError true

namespace ParserProofs.XMLEntity

/-- Unicode scalar input. Values are scalar code points. -/
structure ScalarInput where
  count : Nat
  read : Nat → Nat

def ampersand : Nat := 0x26
def semicolon : Nat := 0x3B
def numberSign : Nat := 0x23
def lowercaseX : Nat := 0x78
def plusSign : Nat := 0x2B

inductive EntityStatus where
  | success
  | missingSemicolon
  | unknownEntity
  | notEntity
  deriving DecidableEq, Repr

structure EntityPlan where
  status : EntityStatus
  scalar : Nat
  next : Nat
  deriving DecidableEq, Repr

structure BodyScan where
  body : List Nat
  stop : Nat
  foundSemicolon : Bool
  deriving DecidableEq, Repr

/-- Scan at most twelve body scalars. The semicolon test intentionally runs
    before the length test, matching the legacy Swift loop condition. -/
def scanEntityBody (input : ScalarInput) (cursor : Nat) (body : List Nat) : Nat → BodyScan
  | 0 => ⟨body, cursor, false⟩
  | fuel + 1 =>
    if cursor < input.count then
      let scalar := input.read cursor
      if scalar == semicolon then
        ⟨body, cursor, true⟩
      else if body.length < 12 then
        scanEntityBody input (cursor + 1) (body ++ [scalar]) fuel
      else
        ⟨body, cursor, false⟩
    else
      ⟨body, cursor, false⟩

def asciiBytes (text : String) : List Nat :=
  text.toList.map Char.toNat

def namedEntityValue (body : List Nat) : Option Nat :=
  if body == asciiBytes "amp" then some 0x26
  else if body == asciiBytes "lt" then some 0x3C
  else if body == asciiBytes "gt" then some 0x3E
  else if body == asciiBytes "quot" then some 0x22
  else if body == asciiBytes "apos" then some 0x27
  else none

def decimalDigitValue (scalar : Nat) : Option Nat :=
  if 0x30 ≤ scalar && scalar ≤ 0x39 then some (scalar - 0x30) else none

def hexDigitValue (scalar : Nat) : Option Nat :=
  if 0x30 ≤ scalar && scalar ≤ 0x39 then some (scalar - 0x30)
  else if 0x41 ≤ scalar && scalar ≤ 0x46 then some (scalar - 0x41 + 10)
  else if 0x61 ≤ scalar && scalar ≤ 0x66 then some (scalar - 0x61 + 10)
  else none

def digitValue (radix : Nat) : Nat → Option Nat :=
  if radix == 16 then hexDigitValue else decimalDigitValue

/-- Parse ASCII digits with the same optional leading `+` accepted by
    Swift's `UInt32` string conversion. Accumulation is explicitly bounded
    so overflowing spellings are invalid rather than arbitrary-precision. -/
def parseDigits32 (radix : Nat) (accumulated : Nat) : List Nat → Option Nat
  | [] => some accumulated
  | scalar :: rest => do
    let digit ← digitValue radix scalar
    if accumulated > (4294967295 - digit) / radix then
      none
    else
      parseDigits32 radix (accumulated * radix + digit) rest

def dropLeadingPlus (digits : List Nat) : List Nat :=
  match digits with
  | head :: rest => if head == plusSign then rest else digits
  | [] => []

def parseUInt32Digits (radix : Nat) (digits : List Nat) : Option Nat :=
  match dropLeadingPlus digits with
  | [] => none
  | significant => parseDigits32 radix 0 significant

/-- Numeric entity bodies. Only lowercase `#x` selects hexadecimal; `#X`
    falls through to decimal and is invalid, as in the legacy implementation. -/
def numericEntityValue (body : List Nat) : Option Nat :=
  match body with
  | head :: rest =>
    if head == numberSign then
      match rest with
      | marker :: digits =>
        if marker == lowercaseX then parseUInt32Digits 16 digits else parseUInt32Digits 10 rest
      | [] => none
    else
      none
  | [] => none

def validUnicodeScalar (value : Nat) : Bool :=
  value ≤ 0x10FFFF && !(0xD800 ≤ value && value ≤ 0xDFFF)

def numericEntityScalar (body : List Nat) : Option Nat := do
  let value ← numericEntityValue body
  if validUnicodeScalar value then some value else none

def successPlan (scalar next : Nat) : EntityPlan := ⟨.success, scalar, next⟩
def missingSemicolonPlan (next : Nat) : EntityPlan := ⟨.missingSemicolon, 0, next⟩
def unknownEntityPlan (next : Nat) : EntityPlan := ⟨.unknownEntity, 0, next⟩
def notEntityPlan (next : Nat) : EntityPlan := ⟨.notEntity, 0, next⟩

def decodeEntityBody (body : List Nat) (next : Nat) : EntityPlan :=
  match namedEntityValue body with
  | some scalar => successPlan scalar next
  | none =>
    match numericEntityScalar body with
    | some scalar => successPlan scalar next
    | none => unknownEntityPlan next

/-- Decode one entity at `start`. A successful result consumes `&` through
    the terminating semicolon; errors carry the position reached by the scan. -/
def decodeEntityAt (input : ScalarInput) (start : Nat) : EntityPlan :=
  if start < input.count && input.read start == ampersand then
    let scanned := scanEntityBody input (start + 1) [] 13
    if scanned.foundSemicolon then
      decodeEntityBody scanned.body (scanned.stop + 1)
    else
      missingSemicolonPlan scanned.stop
  else
    notEntityPlan start

/-- The entity body scan never accumulates more than the legacy cap. -/
theorem scanEntityBody_length_capped (input : ScalarInput) (cursor : Nat)
    (body : List Nat) (fuel : Nat) (h : body.length ≤ 12) :
    (scanEntityBody input cursor body fuel).body.length ≤ 12 := by
  induction fuel generalizing cursor body with
  | zero =>
      simpa [scanEntityBody] using h
  | succ fuel ih =>
      unfold scanEntityBody
      by_cases inBounds : cursor < input.count
      · simp [inBounds]
        by_cases isSemicolon : input.read cursor = semicolon
        · simp [isSemicolon, h]
        · simp [isSemicolon]
          by_cases belowCap : body.length < 12
          · simp [belowCap]
            apply ih
            simp [List.length_append]
            omega
          · simp [belowCap, h]
      · simp [inBounds, h]

theorem decodeEntity_body_capped (input : ScalarInput) (start : Nat) :
    (scanEntityBody input (start + 1) [] 13).body.length ≤ 12 := by
  exact scanEntityBody_length_capped input (start + 1) [] 13 (by simp)

/-- When the scan reports a semicolon, the stop position is in bounds and is
    exactly that semicolon. -/
theorem scanEntityBody_stop_is_semicolon (input : ScalarInput) (cursor : Nat)
    (body : List Nat) (fuel : Nat)
    (h : (scanEntityBody input cursor body fuel).foundSemicolon = true) :
    (scanEntityBody input cursor body fuel).stop < input.count ∧
      input.read (scanEntityBody input cursor body fuel).stop = semicolon := by
  induction fuel generalizing cursor body with
  | zero =>
      simp [scanEntityBody] at h
  | succ fuel ih =>
      unfold scanEntityBody at h ⊢
      by_cases inBounds : cursor < input.count
      · simp [inBounds] at h ⊢
        by_cases isSemicolon : input.read cursor = semicolon
        · simp [isSemicolon] at h ⊢
          exact inBounds
        · simp [isSemicolon] at h ⊢
          by_cases belowCap : body.length < 12
          · simp [belowCap] at h ⊢
            exact ih (cursor + 1) (body ++ [input.read cursor]) h
          · simp [belowCap] at h
      · simp [inBounds] at h

/-- Numeric decoding only succeeds for values in Unicode scalar range. -/
theorem numericEntityScalar_valid (body : List Nat) (value : Nat)
    (h : numericEntityScalar body = some value) :
    validUnicodeScalar value := by
  unfold numericEntityScalar at h
  cases parsed : numericEntityValue body with
  | none => simp [parsed] at h
  | some parsedValue =>
      simp [parsed] at h
      by_cases valid : validUnicodeScalar parsedValue
      · simp [valid] at h
        subst value
        exact valid
      · simp [valid] at h

end ParserProofs.XMLEntity
