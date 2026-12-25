import ParserProofs.FrontendLiterals

section

/- Original module: RuntimeBuiltinCallee. -/

namespace ParserProofs

inductive RuntimeBuiltinKind where
  | other
  | primitiveArray
  | regex
  deriving DecidableEq

inductive RuntimeBuiltinArgumentKind where
  | unresolved
  | string
  | charSequence
  | setLike
  | other
  deriving DecidableEq

inductive RuntimeBuiltinCalleeDecision where
  | noRewrite
  | primitiveArray
  | regexPattern
  | regexOption
  | regexOptions
  deriving DecidableEq

def selectRuntimeBuiltinCallee
    (calleeKind : RuntimeBuiltinKind)
    (argumentCount : Nat)
    (_firstArgumentKind : RuntimeBuiltinArgumentKind)
    (secondArgumentKind : RuntimeBuiltinArgumentKind) : RuntimeBuiltinCalleeDecision :=
  match calleeKind with
  | .other => .noRewrite
  | .primitiveArray => if argumentCount == 1 then .primitiveArray else .noRewrite
  | .regex =>
      match argumentCount, secondArgumentKind with
      | 1, _ => .regexPattern
      | 2, .setLike => .regexOptions
      | 2, _ => .regexOption
      | _, _ => .noRewrite

theorem primitiveArrayRequiresOneArgument
    (argumentCount : Nat)
    (first second : RuntimeBuiltinArgumentKind)
    (h : argumentCount ≠ 1) :
    selectRuntimeBuiltinCallee .primitiveArray argumentCount first second = .noRewrite := by
  simp [selectRuntimeBuiltinCallee, h]

theorem regexArityIsChecked
    (argumentCount : Nat)
    (first second : RuntimeBuiltinArgumentKind)
    (notOne : argumentCount ≠ 1)
    (notTwo : argumentCount ≠ 2) :
    selectRuntimeBuiltinCallee .regex argumentCount first second = .noRewrite := by
  cases argumentCount <;> simp_all [selectRuntimeBuiltinCallee]

theorem regexSetArgumentSelectsOptions (first : RuntimeBuiltinArgumentKind) :
    selectRuntimeBuiltinCallee .regex 2 first .setLike = .regexOptions := by
  cases first <;> decide

theorem regexNonSetArgumentSelectsOption (first second : RuntimeBuiltinArgumentKind)
    (h : second ≠ .setLike) :
    selectRuntimeBuiltinCallee .regex 2 first second = .regexOption := by
  cases first <;> cases second <;> simp_all [selectRuntimeBuiltinCallee]

end ParserProofs

end

section

/- Original module: RuntimeFactorySignature. -/

namespace ParserProofs.RuntimeFactorySignature

inductive AbiKind where
  | other | intptr | nullableConstUInt8Pointer
  deriving BEq

structure AbiParameter where
  kind : AbiKind
  name : String

private def FlatStringField.abiName (field : FlatStringField) (namePrefix : Option String) : String :=
  match namePrefix, field with
  | none, .data => "data"
  | none, .length => "length"
  | none, .byteCount => "byteCount"
  | none, .hash => "hash"
  | some p, .data => p ++ "Data"
  | some p, .length => p ++ "Length"
  | some p, .byteCount => p ++ "ByteCount"
  | some p, .hash => p ++ "Hash"

private def flatStringGroup (parameters : List AbiParameter) : Bool :=
  match parameters with
  | [] => false
  | data :: _ =>
    let namePrefix := (data.name.dropSuffix? "Data").map (·.toString)
    parameters.length == flatStringFields.length &&
      (flatStringFields.zip parameters).all fun (field, parameter) =>
        let kind := if field == .data then AbiKind.nullableConstUInt8Pointer else .intptr
        parameter.kind == kind && parameter.name == FlatStringField.abiName field namePrefix

def matchesSignature : List Bool → List AbiParameter → Bool
  | [], abi => abi.isEmpty
  | true :: logical, first :: second :: abi =>
    first.kind == .intptr && second.kind == .intptr && matchesSignature logical abi
  | false :: logical, first :: abi =>
    let (group, rest) := (first :: abi).splitAt flatStringFields.length
    if flatStringGroup group then matchesSignature logical rest else matchesSignature logical abi
  | _, _ => false

theorem matchesSignature_empty_signature (abi : List AbiParameter) :
    matchesSignature [] abi = true ↔ abi = [] := by
  cases abi <;> simp [matchesSignature]

theorem matchesSignature_missing_abi (isFunction : Bool) (logical : List Bool) :
    matchesSignature (isFunction :: logical) [] = false := by
  cases isFunction <;> rfl

theorem matchesSignature_function_pair (logical : List Bool) (abi : List AbiParameter)
    (firstName secondName : String) :
    matchesSignature (true :: logical) (⟨.intptr, firstName⟩ :: ⟨.intptr, secondName⟩ :: abi) =
      matchesSignature logical abi := rfl

end ParserProofs.RuntimeFactorySignature

end

section

/- Original module: StdlibComparisonLowering. -/

namespace ParserProofs.StdlibComparisonCall

inductive Operation where
  | maxOf | minOf

inductive NumericType where
  | int | long | double | float | byte | short

inductive Kind where
  | maxOfInt | maxOfLong | maxOfDouble | maxOfFloat
  | maxOfInt3 | maxOfLong3 | maxOfDouble3 | maxOfFloat3
  | minOfInt | minOfLong | minOfDouble | minOfFloat | minOfByte | minOfShort
  | minOfInt3 | minOfLong3 | minOfDouble3 | minOfFloat3 | minOfByte3 | minOfShort3
  deriving DecidableEq

private def fixedArityKinds : Operation → NumericType → Option (Kind × Kind)
  | .maxOf, .int => some (.maxOfInt, .maxOfInt3)
  | .maxOf, .long => some (.maxOfLong, .maxOfLong3)
  | .maxOf, .double => some (.maxOfDouble, .maxOfDouble3)
  | .maxOf, .float => some (.maxOfFloat, .maxOfFloat3)
  | .maxOf, .byte | .maxOf, .short => none
  | .minOf, .int => some (.minOfInt, .minOfInt3)
  | .minOf, .long => some (.minOfLong, .minOfLong3)
  | .minOf, .double => some (.minOfDouble, .minOfDouble3)
  | .minOf, .float => some (.minOfFloat, .minOfFloat3)
  | .minOf, .byte => some (.minOfByte, .minOfByte3)
  | .minOf, .short => some (.minOfShort, .minOfShort3)

def classify (shadowed hasStdlibCandidate hasOtherTopLevelCandidate : Bool)
    (operation : Option Operation) (numericType : Option NumericType) (arity : Nat) :
    Option Kind := do
  if shadowed || !hasStdlibCandidate || hasOtherTopLevelCandidate then
    none
  else
    let (binary, ternary) ← fixedArityKinds (← operation) (← numericType)
    match arity with
    | 2 => some binary
    | 3 => some ternary
    | _ => none

theorem classify_requires_unshadowed_stdlib {shadowed hasStdlibCandidate hasOtherTopLevelCandidate
    operation numericType arity kind}
    (selected : classify shadowed hasStdlibCandidate hasOtherTopLevelCandidate
      operation numericType arity = some kind) :
    shadowed = false ∧ hasStdlibCandidate = true ∧ hasOtherTopLevelCandidate = false := by
  cases shadowed <;> cases hasStdlibCandidate <;> cases hasOtherTopLevelCandidate <;>
    simp_all [classify]

theorem classify_unsupported_arity (operation : Option Operation) (numericType : Option NumericType)
    (arity : Nat) (notBinary : arity ≠ 2) (notTernary : arity ≠ 3) :
    classify false true false operation numericType arity = none := by
  unfold classify
  simp only [Bool.not_true, Bool.or_self, Bool.false_eq_true, ↓reduceIte]
  cases operation with
  | none => rfl
  | some op =>
    cases numericType with
    | none => rfl
    | some ty =>
      cases op <;> cases ty <;>
        rcases arity with _ | (_ | (_ | (_ | _))) <;> simp_all [fixedArityKinds]

theorem maxOf_small_integer_uses_regular_lookup (arity : Nat) :
    classify false true false (some .maxOf) (some .byte) arity = none ∧
    classify false true false (some .maxOf) (some .short) arity = none := by
  exact ⟨rfl, rfl⟩

end ParserProofs.StdlibComparisonCall

namespace ParserProofs.StdlibComparisonPlan

inductive Extremum where
  | minimum | maximum
  deriving DecidableEq

inductive Primitive where
  | integer | float | double
  deriving DecidableEq

inductive Predicate where
  | lessThan | greaterThan
  deriving DecidableEq

inductive Strategy where
  | primitive
  | floatingPoint (extremum : Extremum) (precision : Primitive)
  | comparable
  | comparator
  deriving DecidableEq

structure Plan where
  strategy : Strategy
  selectIf : Predicate
  foldFromRight : Bool
  deriving DecidableEq

structure Signature where
  firstPrimitive : Primitive
  allNumeric : Bool
  hasComparator : Bool
  hasComparableBound : Bool
  hasTypeParameters : Bool
  isVararg : Bool

private def primitivePlan (extremum : Extremum) (firstPrimitive : Primitive) : Plan :=
  let selectIf := match extremum with
    | .minimum => Predicate.lessThan
    | .maximum => Predicate.greaterThan
  let strategy := match firstPrimitive with
    | .integer => Strategy.primitive
    | .float | .double => Strategy.floatingPoint extremum firstPrimitive
  ⟨strategy, selectIf, false⟩

def fixedPlan (extremum : Extremum) (primitive : Primitive) (expectedArity arity : Nat) :
    Option Plan :=
  if arity = expectedArity then some (primitivePlan extremum primitive) else none

def signaturePlan (extremum : Extremum) (arity : Nat) (signature : Signature) : Option Plan :=
  if arity = 0 then none
  else if !signature.hasComparator && !signature.hasTypeParameters && signature.allNumeric then
    some (primitivePlan extremum signature.firstPrimitive)
  else
    let selectIf := match extremum with
      | .minimum => Predicate.greaterThan
      | .maximum => Predicate.lessThan
    let fixedMaximum := extremum == .maximum && !signature.isVararg
    if signature.hasComparableBound || (!signature.hasComparator && signature.hasTypeParameters) then
      some ⟨.comparable, selectIf, fixedMaximum && arity == 3⟩
    else if signature.hasComparator then
      some ⟨.comparator, selectIf, fixedMaximum && arity == 4⟩
    else none

theorem rejects_fixed_arity_mismatch (extremum : Extremum) (primitive : Primitive)
    {expectedArity arity : Nat} (mismatch : arity ≠ expectedArity) :
    fixedPlan extremum primitive expectedArity arity = none := by
  simp [fixedPlan, mismatch]

theorem floating_primitive_uses_runtime (extremum : Extremum) (arity : Nat) :
    (fixedPlan extremum .float arity arity).map Plan.strategy =
        some (.floatingPoint extremum .float) ∧
    (fixedPlan extremum .double arity arity).map Plan.strategy =
        some (.floatingPoint extremum .double) := by
  simp [fixedPlan, primitivePlan]

theorem missing_upper_bounds_keep_generic_comparison (extremum : Extremum)
    (arity : Nat) (primitive : Primitive) (allNumeric isVararg : Bool) :
    (signaturePlan extremum (arity + 1) ⟨primitive, allNumeric, false, false, true, isVararg⟩).map
      Plan.strategy = some .comparable := by
  simp [signaturePlan]

theorem comparator_without_comparable_bound (arity : Nat) (precision : Primitive)
    (allNumeric hasTypeParameters isVararg : Bool) :
    (signaturePlan .minimum (arity + 1) ⟨precision, allNumeric, true, false, hasTypeParameters, isVararg⟩).map
      Plan.selectIf = some .greaterThan ∧
    (signaturePlan .maximum (arity + 1) ⟨precision, allNumeric, true, false, hasTypeParameters, isVararg⟩).map
      Plan.selectIf = some .lessThan := by
  simp [signaturePlan]

theorem fixed_ternary_max_folds_from_right :
    signaturePlan .maximum 3 ⟨.integer, false, false, true, true, false⟩ =
      some ⟨.comparable, .lessThan, true⟩ ∧
    signaturePlan .maximum 4 ⟨.integer, false, true, false, true, false⟩ =
      some ⟨.comparator, .lessThan, true⟩ := by
  decide

theorem vararg_max_folds_from_left :
    signaturePlan .maximum 3 ⟨.integer, false, false, true, true, true⟩ =
      some ⟨.comparable, .lessThan, false⟩ ∧
    signaturePlan .maximum 4 ⟨.integer, false, true, false, true, true⟩ =
      some ⟨.comparator, .lessThan, false⟩ := by
  decide

end ParserProofs.StdlibComparisonPlan

end
