import ParserProofs.KlibIr

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
section

/- Original module: KlibCallArgumentPlan. -/

namespace ParserProofs.Runtime.KlibCallArgumentPlan

open ParserProofs.KlibCallArguments

structure ScanInput where
  words : Array UInt64
  currentCount : UInt64
  pre240Count : UInt64
  legacyCount : UInt64

structure ScanResult where
  representation : UInt64
  receiverCount : UInt64
  actions : Array UInt64

private def actionCode : ValueAction → UInt64
  | .supplied => 0
  | .useDefault => 1
  | .emptyVararg => 2
  | .missingParameter => 3
  | .missingRequired => 4

-- @describe word ParserProofs.Runtime.KlibCallArgumentPlan.run
def run (input : ScanInput) : ScanResult := Id.run do
  let currentCount := input.currentCount.toNat
  let pre240Count := input.pre240Count.toNat
  let legacyStart := currentCount + pre240Count
  let parameterStart := legacyStart + input.legacyCount.toNat
  if input.legacyCount < 2 || input.words.size < parameterStart then
    return ⟨3, 0, #[]⟩
  let plan := layout currentCount pre240Count (input.words.size - parameterStart)
  let (representation, start, stop) : UInt64 × Nat × Nat := match plan.representation with
    | .current => (0, 0, currentCount)
    | .pre240 => (1, currentCount, legacyStart)
    | .legacy => (2, legacyStart, parameterStart)
  let valueStart := start + plan.receiverCount
  let mut actions := #[]
  for index in [valueStart:stop] do
    let present := input.words.getD index 0 != 0
    let parameter := input.words[parameterStart + (index - valueStart)]?
    let flags := parameter.map fun word => (word &&& 1 != 0, word &&& 2 != 0)
    actions := actions.push (actionCode (valueAction present flags))
  return ⟨representation, plan.receiverCount.toUInt64, actions⟩

end ParserProofs.Runtime.KlibCallArgumentPlan

end

section

/- Original module: KlibComponentSelection. -/

namespace ParserProofs.Runtime.KlibComponentSelection

structure Input where
  flags : ByteArray

structure Result where
  index : Option Nat

-- @describe word ParserProofs.Runtime.KlibComponentSelection.run
def run (input : Input) : Result :=
  ⟨ParserProofs.KlibComponentSelection.select input.flags.data⟩

end ParserProofs.Runtime.KlibComponentSelection

end

section

/- Original module: KlibFinallyCleanup. -/

namespace ParserProofs.Runtime.KlibFinallyCleanup

structure Input where
  handlerDepths : Array UInt64
  destinationDepth : Nat

structure Result where
  steps : Array UInt64

-- @describe word ParserProofs.Runtime.KlibFinallyCleanup.run
def run (input : Input) : Result :=
  let plan := KlibFinallyPlan.plan (input.handlerDepths.toList.map UInt64.toNat) input.destinationDepth
  ⟨(plan.flatMap fun step =>
    [UInt64.ofNat step.stackIndex, UInt64.ofNat step.skipping,
      (step.outerHandlerIndex.map UInt64.ofNat).getD (UInt64.ofNat (UInt64.size - 1))]).toArray⟩

end ParserProofs.Runtime.KlibFinallyCleanup

end
end

section
/-
Record-shaped KLIB IR flags decision for the generated word binding.
-/

namespace ParserProofs.Runtime.KlibIrFlags

open ParserProofs.KlibIrFlags

structure Input where
  raw : UInt64

structure Result where
  visibility : UInt64
  modality : UInt64
  classKind : UInt64
  memberKind : UInt64
  typeParameterVariance : UInt64
  isData : Bool
  isExpectClass : Bool
  isValueClass : Bool
  isFunInterface : Bool
  isOperator : Bool
  isInfix : Bool
  isInline : Bool
  isTailrec : Bool
  isExternalFunction : Bool
  isSuspend : Bool
  isExpectFunction : Bool
  hasNonStableParameterNames : Bool
  isPrimaryConstructor : Bool
  isVar : Bool
  isConst : Bool
  isExpectProperty : Bool
  isInlineAccessor : Bool
  isReified : Bool
  isActual : Bool
  isFinalField : Bool
  isStaticField : Bool
  isFakeOverrideField : Bool
  isLocalVar : Bool

def visibilityOrdinal : Visibility → UInt64
  | .internal => 0
  | .«private» => 1
  | .«protected» => 2
  | .«public» => 3
  | .privateToThis => 4
  | .local => 5

def modalityOrdinal : Modality → UInt64
  | .final => 0
  | .open => 1
  | .abstract => 2
  | .sealed => 3

def classKindOrdinal : ClassKind → UInt64
  | .«class» => 0
  | .interface => 1
  | .enumClass => 2
  | .enumEntry => 3
  | .annotationClass => 4
  | .object => 5
  | .companionObject => 6

def memberKindOrdinal : MemberKind → UInt64
  | .declaration => 0
  | .fakeOverride => 1
  | .delegation => 2
  | .synthesized => 3

def varianceOrdinal : Variance → UInt64
  | .«in» => 0
  | .out => 1
  | .invariant => 2

-- @describe word ParserProofs.Runtime.KlibIrFlags.run
def run (input : Input) : Result :=
  let decoded := ParserProofs.KlibIrFlags.decode input.raw
  { visibility := visibilityOrdinal decoded.visibility
    modality := modalityOrdinal decoded.modality
    classKind := classKindOrdinal decoded.classKind
    memberKind := memberKindOrdinal decoded.memberKind
    typeParameterVariance := varianceOrdinal decoded.typeParameterVariance
    isData := decoded.isData
    isExpectClass := decoded.isExpectClass
    isValueClass := decoded.isValueClass
    isFunInterface := decoded.isFunInterface
    isOperator := decoded.isOperator
    isInfix := decoded.isInfix
    isInline := decoded.isInline
    isTailrec := decoded.isTailrec
    isExternalFunction := decoded.isExternalFunction
    isSuspend := decoded.isSuspend
    isExpectFunction := decoded.isExpectFunction
    hasNonStableParameterNames := decoded.hasNonStableParameterNames
    isPrimaryConstructor := decoded.isPrimaryConstructor
    isVar := decoded.isVar
    isConst := decoded.isConst
    isExpectProperty := decoded.isExpectProperty
    isInlineAccessor := decoded.isInlineAccessor
    isReified := decoded.isReified
    isActual := decoded.isActual
    isFinalField := decoded.isFinalField
    isStaticField := decoded.isStaticField
    isFakeOverrideField := decoded.isFakeOverrideField
    isLocalVar := decoded.isLocalVar }

end ParserProofs.Runtime.KlibIrFlags

/-
Record-shaped klib IR index offset scan for the generated scan binding.
Input words are the chunk size, header size (max word for an incomplete header),
and the sizes as signed 64-bit words. The result begins with a status word.
-/

namespace ParserProofs.Runtime.KlibIrIndex

structure Input where
  words : Array UInt64

structure Result where
  output : Array UInt64

-- @describe word ParserProofs.Runtime.KlibIrIndex.run
def run (input : Input) : Result :=
  if input.words.size < 2 then
    ⟨#[1, 0]⟩
  else
    let missingHeader : UInt64 := 18446744073709551615
    let chunkSize := input.words.getD 0 0
    let headerSize := input.words.getD 1 0
    let sizes := (input.words.toList.drop 2).map fun w => w.toInt64.toInt
    let header := if headerSize == missingHeader then none else some headerSize.toNat
    match ParserProofs.KlibIrIndex.offsets chunkSize.toNat header sizes with
    | .ok offsets =>
      ⟨([UInt64.ofNat 0] ++ offsets.map fun o => o.toUInt64).toArray⟩
    | .error (.invalidSize size) =>
      ⟨#[1, size.toInt64.toUInt64]⟩
    | .error .incompleteSizeHeader =>
      ⟨#[2]⟩
    | .error .truncatedPayload =>
      ⟨#[3]⟩

end ParserProofs.Runtime.KlibIrIndex

/-
Record-shaped klib lambda capture scan for the generated binding. Input is
`[hasRoot, root, nodeCount, edgeCount, referenceCount, availableCount,
edge pairs..., reference pairs..., available...]`. Capture signatures are
emitted in the trailing array; hasRoot = 0 yields valid = 1 with an empty
array. Malformed input reports valid = 0.
-/

namespace ParserProofs.Runtime.KlibLambdaCaptures

open ParserProofs.KlibLambdaCaptures

structure Input where
  words : Array UInt64

structure Result where
  valid : UInt64
  captures : Array UInt64

private def readEdges (vals : Array UInt64) (cursor count nodeCount inputCount : Nat) :
    Option (List CaptureEdge × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count * 2 > inputCount - cursor then none
  else
    let rec go (next : Nat) (remaining : Nat) (edges : List CaptureEdge) : Option (List CaptureEdge × Nat) :=
      match remaining with
      | 0 => some (edges.reverse, next)
      | n + 1 =>
        let source := wordAt next
        let target := wordAt (next + 1)
        if source + 1 >= nodeCount || target + 1 >= nodeCount then none
        else
          let edge : CaptureEdge := { source := source, target := target }
          if edges.any fun existing => existing == edge then none
          else go (next + 2) n (edge :: edges)
    termination_by remaining
    go cursor count []

private def readReferences (vals : Array UInt64) (cursor count nodeCount inputCount : Nat) :
    Option (List CaptureReference × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count * 2 > inputCount - cursor then none
  else
    let rec go (next : Nat) (remaining : Nat) (refs : List CaptureReference) : Option (List CaptureReference × Nat) :=
      match remaining with
      | 0 => some (refs.reverse, next)
      | n + 1 =>
        let body := wordAt next
        let signature := wordAt (next + 1)
        if body + 1 >= nodeCount then none
        else go (next + 2) n (({ body := body, signature := signature } : CaptureReference) :: refs)
    termination_by remaining
    go cursor count []

private def readAvailable (vals : Array UInt64) (cursor count inputCount : Nat) :
    Option (List Nat × Nat) :=
  let wordAt := fun index => (vals.getD index 0).toNat
  if cursor > inputCount || count > inputCount - cursor then none
  else
    let rec go (next : Nat) (remaining : Nat) (previous : Option Nat) (available : List Nat) : Option (List Nat × Nat) :=
      match remaining with
      | 0 => some (available.reverse, next)
      | n + 1 =>
        let signature := wordAt next
        match previous with
        | some earlier =>
          if earlier < signature then go (next + 1) n (some signature) (signature :: available)
          else none
        | none => go (next + 1) n (some signature) (signature :: available)
    termination_by remaining
    go cursor count none []

-- @describe word ParserProofs.Runtime.KlibLambdaCaptures.run
def run (input : Input) : Result :=
  let vals := input.words
  let count := vals.size
  if count < 6 then ⟨0, #[]⟩
  else
    let wordAt := fun index => (vals.getD index 0).toNat
    let hasRoot := wordAt 0
    let root := wordAt 1
    let nodeCount := wordAt 2
    let edgeCount := wordAt 3
    let referenceCount := wordAt 4
    let availableCount := wordAt 5
    if hasRoot > 1 || nodeCount == 0 then ⟨0, #[]⟩
    else if hasRoot == 1 && !(root + 1 < nodeCount) then ⟨0, #[]⟩
    else
      match readEdges vals 6 edgeCount nodeCount count with
      | none => ⟨0, #[]⟩
      | some (edges, afterEdges) =>
        match readReferences vals afterEdges referenceCount nodeCount count with
        | none => ⟨0, #[]⟩
        | some (refs, afterRefs) =>
          match readAvailable vals afterRefs availableCount count with
          | none => ⟨0, #[]⟩
          | some (available, afterAvailable) =>
            if afterAvailable != count then ⟨0, #[]⟩
            else if hasRoot == 0 then ⟨1, #[]⟩
            else
              ⟨1, ((captureSignatures nodeCount root edges refs available).map Nat.toUInt64).toArray⟩

end ParserProofs.Runtime.KlibLambdaCaptures

namespace ParserProofs.Runtime.KlibCallableSignatureFFI

open ParserProofs.KlibCallableSignature

private def absent : UInt64 := 0xffffffffffffffff
private def ownerSelf : UInt64 := 0xfffffffffffffffe

@[extern "kswiftk_lean_klib_callable_input"]
opaque readInput (context offset : USize) : UInt64

@[extern "kswiftk_lean_klib_callable_resolve"]
opaque resolveType (context : USize) (index : UInt64) : IO (Option String)

private def optionalIndex (index : UInt64) : Option UInt64 :=
  if index == absent then none else some index

@[export kswiftk_lean_klib_callable_compute]
def compute (context : USize) (flags : UInt8) (contextCount valueCount : USize) : IO (Option String) := do
  let read := fun offset => readInput context (USize.ofNat offset)
  let callable : Callable UInt64 := {
    isConstructor := flags &&& 1 != 0
    hasDispatchReceiver := flags &&& 2 != 0
    isSuspend := flags &&& 4 != 0
    extensionReceiver := optionalIndex (read 0)
    declaredReturn := read 1
    contextParameters := (List.range contextCount.toNat).toArray.map (fun index => read (2 + index))
    valueParameters := (List.range valueCount.toNat).toArray.map fun index =>
      let offset := 2 + contextCount.toNat + 2 * index
      (read offset, optionalIndex (read (offset + 1)))
  }
  materialize callable fun source =>
    resolveType context (match source with
      | .indexed index => index
      | .ownerSelf => ownerSelf)

end ParserProofs.Runtime.KlibCallableSignatureFFI

/-
Record-shaped klib function type shape parse for the generated scan binding.
-/

namespace ParserProofs.Runtime.KlibFunctionTypeShape

open ParserProofs.KlibFunctionTypeShape

structure Input where
  units : Array UInt64

structure Result where
  status : UInt64
  arity : UInt64
  isSuspend : UInt64

-- @describe word ParserProofs.Runtime.KlibFunctionTypeShape.run
def run (input : Input) : Result :=
  match parseShape (input.units.toList.map UInt64.toNat) with
  | some shape => ⟨1, UInt64.ofNat shape.arity, if shape.isSuspend then 1 else 0⟩
  | none => ⟨0, 0, 0⟩

end ParserProofs.Runtime.KlibFunctionTypeShape

namespace ParserProofs.Runtime.KlibPropertyLink

structure Input where
  ownerKind : UInt8
  hasOwner : Bool
  hasBackingField : Bool
  hasGetter : Bool
  hasSetter : Bool
  isExtension : Bool

structure Result where
  linkBackingField : Bool
  setBackingFieldOwner : Bool
  registerGetter : Bool
  registerSetter : Bool
  mapGetter : Bool
  mapSetter : Bool

-- @describe scalar ParserProofs.Runtime.KlibPropertyLink.run
def run (input : Input) : Result :=
  let needsAccessorMap := input.ownerKind == 0 || input.ownerKind == 1 || input.isExtension
  { linkBackingField := input.hasBackingField
    setBackingFieldOwner := input.hasOwner && input.hasBackingField
    registerGetter := input.hasGetter
    registerSetter := input.hasSetter
    mapGetter := needsAccessorMap && input.hasGetter
    mapSetter := needsAccessorMap && input.hasSetter }

theorem missingOwnerLeavesFieldUnparented (input : Input) (h : input.hasOwner = false) :
    (run input).setBackingFieldOwner = false := by
  simp [run, h]

theorem accessorSignatureRegistration (input : Input) :
    ((run input).registerGetter, (run input).registerSetter) = (input.hasGetter, input.hasSetter) := rfl

theorem ordinaryMembersSkipAccessorMaps (input : Input)
    (owner : input.ownerKind = 2) (receiver : input.isExtension = false) :
    ((run input).mapGetter, (run input).mapSetter) = (false, false) := by
  simp [run, owner, receiver]

theorem extensionsMapPresentAccessors (input : Input) (receiver : input.isExtension = true) :
    ((run input).mapGetter, (run input).mapSetter) = (input.hasGetter, input.hasSetter) := by
  simp [run, receiver]

end ParserProofs.Runtime.KlibPropertyLink

namespace ParserProofs.Runtime.KlibPublicSignatureFFI

open ParserProofs.KlibPublicSignature

@[extern "kswiftk_lean_klib_public_signature_read"]
opaque readNode (context : USize) (frame index : UInt64) : IO (UInt8 × UInt64 × UInt64)

@[extern "kswiftk_lean_klib_public_signature_assemble"]
opaque assembleNode (context : USize) (frame : UInt64) : IO Bool

private def read (context : USize) (frame : Nat) (index : UInt64) :
    ExceptT Failure IO Signature := do
  match ← readNode context (UInt64.ofNat frame) index with
  | (0, _, _) => return .common
  | (1, property, _) => return .accessor property
  | (2, container, inner) => return .composite container inner
  | (3, _, _) => return .fileLocal
  | (4, _, _) => return .scopedLocal
  | (5, _, _) => return .local
  | (6, _, _) => return .file
  | _ => throw .decoding

private def assemble (context : USize) (frame : Nat) : ExceptT Failure IO Unit := do
  unless ← assembleNode context (UInt64.ofNat frame) do throw .decoding

@[export kswiftk_lean_klib_public_signature_resolve]
def run (context : USize) (index : UInt64) : IO UInt64 := do
  match ← (resolve (read context) (assemble context) 64 index).run with
  | .ok false => return 0
  | .ok true => return 1
  | .error .depthLimit => return 2
  | .error .decoding => return 3

end ParserProofs.Runtime.KlibPublicSignatureFFI

namespace ParserProofs.Runtime.KlibTypeOp

inductive Action where
  | invalid | typeTest | checkedCast | safeCast | nullAssert | unit | copy
  deriving DecidableEq

structure Input where
  operation : UInt8

structure Result where
  action : Action
  usesSubjectType : Bool := false
  negatesResult : Bool := false
  runtimeCallCanThrow : Bool := false

-- Tags from Kotlin/Native's IrTypeOperator protobuf enum.
-- @describe scalar ParserProofs.Runtime.KlibTypeOp.run
def run (input : Input) : Result :=
  match input.operation with
  | 1 => { action := .checkedCast, runtimeCallCanThrow := true }
  | 3 => { action := .nullAssert }
  | 4 => { action := .unit }
  | 6 => { action := .safeCast }
  | 7 => { action := .typeTest, usesSubjectType := true }
  | 8 => { action := .typeTest, usesSubjectType := true, negatesResult := true }
  | 2 | 5 | 9 | 10 | 11 => { action := .copy }
  | _ => { action := .invalid }

theorem tokenUsesSubjectOnlyForTests (input : Input) :
    (run input).usesSubjectType = true ↔ (run input).action = .typeTest := by
  unfold run
  split <;> decide

theorem onlyTypeTestsNegate (input : Input) :
    (run input).negatesResult = true → (run input).action = .typeTest := by
  unfold run
  split <;> decide

theorem onlyCheckedCastHasThrowingRuntimeCall (input : Input) :
    (run input).runtimeCallCanThrow = true ↔ (run input).action = .checkedCast := by
  unfold run
  split <;> decide

end ParserProofs.Runtime.KlibTypeOp
end
