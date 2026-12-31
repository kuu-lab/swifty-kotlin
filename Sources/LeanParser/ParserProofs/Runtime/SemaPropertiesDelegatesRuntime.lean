import ParserProofs.GeneratedEnumCodes
import ParserProofs.Runtime.SemaObjectsVisibilityRuntime
import ParserProofs.Runtime.TokenInput
import ParserProofs.Runtime.TypeArgumentScans
import ParserProofs.SemaObjectsVisibility
import ParserProofs.SemaPropertiesDelegates
import Std.Data.HashSet.Basic

set_option warningAsError true


-- Original module: ParserProofs.Runtime.AccessorBackingField


namespace AccessorBackingField

inductive Shape where
  | leaf | read | write | compoundWrite | unary | binary | ternary
  | sequence | leadingSequence | leadingSequenceTrailing | sequenceTrailing
  | whenExpr | localFunction | lambda | nominalDeclaration | objectLiteral | doWhile
  deriving DecidableEq

def decodeShape (code : UInt8) : Shape :=
  match code &&& 0x7F with
  | 1 => .read
  | 2 => .write
  | 3 => .compoundWrite
  | 4 => .unary
  | 5 => .binary
  | 6 => .ternary
  | 7 => .sequence
  | 8 => .leadingSequence
  | 9 => .leadingSequenceTrailing
  | 10 => .sequenceTrailing
  | 11 => .whenExpr
  | 12 => .localFunction
  | 13 => .lambda
  | 14 => .nominalDeclaration
  | 15 => .objectLiteral
  | 16 => .doWhile
  | _ => .leaf

def needsBinding (shape : Shape) (sameName : Bool) : Bool :=
  match shape with
  | .read | .write | .compoundWrite => sameName
  | _ => false

inductive Slot where
  | root | first | second | third | sequence | branchCondition | branchGuard | branchBody
  deriving DecidableEq

inductive Children where
  | single (slot : Slot)
  | many (slot : Slot)
  | branches
  deriving DecidableEq

def childOrder : Shape → List Children
  | .leaf | .read | .nominalDeclaration | .objectLiteral => []
  | .write | .compoundWrite | .unary | .lambda => [.single .first]
  | .binary => [.single .first, .single .second]
  | .doWhile => [.single .second, .single .first]
  | .ternary => [.single .first, .single .second, .single .third]
  | .sequence | .localFunction => [.many .sequence]
  | .leadingSequence => [.single .first, .many .sequence]
  | .leadingSequenceTrailing => [.single .first, .many .sequence, .single .third]
  | .sequenceTrailing => [.many .sequence, .single .third]
  | .whenExpr => [.single .first, .branches, .single .third]

theorem bindingsRequireSameName (shape : Shape) : needsBinding shape false = false := by
  cases shape <;> rfl

theorem nestedDeclarationBoundaries :
    childOrder .nominalDeclaration = [] ∧ childOrder .objectLiteral = [] ∧
    childOrder .localFunction = [.many .sequence] ∧ childOrder .lambda = [.single .first] := by decide

theorem writesCheckBindingAndKeepValue :
    needsBinding .write true = true ∧ needsBinding .compoundWrite true = true ∧
    childOrder .write = [.single .first] ∧ childOrder .compoundWrite = [.single .first] := by decide

abbrev ReadChild := Slot → USize → USize → IO (Option UInt32)

private def appendMany (read : ReadChild) (slot : Slot) (branch : USize)
    (children : Array UInt32) : IO (Array UInt32) := do
  let mut children := children
  let mut index : USize := 0
  repeat
    let some child ← read slot branch index | break
    children := children.push child
    index := index + 1
  return children

private def appendBranches (read : ReadChild) (children : Array UInt32) : IO (Array UInt32) := do
  let mut children := children
  let mut index : USize := 0
  repeat
    let some body ← read .branchBody index 0 | break
    children ← appendMany read .branchCondition index children
    if let some guardID ← read .branchGuard index 0 then
      children := children.push guardID
    children := children.push body
    index := index + 1
  return children

private def readChildren (read : ReadChild) (shape : Shape) : IO (Array UInt32) := do
  let mut children := #[]
  for group in childOrder shape do
    match group with
    | .single slot =>
      if let some child ← read slot 0 0 then
        children := children.push child
    | .many slot => children ← appendMany read slot 0 children
    | .branches => children ← appendBranches read children
  return children

def scan (inspect : UInt32 → IO (Shape × Bool)) (binds : UInt32 → IO Bool)
    (read : ReadChild) : IO Bool := do
  let mut rootIndex : USize := 0
  let mut pending : List UInt32 := []
  let mut visited : Std.HashSet UInt32 := {}
  repeat
    if pending.isEmpty then
      let some root ← read .root 0 rootIndex | break
      rootIndex := rootIndex + 1
      pending := [root]
    let id :: rest := pending | break
    pending := rest
    if visited.contains id then continue
    visited := visited.insert id
    let (shape, sameName) ← inspect id
    if needsBinding shape sameName then
      if ← binds id then return true
    let children ← readChildren read shape
    pending := children.foldr List.cons rest
  return false

end AccessorBackingField

namespace ParserProofs.Runtime.AccessorBackingFieldFFI

open AccessorBackingField

@[extern "kswiftk_lean_accessor_inspect"]
opaque inspectRaw (context : USize) (id : UInt32) : IO UInt8

@[extern "kswiftk_lean_accessor_bind"]
opaque bindRaw (context : USize) (id : UInt32) : IO Bool

@[extern "kswiftk_lean_accessor_read"]
opaque readRaw (context : USize) (slot : UInt8) (branch index : USize) : IO UInt64

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.AccessorBackingFieldFFI.scanFrom ParserProofs.Runtime.AccessorBackingFieldFFI.inspectRaw ParserProofs.Runtime.AccessorBackingFieldFFI.bindRaw ParserProofs.Runtime.AccessorBackingFieldFFI.readRaw
@[export kswiftk_lean_scan_accessor_backing_field]
def scanFrom (context : USize) : IO UInt64 := do
  let found ← scan
    (fun id => do
      let code ← inspectRaw context id
      return (decodeShape code, code &&& 0x80 != 0))
    (bindRaw context)
    (fun slot branch index => do
      let raw ← readRaw context (UInt8.ofNat slot.ctorIdx) branch index
      return if raw > 0xFFFFFFFF then none else some raw.toUInt32)
  return if found then 1 else 0

end ParserProofs.Runtime.AccessorBackingFieldFFI

-- Original module: ParserProofs.Runtime.AccessorVisibility

/-
Record-shaped accessor visibility violation check for the generated scalar binding.
-/

namespace ParserProofs.Runtime.AccessorVisibility

open ParserProofs.DeclarationVisibility

structure Input where
  property : Option Visibility
  getter : Option Visibility
  setter : Option Visibility

structure Result where
  getterMismatch : Bool
  setterMismatch : Bool

-- @describe scalar ParserProofs.Runtime.AccessorVisibility.run
def run (input : Input) : Result :=
  ⟨getterMismatch input.property input.getter, setterMismatch input.property input.setter⟩

end ParserProofs.Runtime.AccessorVisibility

-- Original module: ParserProofs.Runtime.BarePropertyAccessors


set_option warningAsError true

namespace TypeArguments.FFI

private def allBareAccessorChildren (input : Input) (index : Nat) : Nat → Bool
  | 0 => true
  | count + 1 =>
    let kind := (input.get index).kind
    (kind == .accessorKeyword || kind == .semicolon) &&
      allBareAccessorChildren input (index + 1) count

def isBarePropertyAccessor (input : Input) : Bool :=
  allBareAccessorChildren input 0 input.count

private theorem allBareAccessorChildrenIff :
    allBareAccessorChildren input index count = true ↔
      ∀ child, index ≤ child → child < index + count →
        (input.get child).kind = .accessorKeyword ∨ (input.get child).kind = .semicolon := by
  induction count generalizing index with
  | zero =>
    simp only [allBareAccessorChildren, Nat.add_zero, true_iff]
    intro child lower upper
    omega
  | succ count ih =>
    simp only [allBareAccessorChildren, Bool.and_eq_true, Bool.or_eq_true, beq_iff_eq, ih]
    constructor
    · rintro ⟨first, rest⟩ child lower upper
      by_cases same : child = index
      · simpa [same] using first
      · exact rest child (by omega) (by omega)
    · intro all
      exact ⟨all index (by omega) (by omega), fun child lower upper =>
        all child (by omega) (by omega)⟩

theorem isBarePropertyAccessorIff :
    isBarePropertyAccessor input = true ↔
      ∀ child, child < input.count →
        (input.get child).kind = .accessorKeyword ∨ (input.get child).kind = .semicolon := by
  simp [isBarePropertyAccessor, allBareAccessorChildrenIff]

theorem barePropertyAccessorRejectsModifierAnnotationOrNode
    (inBounds : child < input.count)
    (disallowed : (input.get child).kind = .modifier ∨ (input.get child).kind = .at ∨
      (input.get child).kind = .nonToken) :
    isBarePropertyAccessor input = false := by
  cases result : isBarePropertyAccessor input
  · rfl
  · have accepted := (isBarePropertyAccessorIff.mp result) child inBounds
    rcases disallowed with kind | kind | kind <;> simp [kind] at accepted

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.DelegateSemicolons


set_option warningAsError true

namespace TypeArguments.FFI

def dropsDelegateSemicolon (kind : Kind) (depth : GroupDepth) : Bool :=
  kind == .semicolon && !depth.isNested

theorem dropsDelegateSemicolonIff :
    dropsDelegateSemicolon kind depth = true ↔ kind = .semicolon ∧ depth.isNested = false := by
  simp [dropsDelegateSemicolon]

theorem keepsDelegateSemicolonInGroup (depth : GroupDepth) (nested : depth.isNested = true) :
    dropsDelegateSemicolon .semicolon depth = false := by
  simp [dropsDelegateSemicolon, nested]

def delegateExpressionSpanEnd (input : Input) (index : Nat) (depth : GroupDepth) : Nat → Nat
  | 0 => index
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsDelegateSemicolon kind depth then index
    else delegateExpressionSpanEnd input (index + 1) (depth.step kind) fuel

def retainedDelegateIndices (input : Input) (index : Nat) (depth : GroupDepth) : Nat → List Nat
  | 0 => []
  | fuel + 1 =>
    let kind := (input.get index).kind
    if dropsDelegateSemicolon kind depth then retainedDelegateIndices input (index + 1) {} fuel
    else index :: retainedDelegateIndices input (index + 1) (depth.step kind) fuel

theorem retainedDelegateIndicesInOrder :
    (retainedDelegateIndices input index depth fuel).Sublist (List.range' index fuel) := by
  induction fuel generalizing index depth with
  | zero => exact .slnil
  | succ fuel ih =>
    rw [List.range'_succ, retainedDelegateIndices]
    split
    · exact .cons _ ih
    · exact .cons_cons _ ih

theorem delegateSpanEndAtOrAfterStart : index ≤ delegateExpressionSpanEnd input index depth fuel := by
  induction fuel generalizing index depth with
  | zero => exact Nat.le_refl _
  | succ fuel ih =>
    rw [delegateExpressionSpanEnd]
    split
    · exact Nat.le_refl _
    · exact Nat.le_trans (Nat.le_succ _) ih

theorem delegateExpressionSpanReplaysFilter :
    let stop := delegateExpressionSpanEnd input index depth fuel
    retainedDelegateIndices input index depth fuel =
      List.range' index (stop - index) ++
        retainedDelegateIndices input (stop + 1) {} (fuel - (stop - index + 1)) := by
  induction fuel generalizing index depth with
  | zero => simp [delegateExpressionSpanEnd, retainedDelegateIndices]
  | succ fuel ih =>
    simp only [delegateExpressionSpanEnd, retainedDelegateIndices]
    split
    · simp
    · let kind := (input.get index).kind
      let stop := delegateExpressionSpanEnd input (index + 1) (depth.step kind) fuel
      change index :: retainedDelegateIndices input (index + 1) (depth.step kind) fuel =
        List.range' index (stop - index) ++
          retainedDelegateIndices input (stop + 1) {} (fuel + 1 - (stop - index + 1))
      have after : index + 1 ≤ stop := delegateSpanEndAtOrAfterStart
      have span : stop - index = stop - (index + 1) + 1 := by omega
      rw [span, List.range'_succ, List.cons_append]
      have remaining : fuel + 1 - (stop - (index + 1) + 1 + 1) =
          fuel - (stop - (index + 1) + 1) := by omega
      rw [remaining]
      exact congrArg (List.cons index) (ih (index := index + 1) (depth := depth.step kind))

/-- Scans one delegate-expression span starting at `start` and returns `endIndex + 1`.
    Zero is reserved for invalid inputs so the Swift side can fall back. -/
-- @describe borrowedTokenScan TypeArguments.FFI.delegateSemicolonSpanFFI
@[export kswiftk_lean_delegate_semicolon_span]
def delegateSemicolonSpanFFI (context count start : USize) : IO UInt64 := do
  if start > count then return 0
  let input := callbackInput context count
  let endIndex := delegateExpressionSpanEnd input start.toNat {} (count.toNat - start.toNat)
  return endIndex.toUInt64 + 1

end TypeArguments.FFI

-- Original module: ParserProofs.Runtime.InheritedPropertyVisibilityFFI


namespace ParserProofs.Runtime.InheritedPropertyVisibilityFFI

open DeclarationVisibility InheritedPropertyVisibility
open ParserProofs.GeneratedEnumCodes

@[extern "kswiftk_lean_inherited_property_read_fact"]
opaque readFact (context : USize) (node : UInt32) (field : UInt8) : IO UInt64

@[extern "kswiftk_lean_inherited_property_read_ids"]
opaque readIDs (context : USize) (node : UInt32) (children : Bool) : IO (Array UInt32)

private def absent : UInt64 := 18446744073709551615

private def readMember (context : USize) (node : UInt32) : IO Member := do
  let packed ← readFact context node 0
  let name := (packed >>> 32).toUInt32
  -- A zero tag is missing, one is a non-property, and the remaining tags encode visibility.
  let tag := (packed.toUInt8).toNat
  if tag == 0 then return .missing
  if tag == 1 then return .other
  if tag == swiftVisibilityPublic + 2 then return .property ⟨name, .publicScope⟩
  if tag == swiftVisibilityPrivate + 2 then return .property ⟨name, .privateScope⟩
  if tag == swiftVisibilityInternal + 2 then return .property ⟨name, .internalScope⟩
  if tag == swiftVisibilityProtected + 2 then return .property ⟨name, .protectedScope⟩
  return .other

private def readSourceProperty (context : USize) (node : UInt32) : IO (Option SourceProperty) := do
  let packed ← readFact context node 2
  if packed == absent then return none
  let flags := packed.toUInt32
  return some {
    name := (packed >>> 32).toUInt32
    modifiers := DeclarationVisibilityPlan.decodeModifiers flags.toUInt8
    isOverride := (flags &&& 0x04000000) != 0
  }

-- @describe borrowedMultiQueryScan ParserProofs.Runtime.InheritedPropertyVisibilityFFI.compute ParserProofs.Runtime.InheritedPropertyVisibilityFFI.readFact ParserProofs.Runtime.InheritedPropertyVisibilityFFI.readIDs
@[export kswiftk_lean_inherited_property_compute]
def compute (context : USize) (property : UInt32) : IO UInt64 := do
  let graph : Graph IO := {
    parents := fun node => Array.toList <$> readIDs context node false
    children := fun node => Array.toList <$> readIDs context node true
    member := readMember context
    owner := fun node => do
      let owner ← readFact context node 1
      return if owner == absent then none else some owner.toUInt32
    sourceProperty := readSourceProperty context
  }
  let answer ← inheritedVisibility graph property
  return (answer.map DeclarationVisibilityPlan.encode |>.getD 0).toUInt64

end ParserProofs.Runtime.InheritedPropertyVisibilityFFI

-- Original module: ParserProofs.Runtime.IndexedAccessControl

/-
Record-shaped indexed-access control step for the generated scalar binding.
-/

namespace ParserProofs.Runtime.IndexedAccessControl

open ParserProofs.IndexedAccessControl

structure Input where
  stage : UInt8
  atClose : UInt8
  atComma : UInt8
  parseSucceeded : UInt8
  hasIndices : UInt8

structure Result where
  packed : UInt64

def stageFromCode : Nat → Option Stage
  | 0 => some .start | 1 => some .afterExpression | 2 => some .afterComma
  | 3 => some .finish | 4 => some .done | _ => none

def stageCode : Stage → Nat
  | .start => 0 | .afterExpression => 1 | .afterComma => 2 | .finish => 3 | .done => 4

def actionCode : Action → Nat
  | .invalid => 0 | .parseExpression => 1 | .consumeComma => 2 | .finish => 3 | .accept => 4 | .reject => 5

-- @describe word ParserProofs.Runtime.IndexedAccessControl.run
def run (input : Input) : Result :=
  match stageFromCode input.stage.toNat with
  | none => ⟨18446744073709551615⟩
  | some stage =>
    let facts : Facts := { atClose := input.atClose != 0, atComma := input.atComma != 0, parseSucceeded := input.parseSucceeded != 0, hasIndices := input.hasIndices != 0 }
    let result := step stage facts
    ⟨UInt64.ofNat (actionCode result.1 + stageCode result.2 * 256)⟩

end ParserProofs.Runtime.IndexedAccessControl

-- Original module: ParserProofs.Runtime.LateinitIsInitializedFFI


namespace ParserProofs.Runtime.LateinitIsInitializedFFI

open ParserProofs.LateinitIsInitialized

@[extern "kswiftk_lean_lateinit_is_initialized_query"]
opaque readFact (context : USize) (kind : UInt8) (id : UInt64) : IO UInt64

def queryCode : Query → UInt8
  | .valueIsKProperty0 => 0
  | .isUnbound => 1
  | .propertyFlags => 2
  | .owner => 3
  | .declaringFile => 4
  | .parent => 5

-- @describe borrowedQueryScan ParserProofs.Runtime.LateinitIsInitializedFFI.compute ParserProofs.Runtime.LateinitIsInitializedFFI.readFact
@[export kswiftk_lean_lateinit_is_initialized_compute]
def compute (context : USize) (literal : UInt8) (file scope : UInt64)
    (count : USize) : IO UInt8 := do
  match ← decide (literal != 0) file scope count.toNat
      (fun kind id => readFact context (queryCode kind) id) with
  | .deferToMemberLookup => return 0
  | .accept => return 1
  | .requiresPropertyLiteral => return 2
  | .requiresLateinitProperty => return 3
  | .inaccessibleBackingField => return 4

end ParserProofs.Runtime.LateinitIsInitializedFFI

-- Original module: ParserProofs.Runtime.PropertyDelegateThisRef

/-
Record-shaped property-delegate receiver selection for the generated word binding.
-/

namespace ParserProofs.Runtime.PropertyDelegateThisRef

open ParserProofs.PropertyDelegateThisRef

structure SelectionInput where
  receiverSubtypes : Array UInt64
  operation : UInt8
  propertyIsLocal : Bool
  hasExtensionReceiver : Bool
  ownerKind : UInt8
  hasImplicitReceiver : Bool

structure SelectionResult where
  route : UInt8
  receiverIndexPlusOne : UInt64
  valid : UInt8

private def decodeOperation (tag : UInt8) : Option Operation :=
  match tag.toNat with
  | 0 => some .accessor
  | 1 => some .provideDelegate
  | _ => none

private def decodeOwnerKind (tag : UInt8) : Option OwnerKind :=
  match tag.toNat with
  | 0 => some .none
  | 1 => some .class_
  | 2 => some .interface
  | 3 => some .object
  | 4 => some .enumClass
  | 5 => some .other
  | _ => none

private def routeCode : Route → UInt8
  | .nullableAny => 0
  | .extensionReceiver => 1
  | .implicitReceiver => 2
  | .ownerTypeEmptyArgs => 3
  | .ownerTypeTypeParameterArgs => 4
  | .dispatchReceiver => 5

private def indexPlusOne : Option Nat → UInt64
  | some index => UInt64.ofNat (index + 1)
  | none => 0

-- @describe word ParserProofs.Runtime.PropertyDelegateThisRef.run
def run (input : SelectionInput) : SelectionResult :=
  match decodeOperation input.operation, decodeOwnerKind input.ownerKind with
  | some operation, some owner =>
      let receiverSubtypes := input.receiverSubtypes.toList.map (· != 0)
      let plan := selectPlan operation input.propertyIsLocal input.hasExtensionReceiver
        input.hasImplicitReceiver owner receiverSubtypes
      ⟨routeCode plan.route, indexPlusOne plan.receiverIndex, 1⟩
  | _, _ => ⟨0, 0, 0⟩

end ParserProofs.Runtime.PropertyDelegateThisRef

-- Original module: ParserProofs.Runtime.SyntheticCompanionInitialization


namespace ParserProofs.Runtime.SyntheticCompanionInitialization

open ParserProofs.SyntheticCompanionInitialization

structure ScanInput where
  words : Array UInt64

structure ScanResult where
  valid : UInt8
  plan : Array UInt64

private def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words.getD index 0

private def boolWord (word : UInt64) : Option Bool :=
  if word == 0 then some false
  else if word == 1 then some true
  else none

private def ownerKindOf (word : UInt64) : Option OwnerKind :=
  match word with
  | 0 => some .ineligible
  | 1 => some .classNominal
  | 2 => some .interface
  | 3 => some .enumClass
  | _ => none

private def natListFrom (words : Array UInt64) (start count : Nat) : List Nat :=
  (List.range count).map fun index => (wordAt words (start + index)).toNat

private def decodeRows (words : Array UInt64) (cursor : Nat) :
    Nat → Option (List Candidate × Nat)
  | 0 => some ([], cursor)
  | remaining + 1 => do
    guard (cursor + 8 ≤ words.size)
    let symbolWord := wordAt words cursor
    guard (symbolWord ≤ 0x7fffffff)
    let isObject ← boolWord (wordAt words (cursor + 1))
    let isSynthetic ← boolWord (wordAt words (cursor + 2))
    let isExpect ← boolWord (wordAt words (cursor + 3))
    let isExternal ← boolWord (wordAt words (cursor + 4))
    let ownerKind ← ownerKindOf (wordAt words (cursor + 5))
    let ownerCompanionMatches ← boolWord (wordAt words (cursor + 6))
    let keyCount := (wordAt words (cursor + 7)).toNat
    let keyStart := cursor + 8
    let next := keyStart + keyCount
    guard (next ≤ words.size)
    let key := natListFrom words keyStart keyCount
    guard (key.all (· ≤ 0x10ffff))
    let (rest, finalCursor) ← decodeRows words next remaining
    return (⟨symbolWord.toNat, isObject, isSynthetic, isExpect, isExternal,
      ownerKind, ownerCompanionMatches, key⟩ :: rest, finalCursor)

private def decode (words : Array UInt64) : Option (List Candidate × List Nat × List Nat) := do
  guard (1 ≤ words.size)
  let referenceCount := (wordAt words 0).toNat
  let (references, setCursor) ← decodeRows words 1 referenceCount
  guard (setCursor < words.size)
  let globalCount := (wordAt words setCursor).toNat
  let globalsStart := setCursor + 1
  let nominalCountIndex := globalsStart + globalCount
  guard (nominalCountIndex < words.size)
  let nominalCount := (wordAt words nominalCountIndex).toNat
  let nominalsStart := nominalCountIndex + 1
  let finalCursor := nominalsStart + nominalCount
  guard (finalCursor == words.size)
  return (references, natListFrom words globalsStart globalCount,
    natListFrom words nominalsStart nominalCount)

/-- Input layout: reference row count, then rows of
    `symbol object synthetic expect external ownerKind ownerMatch keyCount keyScalars`,
    followed by existing-global count and IDs and existing-nominal count and IDs.
    Output plan entries are `(symbol, emitNominal)` pairs in generation order. -/
-- @describe word ParserProofs.Runtime.SyntheticCompanionInitialization.run
def run (input : ScanInput) : ScanResult :=
  match decode input.words with
  | none => ⟨0, #[]⟩
  | some (references, existingGlobals, existingNominals) =>
    ⟨1, (encodePlan (synthesisPlan references existingGlobals existingNominals)).toArray⟩

end ParserProofs.Runtime.SyntheticCompanionInitialization
