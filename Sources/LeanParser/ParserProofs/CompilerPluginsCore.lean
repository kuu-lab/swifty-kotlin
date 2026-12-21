import ParserProofs.IncrementalCache

set_option warningAsError true


namespace ParserProofs.AllOpenSelection

structure Entity where
  kind : Nat
  parentPlusOne : Nat
  isPrivate : Bool
  flags : Nat
  annotations : List String
  deriving Repr

def kindClass := 0
def kindFunction := 1
def kindProperty := 2
def flagFinal := 1
def flagSynthetic := 2
def flagImported := 4
def flagPrecomputed := 8

def hasFlag (flags flag : Nat) : Bool := (flags / flag) % 2 == 1

def hasTrigger (triggers : List String) (entity : Entity) : Bool :=
  entity.annotations.any fun annotation => triggers.contains annotation

def eligibleClass (triggers : List String) (entity : Entity) : Bool :=
  entity.kind == kindClass &&
  !hasFlag entity.flags flagSynthetic &&
  !hasFlag entity.flags flagImported &&
  !hasFlag entity.flags flagPrecomputed &&
  hasTrigger triggers entity

def classIndexes (triggers : List String) (entities : List Entity) : List Nat :=
  (List.range entities.length).filter fun index =>
    match entities[index]? with
    | some entity => eligibleClass triggers entity
    | none => false

def openableMemberKind (kind : Nat) : Bool :=
  kind == kindClass || kind == kindFunction || kind == kindProperty

def directMemberOf (classes : List Nat) (entity : Entity) : Bool :=
  entity.parentPlusOne != 0 && classes.contains (entity.parentPlusOne - 1)

def eligibleMember (classes : List Nat) (entity : Entity) : Bool :=
  directMemberOf classes entity &&
  openableMemberKind entity.kind &&
  !entity.isPrivate &&
  !hasFlag entity.flags flagFinal &&
  !hasFlag entity.flags flagSynthetic &&
  !hasFlag entity.flags flagImported

def memberIndexes (classes : List Nat) (entities : List Entity) : List Nat :=
  (List.range entities.length).filter fun index =>
    match entities[index]? with
    | some entity => eligibleMember classes entity
    | none => false

def selectOpen (triggers : List String) (entities : List Entity) : List Nat :=
  let classes := classIndexes triggers entities
  classes ++ memberIndexes classes entities

def entity (kind parentPlusOne : Nat) (isPrivate : Bool) (flags : Nat) (annotations : List String) : Entity :=
  ⟨kind, parentPlusOne, isPrivate, flags, annotations⟩

theorem mem_classIndexes_iff (triggers : List String) (entities : List Entity) (index : Nat) :
    index ∈ classIndexes triggers entities ↔
      ∃ e, entities[index]? = some e ∧ eligibleClass triggers e = true := by
  unfold classIndexes
  simp only [List.mem_filter, List.mem_range]
  constructor
  · rintro ⟨hLt, hMatch⟩
    refine ⟨entities[index], by simp [hLt], ?_⟩
    simpa [hLt] using hMatch
  · rintro ⟨e, hAt, hElig⟩
    have hLt : index < entities.length := by
      by_cases h : index < entities.length
      · exact h
      · simp [List.getElem?_eq_none (Nat.le_of_not_lt h)] at hAt
    refine ⟨hLt, ?_⟩
    simp [hAt, hElig]

theorem mem_memberIndexes_iff (classes : List Nat) (entities : List Entity) (index : Nat) :
    index ∈ memberIndexes classes entities ↔
      ∃ e, entities[index]? = some e ∧ eligibleMember classes e = true := by
  unfold memberIndexes
  simp only [List.mem_filter, List.mem_range]
  constructor
  · rintro ⟨hLt, hMatch⟩
    refine ⟨entities[index], by simp [hLt], ?_⟩
    simpa [hLt] using hMatch
  · rintro ⟨e, hAt, hElig⟩
    have hLt : index < entities.length := by
      by_cases h : index < entities.length
      · exact h
      · simp [List.getElem?_eq_none (Nat.le_of_not_lt h)] at hAt
    refine ⟨hLt, ?_⟩
    simp [hAt, hElig]

theorem eligibleClass_iff (triggers : List String) (e : Entity) :
    eligibleClass triggers e = true ↔
      e.kind = kindClass ∧
      hasFlag e.flags flagSynthetic = false ∧
      hasFlag e.flags flagImported = false ∧
      hasFlag e.flags flagPrecomputed = false ∧
      hasTrigger triggers e = true := by
  simp [eligibleClass, Bool.and_eq_true, beq_iff_eq, and_assoc]

theorem eligibleMember_iff (classes : List Nat) (e : Entity) :
    eligibleMember classes e = true ↔
      directMemberOf classes e = true ∧
      openableMemberKind e.kind = true ∧
      e.isPrivate = false ∧
      hasFlag e.flags flagFinal = false ∧
      hasFlag e.flags flagSynthetic = false ∧
      hasFlag e.flags flagImported = false := by
  simp [eligibleMember, Bool.and_eq_true, and_assoc]

theorem selectOpen_mem_iff (triggers : List String) (entities : List Entity) (index : Nat) :
    index ∈ selectOpen triggers entities ↔
      index ∈ classIndexes triggers entities ∨
      index ∈ memberIndexes (classIndexes triggers entities) entities := by
  simp [selectOpen]

end ParserProofs.AllOpenSelection


namespace ParserProofs.NoArgOverlap

structure ConstructorInput where
  parameterCount : Nat
  defaultFlags : List Bool
  isPrimary : Bool
  deriving Repr

def boolAt (flags : List Bool) (index : Nat) : Bool :=
  match flags[index]? with
  | some true => true
  | _ => false

def allParametersDefaulted (parameterCount : Nat) (flags : List Bool) : Bool :=
  (List.range parameterCount).all fun index => boolAt flags index

def shouldSkip (ctors : List ConstructorInput) : Bool :=
  ctors.any (fun ctor => ctor.parameterCount == 0) ||
  ctors.any (fun ctor => ctor.isPrimary && allParametersDefaulted ctor.parameterCount ctor.defaultFlags)

theorem shouldSkip_eq_true_iff (ctors : List ConstructorInput) :
    shouldSkip ctors = true ↔
      ∃ ctor ∈ ctors,
        ctor.parameterCount = 0 ∨
        (ctor.isPrimary = true ∧ allParametersDefaulted ctor.parameterCount ctor.defaultFlags = true) := by
  simp only [shouldSkip, Bool.or_eq_true, List.any_eq_true, beq_iff_eq, Bool.and_eq_true]
  constructor
  · rintro (⟨c, hc, hZero⟩ | ⟨c, hc, hPrim, hAll⟩)
    · exact ⟨c, hc, Or.inl hZero⟩
    · exact ⟨c, hc, Or.inr ⟨hPrim, hAll⟩⟩
  · rintro ⟨c, hc, hZero | ⟨hPrim, hAll⟩⟩
    · exact Or.inl ⟨c, hc, hZero⟩
    · exact Or.inr ⟨c, hc, hPrim, hAll⟩

theorem zero_arg_constructor_skips (ctors : List ConstructorInput) (ctor : ConstructorInput)
    (hMem : ctor ∈ ctors) (hZero : ctor.parameterCount = 0) :
    shouldSkip ctors = true :=
  (shouldSkip_eq_true_iff ctors).mpr ⟨ctor, hMem, Or.inl hZero⟩

theorem all_default_primary_skips (ctors : List ConstructorInput) (ctor : ConstructorInput)
    (hMem : ctor ∈ ctors) (hPrim : ctor.isPrimary = true)
    (hAll : ∀ index < ctor.parameterCount, boolAt ctor.defaultFlags index = true) :
    shouldSkip ctors = true := by
  apply (shouldSkip_eq_true_iff ctors).mpr
  refine ⟨ctor, hMem, Or.inr ⟨hPrim, ?_⟩⟩
  simp only [allParametersDefaulted, List.all_eq_true, List.mem_range]
  exact hAll

theorem secondary_with_nonzero_params_does_not_skip (ctors : List ConstructorInput)
    (hNonZero : ∀ c ∈ ctors, c.parameterCount ≠ 0)
    (hNoPrimary : ∀ c ∈ ctors, c.isPrimary = false) :
    shouldSkip ctors = false := by
  cases h : shouldSkip ctors with
  | false => rfl
  | true =>
    rcases (shouldSkip_eq_true_iff ctors).mp h with ⟨c, hc, hZero | ⟨hPrim, _⟩⟩
    · exact absurd hZero (hNonZero c hc)
    · have hFalse := hNoPrimary c hc
      rw [hFalse] at hPrim
      contradiction

end ParserProofs.NoArgOverlap


namespace ParserProofs.PowerAssertCaptures

/-- The operator distinction that affects capture ordering. Every ordinary
    operator shares the same left/operator/right capture shape. -/
inductive BinaryCaptureOperator where
  | ordinary
  | logicalAnd
  | logicalOr
  deriving Repr, DecidableEq

/-- Source metadata needed by the capture algorithm. `hasRange` models the
    production arena lookup: a missing range suppresses that subtree and makes
    parent operator-column lookup fall back to the parent start column. -/
structure CaptureCore where
  exprID : Nat
  start : Nat
  finish : Nat
  hasRange : Bool
  deriving Repr, DecidableEq

/-- The expression cases inspected by power-assert capture collection. All
    other expressions are leaves because the production collector does not
    traverse them. -/
inductive CaptureExpr where
  | other (core : CaptureCore)
  | binary (core : CaptureCore) (op : BinaryCaptureOperator) (lhs rhs : CaptureExpr)
  | unary (core : CaptureCore) (operand : CaptureExpr)
  | nameRef (core : CaptureCore)
  | call (core : CaptureCore)
  | memberCall (core : CaptureCore) (receiver : CaptureExpr)
  deriving Repr

structure CaptureText where
  bytes : Array UInt8
  characterWidths : Array Nat
  deriving Repr

structure Capture where
  exprID : Nat
  columnOffset : Nat
  deriving Repr, DecidableEq

def CaptureExpr.core : CaptureExpr → CaptureCore
  | .other core => core
  | .binary core _ _ _ => core
  | .unary core _ => core
  | .nameRef core => core
  | .call core => core
  | .memberCall core _ => core

def CaptureExpr.rangeFinish? : CaptureExpr → Option Nat
  | expr => if expr.core.hasRange then some expr.core.finish else none

def CaptureExpr.rangeStart? : CaptureExpr → Option Nat
  | expr => if expr.core.hasRange then some expr.core.start else none

def characterCount (text : CaptureText) : Nat := text.characterWidths.size

def validStartColumn (text : CaptureText) (baseOffset start : Nat) : Bool :=
  start ≥ baseOffset && start - baseOffset < characterCount text

def characterByteOffset (text : CaptureText) (characterIndex : Nat) : Nat :=
  (text.characterWidths.toList.take characterIndex).foldl (· + ·) 0

def byteAt (text : CaptureText) (byteIndex : Nat) : UInt8 :=
  text.bytes.getD byteIndex 0

def isDotCharacter (text : CaptureText) (characterIndex : Nat) : Bool :=
  text.characterWidths.getD characterIndex 0 == 1 &&
    byteAt text (characterByteOffset text characterIndex) == 46

def firstDotCharacterFrom (text : CaptureText) (dropCount : Nat) : Option Nat :=
  (List.range (characterCount text)).find? fun index =>
    index ≥ dropCount && isDotCharacter text index

/-- Member captures use the character after the first dot following the
    receiver. The production scanner counts Swift characters, while source
    ranges are byte offsets; `characterWidths` is therefore part of the typed
    input instead of an approximation inside Lean. -/
def memberCaptureColumn (text : CaptureText) (baseOffset start : Nat)
    (receiverFinish : Option Nat) : Nat :=
  match receiverFinish with
  | none => start - baseOffset
  | some finish =>
    match firstDotCharacterFrom text (finish - baseOffset) with
    | some dotIndex => dotIndex + 1
    | none => start - baseOffset

def scanByteRangeAux (text : CaptureText) (position stop fuel : Nat) : Option Nat :=
  match fuel with
  | 0 => none
  | fuel + 1 =>
    if position ≥ stop then
      none
    else
      let byte := byteAt text position
      if position < text.bytes.size && byte != 32 && byte != 9 then
        some position
      else
        scanByteRangeAux text (position + 1) stop fuel

/-- Scan the byte interval between two operands for the first non-space,
    non-tab byte. The interval upper bound is checked against the production
    call-line character count, deliberately preserving that historical mixed
    byte/character contract. -/
def scanOperatorBytes (text : CaptureText) (start finish : Nat) : Option Nat :=
  scanByteRangeAux text start finish (finish - start)

def binaryOperatorColumn (text : CaptureText) (baseOffset : Nat)
    (lhsFinish rhsStart : Option Nat) : Option Nat := do
  let lhsFinish ← lhsFinish
  let rhsStart ← rhsStart
  if lhsFinish ≥ baseOffset && rhsStart ≥ baseOffset then
    let start := lhsFinish - baseOffset
    let finish := rhsStart - baseOffset
    if finish ≤ characterCount text && start < finish then
      some ((scanOperatorBytes text start finish).getD start)
    else
      none
  else
    none

/-- Collect captures in the same order as the production implementation:
    ordinary binary expressions are left/operator/right, short-circuit binary
    expressions are only the operator result, unary expressions are operator
    then operand, and member calls are receiver then member access. -/
def collect (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr) : List Capture :=
  if !expr.core.hasRange then
    []
  else if !validStartColumn text baseOffset expr.core.start then
    []
  else
    match expr with
    | .other _ => []
    | .binary core op lhs rhs =>
      let startColumn := core.start - baseOffset
      let operatorColumn := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD startColumn
      if op == .logicalAnd || op == .logicalOr then
        [{ exprID := core.exprID, columnOffset := operatorColumn }]
      else
        collect text baseOffset lhs ++
          [{ exprID := core.exprID, columnOffset := operatorColumn }] ++
          collect text baseOffset rhs
    | .unary core operand =>
      { exprID := core.exprID, columnOffset := core.start - baseOffset } ::
        collect text baseOffset operand
    | .nameRef core =>
      [{ exprID := core.exprID, columnOffset := core.start - baseOffset }]
    | .call core =>
      [{ exprID := core.exprID, columnOffset := core.start - baseOffset }]
    | .memberCall core receiver =>
      let column := memberCaptureColumn text baseOffset core.start receiver.rangeFinish?
      let memberCaptures :=
        if column < characterCount text then
          [{ exprID := core.exprID, columnOffset := column }]
        else
          []
      collect text baseOffset receiver ++ memberCaptures

private def collectInto (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr)
    (suffix : List Capture) : List Capture :=
  if !expr.core.hasRange then
    suffix
  else if !validStartColumn text baseOffset expr.core.start then
    suffix
  else
    match expr with
    | .other _ => suffix
    | .binary core op lhs rhs =>
      let startColumn := core.start - baseOffset
      let operatorColumn := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD startColumn
      if op == .logicalAnd || op == .logicalOr then
        { exprID := core.exprID, columnOffset := operatorColumn } :: suffix
      else
        collectInto text baseOffset lhs
          ({ exprID := core.exprID, columnOffset := operatorColumn } ::
            collectInto text baseOffset rhs suffix)
    | .unary core operand =>
      { exprID := core.exprID, columnOffset := core.start - baseOffset } ::
        collectInto text baseOffset operand suffix
    | .nameRef core =>
      { exprID := core.exprID, columnOffset := core.start - baseOffset } :: suffix
    | .call core =>
      { exprID := core.exprID, columnOffset := core.start - baseOffset } :: suffix
    | .memberCall core receiver =>
      let column := memberCaptureColumn text baseOffset core.start receiver.rangeFinish?
      let nextSuffix :=
        if column < characterCount text then
          { exprID := core.exprID, columnOffset := column } :: suffix
        else
          suffix
      collectInto text baseOffset receiver nextSuffix

private def collectFast (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr) :
    List Capture :=
  collectInto text baseOffset expr []

private theorem collectInto_eq (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr)
    (suffix : List Capture) :
    collectInto text baseOffset expr suffix = collect text baseOffset expr ++ suffix := by
  induction expr generalizing suffix with
  | other core =>
    simp [collectInto, collect]
  | binary core op lhs rhs ihl ihr =>
    simp only [collectInto, collect, CaptureExpr.core]
    by_cases hrange : core.hasRange = true
    · simp only [hrange, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
      by_cases hvalid : validStartColumn text baseOffset core.start = true
      · simp only [hvalid, Bool.not_true, Bool.false_eq_true, ↓reduceIte]
        by_cases hop : (op == .logicalAnd || op == .logicalOr) = true
        · simp [hop]
        · simp only [hop, Bool.false_eq_true, ↓reduceIte, ihl, ihr, List.append_assoc, List.cons_append, List.nil_append]
      · simp [hvalid]
    · simp [hrange]
  | unary core operand ih =>
    simp only [collectInto, collect, CaptureExpr.core]
    by_cases hrange : core.hasRange = true
    · by_cases hvalid : validStartColumn text baseOffset core.start = true
      · simp [hrange, hvalid, ih]
      · simp [hrange, hvalid]
    · simp [hrange]
  | nameRef core =>
    simp only [collectInto, collect, CaptureExpr.core]
    by_cases hrange : core.hasRange = true
    · by_cases hvalid : validStartColumn text baseOffset core.start = true <;> simp [hrange, hvalid]
    · simp [hrange]
  | call core =>
    simp only [collectInto, collect, CaptureExpr.core]
    by_cases hrange : core.hasRange = true
    · by_cases hvalid : validStartColumn text baseOffset core.start = true <;> simp [hrange, hvalid]
    · simp [hrange]
  | memberCall core receiver ih =>
    simp only [collectInto, collect, CaptureExpr.core]
    by_cases hrange : core.hasRange = true
    · by_cases hvalid : validStartColumn text baseOffset core.start = true
      · simp only [hrange, hvalid, Bool.not_true, Bool.false_eq_true, ↓reduceIte, ih]
        split <;> simp
      · simp [hrange, hvalid]
    · simp [hrange]

@[csimp] private theorem collect_eq_fast : @collect = @collectFast := by
  funext text baseOffset expr
  symm
  simpa [collectFast] using collectInto_eq text baseOffset expr []

theorem short_circuit_and_captures_only_overall_result
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (lhs rhs : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.binary core .logicalAnd lhs rhs) =
      [{
        exprID := core.exprID,
        columnOffset := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD (core.start - baseOffset)
      }] := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem short_circuit_or_captures_only_overall_result
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (lhs rhs : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.binary core .logicalOr lhs rhs) =
      [{
        exprID := core.exprID,
        columnOffset := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD (core.start - baseOffset)
      }] := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem ordinary_binary_capture_order
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (lhs rhs : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.binary core .ordinary lhs rhs) =
      collect text baseOffset lhs ++
        [{
          exprID := core.exprID,
          columnOffset := (binaryOperatorColumn text baseOffset lhs.rangeFinish? rhs.rangeStart?).getD (core.start - baseOffset)
        }] ++
        collect text baseOffset rhs := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem unary_capture_order
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (operand : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.unary core operand) =
      { exprID := core.exprID, columnOffset := core.start - baseOffset } ::
        collect text baseOffset operand := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem member_capture_order
    (text : CaptureText) (baseOffset : Nat) (core : CaptureCore) (receiver : CaptureExpr)
    (valid : validStartColumn text baseOffset core.start = true)
    (hasRange : core.hasRange = true) :
    collect text baseOffset (.memberCall core receiver) =
      collect text baseOffset receiver ++
        (if memberCaptureColumn text baseOffset core.start receiver.rangeFinish? < characterCount text then
          [{
            exprID := core.exprID,
            columnOffset := memberCaptureColumn text baseOffset core.start receiver.rangeFinish?
          }]
        else
          []) := by
  simp [collect, valid, hasRange, CaptureExpr.core]

theorem invalid_start_suppresses_whole_subtree
    (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr)
    (invalid : validStartColumn text baseOffset expr.core.start = false) :
    collect text baseOffset expr = [] := by
  cases expr <;> simp [CaptureExpr.core] at invalid <;> simp [collect, invalid, CaptureExpr.core]

theorem missing_range_suppresses_whole_subtree
    (text : CaptureText) (baseOffset : Nat) (expr : CaptureExpr)
    (missing : expr.core.hasRange = false) :
    collect text baseOffset expr = [] := by
  cases expr <;> simp [CaptureExpr.core] at missing <;> simp [collect, missing, CaptureExpr.core]

/-- Fixed-width node records in the typed word input. Child fields store the
    child node index plus one so zero can mean absence. -/
def wireNodeWidth := 8

def wireKindOther := 0
def wireKindBinary := 1
def wireKindUnary := 2
def wireKindNameRef := 3
def wireKindCall := 4
def wireKindMemberCall := 5

def wireOperatorOrdinary := 0
def wireOperatorLogicalAnd := 1
def wireOperatorLogicalOr := 2

structure WireNode where
  kind : Nat
  exprID : Nat
  start : Nat
  finish : Nat
  firstChildPlusOne : Nat
  secondChildPlusOne : Nat
  operatorTag : Nat
  hasRange : Nat
  deriving Repr, DecidableEq

def wordAt (words : Array Nat) (index : Nat) : Nat :=
  words.getD index 0

def wireNodeAt (words : Array Nat) (index : Nat) : WireNode :=
  let offset := 1 + index * wireNodeWidth
  {
    kind := wordAt words offset
    exprID := wordAt words (offset + 1)
    start := wordAt words (offset + 2)
    finish := wordAt words (offset + 3)
    firstChildPlusOne := wordAt words (offset + 4)
    secondChildPlusOne := wordAt words (offset + 5)
    operatorTag := wordAt words (offset + 6)
    hasRange := wordAt words (offset + 7)
  }

def wireCore (node : WireNode) : CaptureCore :=
  ⟨node.exprID, node.start, node.finish, node.hasRange != 0⟩

def decodeWireOperator : Nat → Option BinaryCaptureOperator
  | 0 => some .ordinary
  | 1 => some .logicalAnd
  | 2 => some .logicalOr
  | _ => none

def decodeChildIndex (childPlusOne nodeCount : Nat) : Option Nat :=
  if childPlusOne == 0 then
    none
  else
    let index := childPlusOne - 1
    if index < nodeCount then some index else none

def decodeWireExpr (words : Array Nat) (nodeCount : Nat) : Nat → Nat → Option CaptureExpr
  | 0, _ => none
  | fuel + 1, index =>
    if index ≥ nodeCount then
      none
    else
      let node := wireNodeAt words index
      let core := wireCore node
      match node.kind with
      | 0 => some (.other core)
      | 1 => do
        let op ← decodeWireOperator node.operatorTag
        let lhsIndex ← decodeChildIndex node.firstChildPlusOne nodeCount
        let rhsIndex ← decodeChildIndex node.secondChildPlusOne nodeCount
        let lhs ← decodeWireExpr words nodeCount fuel lhsIndex
        let rhs ← decodeWireExpr words nodeCount fuel rhsIndex
        some (.binary core op lhs rhs)
      | 2 => do
        let operandIndex ← decodeChildIndex node.firstChildPlusOne nodeCount
        let operand ← decodeWireExpr words nodeCount fuel operandIndex
        some (.unary core operand)
      | 3 => some (.nameRef core)
      | 4 => some (.call core)
      | 5 => do
        let receiverIndex ← decodeChildIndex node.firstChildPlusOne nodeCount
        let receiver ← decodeWireExpr words nodeCount fuel receiverIndex
        some (.memberCall core receiver)
      | _ => none

def sliceWords (words : Array Nat) (start count : Nat) : Array Nat :=
  (List.range count).foldl (fun values index => values.push (wordAt words (start + index))) #[]

def natSum (values : Array Nat) : Nat :=
  values.toList.foldl (· + ·) 0

def parseWireText (words : Array Nat) (position : Nat) : Option CaptureText := do
  if position + 2 > words.size then
    none
  else
    let characterTotal := wordAt words position
    let widthCount := wordAt words (position + 1)
    if characterTotal != widthCount then
      none
    else
      let widthsStart := position + 2
      let byteCountPosition := widthsStart + widthCount
      if byteCountPosition ≥ words.size then
        none
      else
        let byteCount := wordAt words byteCountPosition
        let bytesStart := byteCountPosition + 1
        if bytesStart + byteCount != words.size then
          none
        else
          let widths := sliceWords words widthsStart widthCount
          let byteWords := sliceWords words bytesStart byteCount
          if natSum widths != byteCount || byteWords.toList.any (· > 255) then
            none
          else
            some {
              bytes := byteWords.map UInt8.ofNat
              characterWidths := widths
            }

def decodeWireInput (words : Array Nat) (rootIndex : Nat) : Option (CaptureText × CaptureExpr) := do
  if words.size == 0 then
    none
  else
    let nodeCount := wordAt words 0
    let nodesEnd := 1 + nodeCount * wireNodeWidth
    if nodeCount == 0 || rootIndex ≥ nodeCount || nodesEnd > words.size then
      none
    else
      let expr ← decodeWireExpr words nodeCount (nodeCount + 1) rootIndex
      let text ← parseWireText words nodesEnd
      some (text, expr)

def collectWire (words : Array Nat) (rootIndex baseOffset : Nat) : Option (List Capture) := do
  let (text, expr) ← decodeWireInput words rootIndex
  some (collect text baseOffset expr)

def encodeCaptures (captures : List Capture) : Array UInt64 :=
  captures.foldl (fun words capture =>
    (words.push (UInt64.ofNat capture.exprID)).push (UInt64.ofNat capture.columnOffset)) #[]

end ParserProofs.PowerAssertCaptures


namespace ParserProofs.PluginOptions

open ParserProofs.CLIArguments

def pluginPrefix : List UInt8 := [0x70, 0x6c, 0x75, 0x67, 0x69, 0x6e, 0x3a]
def colonByte : UInt8 := 0x3a
def equalsByte : UInt8 := 0x3d

def findByteLoop (bytes : List UInt8) (pos finish : Nat) (needle : UInt8) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if pos < finish then
      if bytes.getD pos 0 == needle then
        some pos
      else
        findByteLoop bytes (pos + 1) finish needle fuel
    else
      none

private def findByteFastGo (rem : List UInt8) (pos finish : Nat) (needle : UInt8) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if pos < finish then
      let (byte, nextRem) : UInt8 × List UInt8 := match rem with
        | [] => (0, [])
        | b :: rest => (b, rest)
      if byte == needle then
        some pos
      else
        findByteFastGo nextRem (pos + 1) finish needle fuel
    else
      none

private theorem findByteFastGo_eq (bytes : List UInt8) (pos finish : Nat) (needle : UInt8)
    (fuel : Nat) :
    findByteFastGo (bytes.drop pos) pos finish needle fuel =
      findByteLoop bytes pos finish needle fuel := by
  induction fuel generalizing pos with
  | zero => rfl
  | succ fuel ih =>
    simp only [findByteFastGo, findByteLoop]
    split
    · by_cases hlt : pos < bytes.length
      · have hdrop : bytes.drop pos = bytes[pos] :: bytes.drop (pos + 1) :=
          List.drop_eq_getElem_cons hlt
        have hget : bytes.getD pos 0 = bytes[pos] := by
          simp [List.getD_eq_getElem?_getD, hlt]
        rw [hdrop, hget]
        simp only [ih]
      · have hdrop : bytes.drop pos = [] := List.drop_eq_nil_of_le (by omega)
        have hdrop_next : bytes.drop (pos + 1) = [] := List.drop_eq_nil_of_le (by omega)
        have hget : bytes.getD pos 0 = 0 := by
          simp [List.getD_eq_getElem?_getD, List.getElem?_eq_none (by omega : bytes.length ≤ pos)]
        rw [hdrop, hget]
        have h := ih (pos + 1)
        rw [hdrop_next] at h
        simp only [h]
    · rfl

private def findByteLoopFast (bytes : List UInt8) (pos finish : Nat) (needle : UInt8)
    (fuel : Nat) : Option Nat :=
  findByteFastGo (bytes.drop pos) pos finish needle fuel

@[csimp] private theorem findByteLoop_eq_fast : @findByteLoop = @findByteLoopFast := by
  funext bytes pos finish needle fuel
  symm
  exact findByteFastGo_eq bytes pos finish needle fuel

def findByte (bytes : List UInt8) (start : Nat) (needle : UInt8) : Option Nat :=
  findByteLoop bytes start bytes.length needle (bytes.length + 1)

structure PluginOption where
  pluginID : List UInt8
  key : List UInt8
  value : List UInt8
  deriving Repr, BEq

/-- Parse exactly the legacy shape `plugin:<id>:<key>=<value>`. Only the
    first colon and first equals sign are delimiters; later ones remain part
    of the key or value. Empty keys, values, and IDs retain legacy behavior. -/
def parseFlag (bytes : List UInt8) : Option PluginOption :=
  if bytes.take pluginPrefix.length != pluginPrefix then
    none
  else do
    let colon ← findByte bytes pluginPrefix.length colonByte
    let equals ← findByte bytes (colon + 1) equalsByte
    some {
      pluginID := slice bytes pluginPrefix.length (colon - pluginPrefix.length)
      key := slice bytes (colon + 1) (equals - colon - 1)
      value := slice bytes (equals + 1) (bytes.length - equals - 1)
    }

def collectValid : List (List UInt8) → List PluginOption → List PluginOption
  | [], acc => acc.reverse
  | flag :: rest, acc =>
    match parseFlag flag with
    | some option => collectValid rest (option :: acc)
    | none => collectValid rest acc

def serializeOption (option : PluginOption) : List UInt8 :=
  appendFrame (appendFrame (appendFrame [] option.pluginID) option.key) option.value

def serializeOptions (options : List PluginOption) : List UInt8 := Id.run do
  let mut words := (writeU64 options.length).toArray
  for option in options do
    for byte in serializeOption option do
      words := words.push byte
  return words.toList

def plan (bytes : List UInt8) : List UInt8 :=
  match parseInput bytes with
  | some flags => serializeOptions (collectValid flags [])
  | none => []

def valuesFor (bytes : List UInt8) (pluginID key : List UInt8) : Option (List (List UInt8)) := do
  let flags ← parseInput bytes
  some ((collectValid flags []).filterMap fun option =>
    if option.pluginID == pluginID && option.key == key then some option.value else none)

theorem parseFlag_rejects_wrong_prefix (bytes : List UInt8)
    (hPrefix : bytes.take pluginPrefix.length ≠ pluginPrefix) :
    parseFlag bytes = none := by
  simp [parseFlag, hPrefix]

theorem parseFlag_rejects_missing_colon (bytes : List UInt8)
    (hNoColon : findByte bytes pluginPrefix.length colonByte = none) :
    parseFlag bytes = none := by
  unfold parseFlag
  split
  · rfl
  · simp [hNoColon]

theorem parseFlag_rejects_missing_equals (bytes : List UInt8) (colon : Nat)
    (hColon : findByte bytes pluginPrefix.length colonByte = some colon)
    (hNoEq : findByte bytes (colon + 1) equalsByte = none) :
    parseFlag bytes = none := by
  unfold parseFlag
  split
  · rfl
  · simp [hColon, hNoEq]

theorem collectValid_preserves_input_order (flags : List (List UInt8)) (acc : List PluginOption) :
    collectValid flags acc = acc.reverse ++ flags.filterMap parseFlag := by
  induction flags generalizing acc with
  | nil => simp [collectValid]
  | cons flag rest ih =>
    unfold collectValid
    cases h : parseFlag flag with
    | none =>
      simp [ih acc, h]
    | some opt =>
      simp [ih (opt :: acc), h, List.append_assoc]

theorem plan_rejects_malformed_input (bytes : List UInt8)
    (hMalformed : parseInput bytes = none) :
    plan bytes = [] := by
  simp [plan, hMalformed]

end ParserProofs.PluginOptions

/-
KUU-5011: serializer required-field inspection and default-value masks.

Given the element count and per-element optional flags, produces the
`all`/`optional`/`required` masks the generated deserializer uses, plus the
missing-field decision and the default-constructor bitmask for a given
`seen` mask. Masks are computed over Nat bit operations; the host maps them
onto signed 32-bit ints (at most 31 elements, so bit 31 never participates
except in the count >= 32 case where allMask is all ones).
-/

namespace ParserProofs

/-- allMask: bits 0..<count set, or all ones when count >= 32. -/
def smAllMask (count : Nat) : Nat :=
  if count >= 32 then 0xFFFFFFFF else (1 <<< count) - 1

/-- optionalMask: bits of the elements carrying a default value. -/
def smOptionalMask (count : Nat) (hasDefault : Nat → Bool) : Nat :=
  (List.range count).foldl (fun acc i => if hasDefault i then acc ||| (1 <<< i) else acc) 0

/-- requiredMask: elements without defaults, within allMask. -/
def smRequiredMask (allMask optionalMask : Nat) : Nat :=
  allMask - (allMask &&& optionalMask)

/-- Missing-field decision: some required bit is unread. -/
def smMissing (seen requiredMask : Nat) : Bool :=
  (seen &&& requiredMask) != requiredMask

/-- Default-constructor bitmask: optional bits that were not read. -/
def smDefaults (seen optionalMask : Nat) : Nat :=
  optionalMask - (seen &&& optionalMask)

/-- Full plan from element count + optional flags. -/
def smPlan (count : Nat) (hasDefault : Nat → Bool) : Nat × Nat × Nat :=
  let all := smAllMask count
  let optional := smOptionalMask count hasDefault
  (all, optional, smRequiredMask all optional)

end ParserProofs

/-
KUU-5010: serialization plugin property selection and SerialName shaping.

Input model: each child declaration of the class carries
- eligibility bits (property kind, non-synthetic, non-static, non-Transient)
- its fallback property name (interned id)
- the first arguments of its `@SerialName` annotations, in order, as byte
  lists (host guarantees ASCII; non-ASCII input is rejected upstream and the
  host falls back).

The scan selects eligible children preserving declaration order, picks the
first shaping-successful annotation argument, and applies the shaping rule:
trim ASCII whitespace, remove every `value=` occurrence, trim again, then
unquote when wrapped in `"`, else use the trimmed text when non-empty.
Shaping failure (empty result) falls back to the property name.
-/

namespace ParserProofs

structure SPChild where
  eligible : Bool
  nameId : Nat
  snArgs : List (List Nat)
  deriving Repr, DecidableEq

def spIsWS (b : Nat) : Bool := b == 32 || b == 9 || b == 10 || b == 13

def spTrim (bytes : List Nat) : List Nat :=
  let rec dropWhileWS : List Nat → List Nat
    | [] => []
    | x :: xs => if spIsWS x then dropWhileWS xs else x :: xs
  dropWhileWS (dropWhileWS bytes.reverse).reverse

/-- Remove every occurrence of `value=` (the bytes of "value=").
    Fuel-bounded; the recursion consumes at least one byte per step, so
    `bytes.length + 1` always suffices. -/
def spStripValueEqF (fuel : Nat) (bytes : List Nat) : List Nat :=
  let needle := [118, 97, 108, 117, 101, 61] -- "value="
  match fuel with
  | 0 => []
  | n + 1 =>
    match bytes with
    | [] => []
    | x :: rest =>
      if needle.isPrefixOf bytes then spStripValueEqF n (bytes.drop 6)
      else x :: spStripValueEqF n rest

def spStripValueEq (bytes : List Nat) : List Nat := spStripValueEqF (bytes.length + 1) bytes

def spShape (bytes : List Nat) : Option (List Nat) :=
  let trimmed := spTrim (spStripValueEq (spTrim bytes))
  if trimmed.length >= 2 && trimmed.head? == some 34 && trimmed.getLast? == some 34 then
    some ((trimmed.drop 1).dropLast)
  else if trimmed.isEmpty then none
  else some trimmed

/-- Only the first annotation argument participates; an empty shaped
    result keeps the property name, matching the host fallback. -/
def spSelectName (nameId : Nat) (args : List (List Nat)) : List Nat ⊕ Nat :=
  match args.head? with
  | none => .inr nameId
  | some a =>
    match spShape a with
    | some shaped => .inl shaped
    | none => .inr nameId

structure SPSelection where
  nameId : Nat
  serialBytes : Option (List Nat)
  deriving Repr, DecidableEq

def spScan (children : List SPChild) : List SPSelection :=
  children.filterMap (fun c =>
    if !c.eligible then none
    else match spSelectName c.nameId c.snArgs with
      | .inl bytes => some ⟨c.nameId, some bytes⟩
      | .inr id => some ⟨id, none⟩)

end ParserProofs
