import Init.Data.List.Sort.Lemmas
import ParserProofs.ObjectAccessorScan
import Std.Data.HashSet
import Std.Data.HashSet.Lemmas

set_option warningAsError true


-- Original module: ParserProofs.ObjectLiteralMemberRanges


/-!
KUU-4786: object-literal member range merging.

Token words reuse `ObjectAccessorScan` classes and add:
15 `by`, 16 `;`, 17 `context`, 18 `@`, 19 `.`, 20 identifier-like,
21 reserved. Bit 512 marks declaration modifiers; bit 256 remains the host-encoded line-end
continuation fact used by the existing accessor scan.

Input ranges are the already split statement ranges. Lean decides which ranges
merge for accessor/block continuations and dangling multiline `context` clauses.
-/
namespace ParserProofs

def omClass (w : Nat) : Nat := w % 256
def omGet (w : Nat) : Bool := omClass w == 1
def omSet (w : Nat) : Bool := omClass w == 2
def omAssign (w : Nat) : Bool := omClass w == 7
def omLBrace (w : Nat) : Bool := omClass w == 8
def omBy (w : Nat) : Bool := omClass w == 15
def omSemicolon (w : Nat) : Bool := omClass w == 16
def omContext (w : Nat) : Bool := omClass w == 17
def omAt (w : Nat) : Bool := omClass w == 18
def omDot (w : Nat) : Bool := omClass w == 19
def omIdentifierLike (w : Nat) : Bool := omClass w == 20
def omModifier (w : Nat) : Bool := (w / 512) % 2 == 1
def omLParen (w : Nat) : Bool := omClass w == 5
def omRParen (w : Nat) : Bool := omClass w == 6

structure OMRange where
  startIndex : Nat
  endIndex : Nat
deriving Repr, DecidableEq

def omGroup (tokens : List Nat) (range : OMRange) : List Nat :=
  (tokens.drop range.startIndex).take (range.endIndex - range.startIndex)

def omRangeStartsWithAccessor (group : List Nat) : Bool :=
  match group with
  | w :: _ => omGet w || omSet w
  | [] => false

def omRangeStartsWithBlock (group : List Nat) : Bool :=
  match group with
  | w :: _ => omLBrace w
  | [] => false

/-- Find a top-level `by`; a top-level `=` first means the property has an
    initializer rather than a delegate. Depth is bracket/brace/paren only. -/
def omHasTopLevelDelegate : List Nat → OADepth → Bool
  | [], _ => false
  | w :: rest, depth =>
    if omAssign w && depth.isTop then false
    else if omBy w && depth.isTop then true
    else omHasTopLevelDelegate rest (depth.track (omClass w))

/-- Offset of the `)` matching the opening paren immediately before `rest`.
    The offset is relative to the first token after that opening paren. -/
def omParenCloseOffset : Nat → List Nat → Option Nat
  | _, [] => none
  | depth, w :: rest =>
    if omLParen w then
      (omParenCloseOffset (depth + 1) rest).map (· + 1)
    else if omRParen w then
      if depth == 1 then some 0 else (omParenCloseOffset (depth - 1) rest).map (· + 1)
    else
      (omParenCloseOffset depth rest).map (· + 1)

/-- Whether a member prefix ends just after an accessor parameter list or has
    a top-level delegate marker, so a following `{...}` range is its body. -/
def omNeedsBraceContinuation (group : List Nat) : Bool :=
  let combined := group.filter (fun w => !omSemicolon w)
  if combined.isEmpty then false
  else if omHasTopLevelDelegate combined ⟨0, 0, 0⟩ then true
  else
    let accessor := oaScan combined 1 true
    if accessor == 0 then false
    else
      let accessorIndex := accessor - 1
      let afterOpen := combined.drop (accessorIndex + 2)
      match omParenCloseOffset 1 afterOpen with
      | none => false
      | some offset => accessorIndex + 2 + offset == combined.length - 1

/-- Skip a parenthesized group whose opening token is the head of the input. -/
def omSkipParenGroup : List Nat → Nat → Option (List Nat)
  | [], _ => none
  | w :: rest, depth =>
    if omLParen w then omSkipParenGroup rest (depth + 1)
    else if omRParen w then
      if depth <= 1 then some rest else omSkipParenGroup rest (depth - 1)
    else if depth == 0 then some rest
    else omSkipParenGroup rest depth

/-- Skip the simple annotation shape used by the object-member context scan:
    `@` followed by identifier-like/dot path and an optional argument group. -/
def omSkipAnnotation : List Nat → Option (List Nat)
  | [] => none
  | _ :: rest =>
    let rec path : List Nat → List Nat
      | w :: tail =>
        if omIdentifierLike w || omDot w then path tail else w :: tail
      | [] => []
    let afterPath := path rest
    match afterPath with
    | w :: _tail =>
      if omLParen w then some ((omSkipParenGroup afterPath 0).getD []) else some afterPath
    | [] => some []

/-- Whether a range consists only of annotations/modifiers and at least one
    complete `context(...)` clause. -/
def omIsDanglingContextClause (group : List Nat) : Bool :=
  let rec go : List Nat → Bool → Nat → Bool
    | [], saw, _ => saw
    | _, _, 0 => false
    | w :: rest, saw, fuel + 1 =>
      if omAt w then
        match omSkipAnnotation (w :: rest) with
        | none => false
        | some tail => go tail saw fuel
      else if omContext w then
        match rest with
        | openParen :: afterOpen =>
          if !omLParen openParen then false
          else
            match omSkipParenGroup (openParen :: afterOpen) 0 with
            | none => false
            | some tail => go tail true fuel
        | [] => false
      else if omModifier w then go rest saw fuel
      else false
  go group false (group.length + 1)

def omMergeBraceStep (tokens : List Nat) (range : OMRange) (accRev : List OMRange) : List OMRange :=
  match accRev with
  | last :: tail =>
    let group := omGroup tokens range
    let lastGroup := omGroup tokens last
    if omRangeStartsWithAccessor group ||
       (omRangeStartsWithBlock group && omNeedsBraceContinuation lastGroup) then
      { last with endIndex := range.endIndex } :: tail
    else range :: last :: tail
  | [] => [range]

def omMergeBraceRanges (tokens : List Nat) : List OMRange → List OMRange
  | [] => []
  | range :: rest =>
    (rest.foldl (fun acc r => omMergeBraceStep tokens r acc) [range]).reverse

def omMergeContextStep (range : OMRange) (state : List OMRange × Option Nat) (isContext : Bool) :
    List OMRange × Option Nat :=
  let (accRev, pending) := state
  if isContext then
    (accRev, some (pending.getD range.startIndex))
  else
    ({ startIndex := pending.getD range.startIndex, endIndex := range.endIndex } :: accRev, none)

def omMergeContextRanges (tokens : List Nat) (ranges : List OMRange) : List OMRange :=
  let step := fun state range =>
    omMergeContextStep range state (omIsDanglingContextClause (omGroup tokens range))
  let (accRev, pending) := ranges.foldl step ([], none)
  let completed := accRev.reverse
  match pending, ranges.getLast? with
  | some start, some last => completed ++ [{ startIndex := start, endIndex := last.endIndex }]
  | _, _ => completed

def omObjectLiteralMemberRanges (tokens : List Nat) (baseRanges : List OMRange) : List OMRange :=
  let validRanges := baseRanges.filter (fun range => range.startIndex < range.endIndex)
  omMergeContextRanges tokens (omMergeBraceRanges tokens validRanges)

theorem om_empty_ranges : omObjectLiteralMemberRanges [] [] = [] := by
  decide

theorem om_block_continuation_merges_accessible_header :
    omObjectLiteralMemberRanges [20, 1, 5, 6, 8]
      [{ startIndex := 0, endIndex := 4 }, { startIndex := 4, endIndex := 5 }] =
      [{ startIndex := 0, endIndex := 5 }] := by
  decide

theorem om_context_clause_glues_to_following_member :
    omObjectLiteralMemberRanges [17, 5, 20, 6, 21, 20]
      [{ startIndex := 0, endIndex := 4 }, { startIndex := 4, endIndex := 6 }] =
      [{ startIndex := 0, endIndex := 6 }] := by
  decide

theorem om_independent_members_do_not_merge :
    omObjectLiteralMemberRanges [20, 20]
      [{ startIndex := 0, endIndex := 1 }, { startIndex := 1, endIndex := 2 }] =
      [{ startIndex := 0, endIndex := 1 }, { startIndex := 1, endIndex := 2 }] := by
  decide

end ParserProofs

-- Original module: ParserProofs.ObjectLiteralOperatorInheritance


set_option warningAsError true

namespace ParserProofs.ObjectLiteralOperatorInheritance

structure CandidateHeader where
  name : UInt32
  isFunction : Bool
  isOperator : Bool

def CandidateHeader.matches (candidate : CandidateHeader) (name : UInt32) : Bool :=
  candidate.name == name && candidate.isFunction && candidate.isOperator

theorem matches_iff (candidate : CandidateHeader) (name : UInt32) :
    candidate.matches name = true ↔
      candidate.name = name ∧ candidate.isFunction = true ∧ candidate.isOperator = true := by
  simp [CandidateHeader.matches, and_assoc]

private def matchingMember
    (headerAt : UInt64 → IO (Option CandidateHeader))
    (arityAt ownerAt : UInt64 → IO UInt64)
    (owner name : UInt32) (arity index : UInt64) : IO Bool := do
  let some header ← headerAt index | return false
  if header.matches name then
    if (← arityAt index) == arity then
      if (← ownerAt index) == owner.toUInt64 then return true
  -- The host's candidate array always reports none at its first missing index.
  -- Stop rather than wrap the machine index if a callback violates that contract.
  if nextInRange : index < 0xffffffffffffffff then
    matchingMember headerAt arityAt ownerAt owner name arity (index + 1)
  else return false
termination_by UInt64.size - index.toNat
decreasing_by
  have indexLt : index.toNat < 0xffffffffffffffff :=
    UInt64.lt_iff_toNat_lt.mp nextInRange
  have nextWithin : index.toNat + 1 < 2 ^ 64 := by omega
  simp only [UInt64.toNat_add]
  change 2 ^ 64 - ((index.toNat + 1) % 2 ^ 64) < 2 ^ 64 - index.toNat
  rw [Nat.mod_eq_of_lt nextWithin]
  omega

-- A traversal can visit each UInt32 owner at most once.
private theorem ownerSetSizeLe (owners : Std.HashSet UInt32) : owners.size ≤ UInt32.size := by
  have distinct : owners.toList.Nodup := by
    simpa [List.Nodup] using (Std.HashSet.distinct_toList (m := owners))
  have represented : owners.toList ⊆ (List.range UInt32.size).map UInt32.ofNat := by
    intro x _
    exact List.mem_map.mpr ⟨x.toNat, List.mem_range.mpr x.toNat_lt_size, UInt32.ofNat_toNat (x := x)⟩
  simpa using distinct.length_le_of_subset represented

private def walk
    (parents : Array UInt32 → UInt32 → IO (Array UInt32))
    (memberHeader : UInt32 → UInt32 → UInt64 → IO (Option CandidateHeader))
    (memberArity memberOwner : UInt32 → UInt32 → UInt64 → IO UInt64)
    (name : UInt32) (arity : UInt64)
    (stack : Array UInt32) (visited : Std.HashSet UInt32) : IO Bool := do
  if _positive : 0 < stack.size then
    let current := stack[stack.size - 1]'(by omega)
    let rest := stack.pop
    if _alreadyVisited : visited.contains current then
      return ← walk parents memberHeader memberArity memberOwner name arity rest visited
    if ← matchingMember
      (memberHeader current name) (memberArity current name) (memberOwner current name)
      current name arity 0
    then return true
    let pending ← parents rest current
    walk parents memberHeader memberArity memberOwner name arity pending (visited.insert current)
  else return false
termination_by (UInt32.size - visited.size, stack.size)
decreasing_by
  · apply Prod.Lex.right
    simp only [Array.size_pop]
    omega
  · apply Prod.Lex.left
    have newOwner : current ∉ visited := by simpa using _alreadyVisited
    have insertedSize : (visited.insert current).size = visited.size + 1 := by
      simp [Std.HashSet.size_insert, newOwner]
    have within := ownerSetSizeLe (visited.insert current)
    rw [insertedSize] at within ⊢
    omega

def inheritsOperator
    (parents : Array UInt32 → UInt32 → IO (Array UInt32))
    (memberHeader : UInt32 → UInt32 → UInt64 → IO (Option CandidateHeader))
    (memberArity memberOwner : UInt32 → UInt32 → UInt64 → IO UInt64)
    (owner name : UInt32) (arity : UInt64) : IO Bool := do
  let stack ← parents #[] owner
  walk parents memberHeader memberArity memberOwner name arity stack {}

end ParserProofs.ObjectLiteralOperatorInheritance

-- Original module: ParserProofs.ObjectLiteralOuterReceivers


namespace ParserProofs.ObjectLiteralOuterReceivers

structure SymbolFacts where
  isClass : Bool
  isInner : Bool
  isProperty : Bool
  isMutable : Bool

structure ReadGraph (m : Type → Type) where
  facts : UInt32 → m SymbolFacts
  parent : UInt32 → m (Option UInt32)
  supertypes : UInt32 → m (List UInt32)
  registeredChildren : UInt32 → m (List UInt32)

inductive CaptureKind where
  | outerClass
  | immutableProperty
  | mutableProperty

private def outerParent [Monad m] (graph : ReadGraph m) (child : UInt32) : m (Option UInt32) := do
  if !(← graph.facts child).isInner then
    return none
  let some parent ← graph.parent child | return none
  return if (← graph.facts parent).isClass then some parent else none

@[specialize] private def outerChain [Monad m] (graph : ReadGraph m)
    (emit : CaptureKind → UInt32 → m Unit) (enclosing : UInt32) : m (List UInt32) := do
  let mut current := enclosing
  let mut visited : Std.HashSet UInt32 := ({} : Std.HashSet UInt32).insert enclosing
  let mut roots := []
  -- Keep long lexical chains off the compiler worker's call stack.
  for _ in [:UInt32.size] do
    let some parent ← outerParent graph current | break
    if visited.contains parent then
      break
    emit .outerClass parent
    current := parent
    visited := visited.insert parent
    roots := parent :: roots
  return roots

@[specialize] private def reachableOwners [Monad m] (graph : ReadGraph m) (fuel : Nat)
    (pending : List UInt32) (visited : Std.HashSet UInt32) (owners : List UInt32) :
    m (List UInt32) := do
  match fuel, pending with
  | 0, _ | _, [] => pure owners
  | remaining + 1, owner :: rest =>
    if visited.contains owner then
      reachableOwners graph (remaining + 1) rest visited owners
    else
      let supers ← graph.supertypes owner
      reachableOwners graph remaining (supers.reverseAux rest) (visited.insert owner) (owner :: owners)
termination_by (fuel, pending.length)
decreasing_by
  · apply Prod.Lex.right
    simp
  · exact Prod.Lex.left _ _ (by omega)

def propertyCapture (facts : SymbolFacts) : Option CaptureKind :=
  if facts.isProperty then
    some (if facts.isMutable then .mutableProperty else .immutableProperty)
  else
    none

theorem mutablePropertyCapture (facts : SymbolFacts) :
    propertyCapture facts = some .mutableProperty ↔
      facts.isProperty = true ∧ facts.isMutable = true := by
  cases facts
  simp [propertyCapture]

theorem immutablePropertyCapture (facts : SymbolFacts) :
    propertyCapture facts = some .immutableProperty ↔
      facts.isProperty = true ∧ facts.isMutable = false := by
  cases facts
  simp [propertyCapture]

@[specialize] def plan [Monad m] (graph : ReadGraph m) (emit : CaptureKind → UInt32 → m Unit)
    (enclosing implicit : Option UInt32) : m Unit := do
  let roots ← match enclosing with
    | some owner => do
      let outerOwners ← outerChain graph emit owner
      pure (owner :: outerOwners)
    | none => pure implicit.toList
  let owners ← reachableOwners graph (UInt32.size + 1) roots {} []
  for owner in owners do
    if (← graph.facts owner).isClass then
      for child in ← graph.registeredChildren owner do
        if let some kind := propertyCapture (← graph.facts child) then
          emit kind child

end ParserProofs.ObjectLiteralOuterReceivers

-- Original module: ParserProofs.DeclarationVisibility

set_option warningAsError true

namespace ParserProofs.DeclarationVisibility

inductive Visibility where
  | publicScope | privateScope | internalScope | protectedScope
  deriving BEq, DecidableEq, Repr

structure Modifiers where
  hasPublic : Bool := false
  hasPrivate : Bool := false
  hasInternal : Bool := false
  hasProtected : Bool := false

def Modifiers.inDiagnosticOrder (modifiers : Modifiers) : List Visibility :=
  [(.privateScope, modifiers.hasPrivate), (.publicScope, modifiers.hasPublic),
    (.internalScope, modifiers.hasInternal), (.protectedScope, modifiers.hasProtected)].filterMap
    fun (visibility, present) => if present then some visibility else none

def declaredVisibility (modifiers : Modifiers) : Visibility :=
  if modifiers.hasPrivate then .privateScope
  else if modifiers.hasInternal then .internalScope
  else if modifiers.hasProtected then .protectedScope
  else .publicScope

def conflicts (modifiers : Modifiers) : List (Visibility × Visibility) :=
  match modifiers.inDiagnosticOrder with
  | first :: second :: rest =>
    -- The first matching pair supplies the diagnostic partner for each modifier.
    (first, second) :: (second, first) :: rest.map (fun visibility => (visibility, first))
  | _ => []

theorem conflicts_report_each_modifier_once (modifiers : Modifiers) :
    let names := (conflicts modifiers).map Prod.fst
    names = (if 2 ≤ modifiers.inDiagnosticOrder.length then modifiers.inDiagnosticOrder else []) ∧
      names.Nodup := by
  cases modifiers with
  | mk pub priv intr prot => cases pub <;> cases priv <;> cases intr <;> cases prot <;> decide

theorem conflict_partners_are_distinct_and_present (modifiers : Modifiers) :
    (conflicts modifiers).all (fun (name, partner) =>
      name != partner && modifiers.inDiagnosticOrder.contains partner) = true := by
  cases modifiers with
  | mk pub priv intr prot => cases pub <;> cases priv <;> cases intr <;> cases prot <;> decide

theorem implicit_visibility_is_public : declaredVisibility {} = .publicScope := rfl

def notMorePermissive (accessor property : Visibility) : Bool :=
  accessor == property || accessor == .privateScope || property == .publicScope

theorem not_more_permissive_refl (visibility : Visibility) :
    notMorePermissive visibility visibility = true := by
  cases visibility <;> decide

theorem not_more_permissive_antisymm (a b : Visibility) :
    notMorePermissive a b = true → notMorePermissive b a = true → a = b := by
  cases a <;> cases b <;> decide

theorem not_more_permissive_trans (a b c : Visibility) :
    notMorePermissive a b = true → notMorePermissive b c = true → notMorePermissive a c = true := by
  cases a <;> cases b <;> cases c <;> decide

theorem internal_and_protected_are_incomparable :
    notMorePermissive .internalScope .protectedScope = false ∧
      notMorePermissive .protectedScope .internalScope = false := by decide

def getterMismatch (property getter : Option Visibility) : Bool :=
  match getter, property with
  | none, _ => false
  | some getter, some property => getter != property
  | some getter, none => getter == .privateScope

def setterMismatch (property setter : Option Visibility) : Bool :=
  match setter, property with
  | some setter, some property => !notMorePermissive setter property
  | _, _ => false

theorem implicit_accessors_are_valid (property : Option Visibility) :
    getterMismatch property none = false ∧ setterMismatch property none = false := by
  cases property <;> simp [getterMismatch, setterMismatch]

theorem explicit_getter_requires_equal_visibility (property getter : Visibility) :
    getterMismatch (some property) (some getter) = false ↔ getter = property := by
  cases property <;> cases getter <;> decide

theorem explicit_setter_cannot_widen_visibility (property setter : Visibility) :
    setterMismatch (some property) (some setter) = false ↔ notMorePermissive setter property = true := by
  cases property <;> cases setter <;> decide

theorem unresolved_override_keeps_legacy_checks (accessor : Visibility) :
    (getterMismatch none (some accessor) = true ↔ accessor = .privateScope) ∧
      setterMismatch none (some accessor) = false := by
  cases accessor <;> decide

end ParserProofs.DeclarationVisibility

-- Original module: ParserProofs.EntryPointArgumentShape

set_option warningAsError true

namespace ParserProofs.EntryPointArgumentShape

structure Input where
  parameterCount : UInt64
  hasSignature : Bool
  hasReceiver : Bool
  hasContextReceivers : Bool
  hasTypeParameters : Bool
  isSuspend : Bool
  parameterIsKotlinArray : Bool
  arrayIsNonNull : Bool
  arrayArgumentCount : UInt64
  arrayProjection : UInt64
  arrayElementIsString : Bool
  deriving Repr, DecidableEq

def invariantProjection : UInt64 := 0
def outProjection : UInt64 := 1
def inProjection : UInt64 := 2
def starProjection : UInt64 := 3
def unavailableProjection : UInt64 := 4

inductive Mode where
  | noArguments
  | stringArray
  deriving Repr, DecidableEq

def resolve (input : Input) : Option Mode :=
  if input.parameterCount == 0 then some .noArguments
  else if input.parameterCount == 1
    && input.hasSignature
    && !input.hasReceiver
    && !input.hasContextReceivers
    && !input.hasTypeParameters
    && !input.isSuspend
    && input.parameterIsKotlinArray
    && input.arrayIsNonNull
    && input.arrayArgumentCount == 1
    && (input.arrayProjection == invariantProjection || input.arrayProjection == outProjection)
    && input.arrayElementIsString then some .stringArray
  else none

def validArrayInput : Input := {
  parameterCount := 1
  hasSignature := true
  hasReceiver := false
  hasContextReceivers := false
  hasTypeParameters := false
  isSuspend := false
  parameterIsKotlinArray := true
  arrayIsNonNull := true
  arrayArgumentCount := 1
  arrayProjection := invariantProjection
  arrayElementIsString := true
}

theorem no_arguments_do_not_require_signature :
    resolve { validArrayInput with parameterCount := 0, hasSignature := false } = some .noArguments := by
  decide

theorem invariant_string_array_is_accepted :
    resolve validArrayInput = some .stringArray := by
  decide

theorem out_projected_string_array_is_accepted :
    resolve { validArrayInput with arrayProjection := outProjection } = some .stringArray := by
  decide

theorem in_projected_string_array_is_rejected :
    resolve { validArrayInput with arrayProjection := inProjection } = none := by
  decide

theorem star_projected_string_array_is_rejected :
    resolve { validArrayInput with arrayProjection := starProjection } = none := by
  decide

theorem unavailable_projection_is_rejected :
    resolve { validArrayInput with arrayProjection := unavailableProjection } = none := by
  decide

theorem nullable_array_is_rejected :
    resolve { validArrayInput with arrayIsNonNull := false } = none := by
  decide

theorem nullable_string_element_is_rejected :
    resolve { validArrayInput with arrayElementIsString := false } = none := by
  decide

theorem non_array_parameter_is_rejected :
    resolve { validArrayInput with parameterIsKotlinArray := false } = none := by
  decide

theorem non_single_array_argument_is_rejected :
    resolve { validArrayInput with arrayArgumentCount := 2 } = none := by
  decide

theorem receiver_context_type_parameters_and_suspend_are_rejected :
    resolve { validArrayInput with hasReceiver := true } = none
    ∧ resolve { validArrayInput with hasContextReceivers := true } = none
    ∧ resolve { validArrayInput with hasTypeParameters := true } = none
    ∧ resolve { validArrayInput with isSuspend := true } = none := by
  decide

theorem missing_signature_and_wrong_parameter_count_are_rejected :
    resolve { validArrayInput with hasSignature := false } = none
    ∧ resolve { validArrayInput with parameterCount := 2 } = none := by
  decide

end ParserProofs.EntryPointArgumentShape

-- Original module: ParserProofs.EntryPointSelection

set_option warningAsError true

namespace ParserProofs.EntryPointSelection

structure Candidate where
  isScript : Bool
  hasBinding : Bool
  hasKirBody : Bool
  name : List UInt8
  fqName : List UInt8
  deriving Repr, DecidableEq

def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def uint16 (lo hi : UInt8) : Nat := lo.toNat + hi.toNat * 256

def parseCandidate (bytes : List UInt8) : Option (Candidate × List UInt8) :=
  match bytes with
  | flags :: nameLo :: nameHi :: rest =>
    let nameLength := uint16 nameLo nameHi
    let name := rest.take nameLength
    let afterName := rest.drop nameLength
    match afterName with
    | fqLo :: fqHi :: rest2 =>
      let fqLength := uint16 fqLo fqHi
      let fqName := rest2.take fqLength
      some ({
        isScript := flags.toNat % 2 == 1
        hasBinding := (flags.toNat / 2) % 2 == 1
        hasKirBody := (flags.toNat / 4) % 2 == 1
        name := name
        fqName := fqName
      }, rest2.drop fqLength)
    | _ => none
  | _ => none

def parseCandidates (bytes : List UInt8) : Nat → List Candidate
  | 0 => []
  | count + 1 =>
    match parseCandidate bytes with
    | some (candidate, rest) => candidate :: parseCandidates rest count
    | none => []

def eligible (candidate : Candidate) : Bool :=
  candidate.hasBinding && candidate.hasKirBody

def firstWhere (predicate : Candidate → Bool) : List Candidate → Nat → Option Nat
  | [], _ => none
  | candidate :: rest, index =>
    if predicate candidate then some index else firstWhere predicate rest (index + 1)

def choose (candidates : List Candidate) (explicit : Option (List UInt8)) : Option Nat :=
  match explicit with
  | some fqName =>
    firstWhere (fun candidate => eligible candidate && candidate.fqName == fqName) candidates 0
  | none =>
    match firstWhere (fun candidate => eligible candidate && candidate.isScript) candidates 0 with
    | some index => some index
    | none => firstWhere (fun candidate => eligible candidate && candidate.name == asciiBytes "main") candidates 0

private theorem firstWhere_append_first (pred : Candidate → Bool)
    (pre post : List Candidate) (candidate : Candidate) (start : Nat)
    (hPre : ∀ c ∈ pre, pred c = false)
    (hHit : pred candidate = true) :
    firstWhere pred (pre ++ candidate :: post) start = some (start + pre.length) := by
  induction pre generalizing start with
  | nil => simp [firstWhere, hHit]
  | cons head tail ih =>
    have hHead : pred head = false := hPre head (by simp)
    have hTail : ∀ c ∈ tail, pred c = false := fun c hc => hPre c (by simp [hc])
    simp [firstWhere, hHead, ih (start + 1) hTail, Nat.add_assoc, Nat.add_comm 1]

private theorem firstWhere_none_of_all_false (pred : Candidate → Bool)
    (candidates : List Candidate) (start : Nat)
    (hAll : ∀ c ∈ candidates, pred c = false) :
    firstWhere pred candidates start = none := by
  induction candidates generalizing start with
  | nil => rfl
  | cons head tail ih =>
    have hHead : pred head = false := hAll head (by simp)
    have hTail : ∀ c ∈ tail, pred c = false := fun c hc => hAll c (by simp [hc])
    simp [firstWhere, hHead, ih (start + 1) hTail]

theorem script_wins_over_main
    (pre post : List Candidate) (scriptCand : Candidate)
    (hPre : ∀ c ∈ pre, (eligible c && c.isScript) = false)
    (hElig : eligible scriptCand = true)
    (hScript : scriptCand.isScript = true) :
    choose (pre ++ scriptCand :: post) none = some pre.length := by
  unfold choose
  rw [firstWhere_append_first (fun c => eligible c && c.isScript) pre post scriptCand 0
    hPre (by simp [hElig, hScript])]
  simp

theorem first_main_in_file_order_wins
    (pre post : List Candidate) (mainCand : Candidate)
    (hNoScript : ∀ c ∈ pre ++ mainCand :: post, (eligible c && c.isScript) = false)
    (hPre : ∀ c ∈ pre, (eligible c && c.name == asciiBytes "main") = false)
    (hElig : eligible mainCand = true)
    (hMain : mainCand.name = asciiBytes "main") :
    choose (pre ++ mainCand :: post) none = some pre.length := by
  unfold choose
  rw [firstWhere_none_of_all_false (fun c => eligible c && c.isScript)
    (pre ++ mainCand :: post) 0 hNoScript]
  rw [firstWhere_append_first (fun c => eligible c && c.name == asciiBytes "main")
    pre post mainCand 0 hPre (by simp [hElig, hMain])]
  simp

theorem explicit_exact_name_selects_only_match
    (pre post : List Candidate) (cand : Candidate) (fqName : List UInt8)
    (hPre : ∀ c ∈ pre, (eligible c && c.fqName == fqName) = false)
    (hElig : eligible cand = true)
    (hFq : cand.fqName = fqName) :
    choose (pre ++ cand :: post) (some fqName) = some pre.length := by
  unfold choose
  dsimp only
  rw [firstWhere_append_first (fun c => eligible c && c.fqName == fqName)
    pre post cand 0 hPre (by simp [hElig, hFq])]
  simp

theorem explicit_missing_does_not_fall_back
    (candidates : List Candidate) (fqName : List UInt8)
    (hNone : ∀ c ∈ candidates, eligible c = false ∨ c.fqName ≠ fqName) :
    choose candidates (some fqName) = none := by
  unfold choose
  apply firstWhere_none_of_all_false
  intro c hc
  rcases hNone c hc with h | h <;> simp [h]

theorem candidate_without_kir_body_is_skipped (candidate : Candidate)
    (hNoBody : candidate.hasKirBody = false) :
    eligible candidate = false := by
  simp [eligible, hNoBody]

end ParserProofs.EntryPointSelection

-- Original module: ParserProofs.DeprecationSeverity

set_option warningAsError true

namespace ParserProofs.DeprecationSeverity

def severityNone : Nat := 0
def severityWarning : Nat := 1
def severityError : Nat := 2
def severityHidden : Nat := 3

def levelWarning : Nat := 0
def levelError : Nat := 1
def levelHidden : Nat := 2

def warningBit : Nat := 1
def errorBit : Nat := 2
def hiddenBit : Nat := 4

def hasBit (bits bit : Nat) : Bool := bits / bit % 2 == 1

def thresholdSeverity (apiVersion present warningSince errorSince hiddenSince : Nat) : Nat :=
  if hasBit present hiddenBit && apiVersion >= hiddenSince then severityHidden
  else if hasBit present errorBit && apiVersion >= errorSince then severityError
  else if hasBit present warningBit && apiVersion >= warningSince then severityWarning
  else if present != 0 then severityNone
  else severityWarning

def chooseSeverity (apiVersion explicitLevel present warningSince errorSince hiddenSince : Nat) : Nat :=
  if explicitLevel == levelError then severityError
  else if explicitLevel == levelHidden then severityHidden
  else thresholdSeverity apiVersion present warningSince errorSince hiddenSince

theorem explicit_levels_win (apiVersion present warningSince errorSince hiddenSince : Nat) :
    chooseSeverity apiVersion levelError present warningSince errorSince hiddenSince = severityError ∧
    chooseSeverity apiVersion levelHidden present warningSince errorSince hiddenSince = severityHidden := by
  simp [chooseSeverity, levelError, levelHidden]

theorem reached_hidden_threshold_wins (apiVersion present warningSince errorSince hiddenSince : Nat)
    (hBit : hasBit present hiddenBit = true)
    (hReached : apiVersion ≥ hiddenSince) :
    chooseSeverity apiVersion levelWarning present warningSince errorSince hiddenSince = severityHidden := by
  simp [chooseSeverity, thresholdSeverity, levelWarning, levelError, levelHidden, hBit, hReached]

theorem reached_error_threshold_wins_without_hidden
    (apiVersion present warningSince errorSince hiddenSince : Nat)
    (hNoHidden : hasBit present hiddenBit = false ∨ apiVersion < hiddenSince)
    (hBit : hasBit present errorBit = true)
    (hReached : apiVersion ≥ errorSince) :
    chooseSeverity apiVersion levelWarning present warningSince errorSince hiddenSince = severityError := by
  rcases hNoHidden with h | h
  · simp [chooseSeverity, thresholdSeverity, levelWarning, levelError, levelHidden, h, hBit, hReached]
  · have hNotGe : ¬ (apiVersion ≥ hiddenSince) := Nat.not_le.mpr h
    simp [chooseSeverity, thresholdSeverity, levelWarning, levelError, levelHidden, hNotGe, hBit, hReached]

theorem reached_warning_threshold_wins_without_higher
    (apiVersion present warningSince errorSince hiddenSince : Nat)
    (hNoHidden : hasBit present hiddenBit = false ∨ apiVersion < hiddenSince)
    (hNoError : hasBit present errorBit = false ∨ apiVersion < errorSince)
    (hBit : hasBit present warningBit = true)
    (hReached : apiVersion ≥ warningSince) :
    chooseSeverity apiVersion levelWarning present warningSince errorSince hiddenSince = severityWarning := by
  have hH : (hasBit present hiddenBit && decide (apiVersion ≥ hiddenSince)) = false := by
    rcases hNoHidden with h | h
    · simp [h]
    · simp [Nat.not_le.mpr h]
  have hE : (hasBit present errorBit && decide (apiVersion ≥ errorSince)) = false := by
    rcases hNoError with h | h
    · simp [h]
    · simp [Nat.not_le.mpr h]
  simp [chooseSeverity, thresholdSeverity, levelWarning, levelError, levelHidden, hH, hE, hBit, hReached]

theorem unreached_thresholds_return_none
    (apiVersion present warningSince errorSince hiddenSince : Nat)
    (hPresent : present ≠ 0)
    (hNoHidden : hasBit present hiddenBit = false ∨ apiVersion < hiddenSince)
    (hNoError : hasBit present errorBit = false ∨ apiVersion < errorSince)
    (hNoWarning : hasBit present warningBit = false ∨ apiVersion < warningSince) :
    chooseSeverity apiVersion levelWarning present warningSince errorSince hiddenSince = severityNone := by
  have hH : (hasBit present hiddenBit && decide (apiVersion ≥ hiddenSince)) = false := by
    rcases hNoHidden with h | h <;> simp [h, Nat.not_le.mpr]
  have hE : (hasBit present errorBit && decide (apiVersion ≥ errorSince)) = false := by
    rcases hNoError with h | h <;> simp [h, Nat.not_le.mpr]
  have hW : (hasBit present warningBit && decide (apiVersion ≥ warningSince)) = false := by
    rcases hNoWarning with h | h <;> simp [h, Nat.not_le.mpr]
  simp [chooseSeverity, thresholdSeverity, levelWarning, levelError, levelHidden, hH, hE, hW, hPresent]

theorem absent_thresholds_default_to_warning (apiVersion warningSince errorSince hiddenSince : Nat) :
    chooseSeverity apiVersion levelWarning 0 warningSince errorSince hiddenSince = severityWarning := by
  simp [chooseSeverity, thresholdSeverity, hasBit, levelWarning, levelError, levelHidden,
    hiddenBit, errorBit, warningBit]

end ParserProofs.DeprecationSeverity

-- Original module: ParserProofs.OptInFirstDiagnostics


set_option warningAsError true

namespace ParserProofs.OptInFirstDiagnostics

def rowWidth : Nat := 4

def byteAt (bytes : Array UInt8) (index : Nat) : Nat :=
  (bytes.getD index 0).toNat

def markerAt (bytes : Array UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth) + byteAt bytes (row * rowWidth + 1) * 256

def optedInAt (bytes : Array UInt8) (row : Nat) : Bool :=
  byteAt bytes (row * rowWidth + 2) != 0

def levelAt (bytes : Array UInt8) (row : Nat) : Nat :=
  byteAt bytes (row * rowWidth + 3)

def choose (bytes : List UInt8) (count : Nat) : List Nat := Id.run do
  let byteArray := bytes.toArray
  if byteArray.size != count * rowWidth then return []
  let mut seen : Std.HashSet Nat := {}
  let mut out : Array Nat := #[]
  for row in [0:count] do
    let marker := markerAt byteArray row
    if !optedInAt byteArray row && !seen.contains marker then
      seen := seen.insert marker
      out := out.push row
      out := out.push (levelAt byteArray row)
  return out.toList

theorem malformed_input_has_no_plan (bytes : List UInt8) (count : Nat)
    (hLen : bytes.length ≠ count * rowWidth) :
    choose bytes count = [] := by
  unfold choose
  simp [hLen]

theorem choose_zero_count : choose [] 0 = [] := by
  unfold choose
  simp [rowWidth]

theorem optedInAt_iff_nonzero (bytes : Array UInt8) (row : Nat) :
    optedInAt bytes row = true ↔ byteAt bytes (row * rowWidth + 2) ≠ 0 := by
  simp [optedInAt]

theorem markerAt_lt_65536 (bytes : Array UInt8) (row : Nat) :
    markerAt bytes row < 65536 := by
  unfold markerAt byteAt
  have h1 : (bytes.getD (row * rowWidth) 0).toNat < 256 := UInt8.toNat_lt _
  have h2 : (bytes.getD (row * rowWidth + 1) 0).toNat < 256 := UInt8.toNat_lt _
  omega

end ParserProofs.OptInFirstDiagnostics

-- Original module: ParserProofs.OptInMarkerNames


namespace ParserProofs.OptInMarkerNames

private def isNameStart (char : Char) : Bool :=
  ('A' ≤ char && char ≤ 'Z') || ('a' ≤ char && char ≤ 'z') || char == '_'

private def isNameContinuation (char : Char) : Bool :=
  isNameStart char || ('0' ≤ char && char ≤ '9') || char == '.'

private def isRegexWhitespace (char : Char) : Bool :=
  let value := char.toNat
  (9 ≤ value && value ≤ 13) || (0x2000 ≤ value && value ≤ 0x200A) ||
    [0x20, 0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000].contains value

private def afterClassSuffix (chars : List Char) : Option (List Char) :=
  match chars.dropWhile isRegexWhitespace with
  | ':' :: ':' :: rest =>
    match rest.dropWhile isRegexWhitespace with
    | 'c' :: 'l' :: 'a' :: 's' :: 's' :: tail => some tail
    | _ => none
  | _ => none

private def scan (fuel : Nat) (chars : List Char) (seen : Std.HashSet String)
    (names : Array String) : Array String :=
  match fuel, chars with
  | fuel + 1, char :: rest =>
    if isNameStart char then
      let (continuation, suffix) := rest.span isNameContinuation
      match afterClassSuffix suffix with
      | none => scan fuel suffix seen names
      | some tail =>
        let name := String.ofList (char :: continuation)
        if seen.contains name then scan fuel tail seen names
        else scan fuel tail (seen.insert name) (names.push name)
    else
      scan fuel rest seen names
  | _, _ => names

def markerNames (text : String) : Array String :=
  scan text.length text.toList {} #[]

end ParserProofs.OptInMarkerNames

-- Original module: ParserProofs.CallsInPlacePromotion


namespace ParserProofs.CallsInPlacePromotion

inductive InvocationKind where
  | unknown
  | atMostOnce
  | atLeastOnce
  | exactlyOnce

def InvocationKind.guaranteesInvocation : InvocationKind → Bool
  | .unknown | .atMostOnce => false
  | .atLeastOnce | .exactlyOnce => true

structure Effect where
  parameterSymbol : UInt64
  kind : InvocationKind

structure ArgumentBinding where
  argumentIndex : Nat
  parameterIndex : Nat

structure Call where
  isSafe : Bool
  parameterSymbols : List UInt64
  argumentBindings : List ArgumentBinding
  effects : List Effect
  initializedByArgument : Array (List UInt64)

def Effect.initializedSymbols (effect : Effect) (call : Call) : List UInt64 :=
  if effect.kind.guaranteesInvocation then
    (do
      let parameterIndex ← call.parameterSymbols.findIdx? (· == effect.parameterSymbol)
      let binding ← call.argumentBindings.find? (fun (binding : ArgumentBinding) => binding.parameterIndex == parameterIndex)
      call.initializedByArgument[binding.argumentIndex]?).getD []
  else
    []

def candidates (call : Call) : List UInt64 :=
  if call.isSafe then []
  else (Std.HashSet.ofList (call.effects.flatMap (·.initializedSymbols call))).toList

theorem safeCallHasNoCandidates (call : Call) (safe : call.isSafe = true) :
    candidates call = [] := by
  simp [candidates, safe]

theorem memCandidates {call : Call} {symbol : UInt64} :
    symbol ∈ candidates call ↔
      call.isSafe = false ∧ ∃ effect ∈ call.effects, symbol ∈ effect.initializedSymbols call := by
  cases safe : call.isSafe <;>
    simp [candidates, safe, Std.HashSet.mem_iff_contains,
      Std.HashSet.contains_ofList]

theorem candidatesNodup (call : Call) : (candidates call).Nodup := by
  unfold candidates
  split
  · exact List.nodup_nil
  · simpa [List.Nodup] using
      (Std.HashSet.distinct_toList
        (m := Std.HashSet.ofList (call.effects.flatMap (·.initializedSymbols call))))

end ParserProofs.CallsInPlacePromotion

-- Original module: ParserProofs.TestSuiteHooks


namespace ParserProofs.TestSuiteHooks

structure Hook where
  index : Nat
  isDeclaredInSuite : Bool
  isPrivate : Bool
  beforeClass : Bool
  afterClass : Bool

def ordered (nameLT : Nat → Nat → Bool) (hooks : List Hook) : List Hook :=
  hooks.filter (·.isDeclaredInSuite) ++
    (hooks.filter fun hook => !hook.isDeclaredInSuite && !hook.isPrivate).mergeSort
      (fun lhs rhs => !nameLT rhs.index lhs.index)

def plan (hasSuite : Bool) (nameLT : Nat → Nat → Bool) (hooks : List Hook) :
    List Nat × List Nat :=
  let selected := if hasSuite then ordered nameLT hooks else hooks
  ((selected.filter (·.beforeClass)).map (·.index),
   (selected.filter (·.afterClass)).map (·.index))

theorem mem_ordered (nameLT : Nat → Nat → Bool) (hooks : List Hook) (hook : Hook) :
    hook ∈ ordered nameLT hooks ↔
      hook ∈ hooks ∧ (hook.isDeclaredInSuite = true ∨ hook.isPrivate = false) := by
  simp only [ordered, List.mem_append, List.mem_filter, List.mem_mergeSort, Bool.and_eq_true,
    Bool.not_eq_true']
  cases hook.isDeclaredInSuite <;> cases hook.isPrivate <;> simp

end ParserProofs.TestSuiteHooks

-- Original module: ParserProofs.JvmOverloadsPlan

set_option warningAsError true

namespace ParserProofs.JvmOverloadsPlan

structure ParameterPlan where
  kept : List Nat
  omitted : List Nat
  deriving Repr, DecidableEq

def positionsFrom (bytes : List UInt8) (index : Nat) : List Nat :=
  match bytes with
  | [] => []
  | byte :: rest =>
    if byte != 0 then
      index :: positionsFrom rest (index + 1)
    else
      positionsFrom rest (index + 1)

def defaultPositions (bytes : List UInt8) : List Nat :=
  positionsFrom bytes 0

def omittedFrom (bytes : List UInt8) (threshold index : Nat) : List Nat :=
  match bytes with
  | [] => []
  | byte :: rest =>
    if byte != 0 && threshold ≤ index then
      index :: omittedFrom rest threshold (index + 1)
    else
      omittedFrom rest threshold (index + 1)

def omittedIndices (bytes : List UInt8) (threshold : Nat) : List Nat :=
  omittedFrom bytes threshold 0

def containsNat (values : List Nat) (needle : Nat) : Bool :=
  values.contains needle

def keptFrom (bytes : List UInt8) (omitted : List Nat) (index : Nat) : List Nat :=
  match bytes with
  | [] => []
  | _ :: rest =>
    if containsNat omitted index then
      keptFrom rest omitted (index + 1)
    else
      index :: keptFrom rest omitted (index + 1)

def keptIndices (bytes : List UInt8) (omitted : List Nat) : List Nat :=
  keptFrom bytes omitted 0

/-- One wrapper plan: every default-valued position at or after `threshold` is
    omitted, and all other value-parameter positions are kept in source order. -/
def planAt (bytes : List UInt8) (threshold : Nat) : ParameterPlan :=
  let omitted := omittedIndices bytes threshold
  ⟨keptIndices bytes omitted, omitted⟩

def plansForThresholds (bytes : List UInt8) : List Nat → List ParameterPlan
  | [] => []
  | threshold :: rest => planAt bytes threshold :: plansForThresholds bytes rest

/-- Wrapper plans in production order: rightmost default position first, then
    progressively earlier positions. -/
def overloadPlans (bytes : List UInt8) : List ParameterPlan :=
  plansForThresholds bytes (defaultPositions bytes).reverse

def encodePlan (plan : ParameterPlan) : List Nat :=
  [plan.kept.length, plan.omitted.length] ++ plan.kept ++ plan.omitted

def encodePlans (plans : List ParameterPlan) : List Nat :=
  [plans.length] ++ (plans.map encodePlan).flatten

def encodeOverloadPlans (bytes : List UInt8) : List Nat :=
  encodePlans (overloadPlans bytes)

private theorem mem_keptFrom_iff (bytes : List UInt8) (omitted : List Nat) (start idx : Nat) :
    idx ∈ keptFrom bytes omitted start ↔
      start ≤ idx ∧ idx < start + bytes.length ∧ idx ∉ omitted := by
  induction bytes generalizing start with
  | nil =>
    simp [keptFrom]
    omega
  | cons _ rest ih =>
    unfold keptFrom
    by_cases hIn : containsNat omitted start = true
    · simp only [hIn, ↓reduceIte, ih (start + 1)]
      have hMem : start ∈ omitted := by simpa [containsNat] using hIn
      constructor
      · rintro ⟨hGe, hLt, hNot⟩
        exact ⟨by omega, by simp; omega, hNot⟩
      · rintro ⟨hGe, hLt, hNot⟩
        have hNe : idx ≠ start := fun h => hNot (h ▸ hMem)
        exact ⟨by omega, by simp at hLt; omega, hNot⟩
    · simp only [hIn, Bool.false_eq_true, ↓reduceIte, List.mem_cons, ih (start + 1)]
      have hNotMem : start ∉ omitted := by simpa [containsNat] using hIn
      constructor
      · rintro (rfl | ⟨hGe, hLt, hNot⟩)
        · exact ⟨Nat.le_refl _, by simp, hNotMem⟩
        · exact ⟨by omega, by simp; omega, hNot⟩
      · rintro ⟨hGe, hLt, hNot⟩
        by_cases hEq : idx = start
        · exact Or.inl hEq
        · exact Or.inr ⟨by omega, by simp at hLt; omega, hNot⟩

private theorem mem_omittedFrom_iff (bytes : List UInt8) (threshold start idx : Nat) :
    idx ∈ omittedFrom bytes threshold start ↔
      ∃ b, bytes[idx - start]? = some b ∧ start ≤ idx ∧ b ≠ 0 ∧ threshold ≤ idx := by
  induction bytes generalizing start with
  | nil =>
    simp [omittedFrom]
  | cons byte rest ih =>
    unfold omittedFrom
    by_cases hCond : (byte != 0 && decide (threshold ≤ start)) = true
    · simp only [hCond, ↓reduceIte, List.mem_cons, ih (start + 1)]
      have hByte : byte ≠ 0 := by simp at hCond; exact hCond.1
      have hThr : threshold ≤ start := by simp at hCond; exact hCond.2
      constructor
      · rintro (rfl | ⟨b, hAt, hGe, hB, hT⟩)
        · exact ⟨byte, by simp, Nat.le_refl _, hByte, hThr⟩
        · refine ⟨b, ?_, by omega, hB, hT⟩
          have hSub : idx - start = (idx - (start + 1)) + 1 := by omega
          rw [hSub]
          exact hAt
      · rintro ⟨b, hAt, hGe, hB, hT⟩
        by_cases hEq : idx = start
        · exact Or.inl hEq
        · right
          refine ⟨b, ?_, by omega, hB, hT⟩
          have hSub : idx - start = (idx - (start + 1)) + 1 := by omega
          rw [hSub] at hAt
          exact hAt
    · simp only [hCond, Bool.false_eq_true, ↓reduceIte, ih (start + 1)]
      constructor
      · rintro ⟨b, hAt, hGe, hB, hT⟩
        refine ⟨b, ?_, by omega, hB, hT⟩
        have hSub : idx - start = (idx - (start + 1)) + 1 := by omega
        rw [hSub]
        exact hAt
      · rintro ⟨b, hAt, hGe, hB, hT⟩
        have hNe : idx ≠ start := by
          intro hEq
          subst hEq
          simp at hAt
          subst hAt
          simp [hB, hT] at hCond
        refine ⟨b, ?_, by omega, hB, hT⟩
        have hSub : idx - start = (idx - (start + 1)) + 1 := by omega
        rw [hSub] at hAt
        exact hAt

theorem planAt_partitions_positions (bytes : List UInt8) (threshold idx : Nat)
    (hLt : idx < bytes.length) :
    (idx ∈ (planAt bytes threshold).kept ↔ idx ∉ (planAt bytes threshold).omitted) := by
  simp [planAt, keptIndices, mem_keptFrom_iff, hLt]

theorem required_parameters_are_always_kept (bytes : List UInt8) (threshold idx : Nat)
    (hReq : bytes[idx]? = some 0) :
    idx ∈ (planAt bytes threshold).kept := by
  have hLt : idx < bytes.length := by
    by_cases h : idx < bytes.length
    · exact h
    · simp [List.getElem?_eq_none (Nat.le_of_not_lt h)] at hReq
  rw [planAt_partitions_positions bytes threshold idx hLt]
  intro hOm
  simp only [planAt, omittedIndices, mem_omittedFrom_iff, Nat.sub_zero] at hOm
  rcases hOm with ⟨b, hAt, _, hNe, _⟩
  rw [hReq] at hAt
  injection hAt with hEq
  exact hNe hEq.symm

theorem plansForThresholds_length (bytes : List UInt8) (thresholds : List Nat) :
    (plansForThresholds bytes thresholds).length = thresholds.length := by
  induction thresholds with
  | nil => rfl
  | cons _ rest ih => simp [plansForThresholds, ih]

theorem overloadPlans_length (bytes : List UInt8) :
    (overloadPlans bytes).length = (defaultPositions bytes).length := by
  simp [overloadPlans, plansForThresholds_length]

private theorem positionsFrom_eq_nil_of_all_zero (bytes : List UInt8) (start : Nat)
    (hZero : ∀ b ∈ bytes, b = 0) :
    positionsFrom bytes start = [] := by
  induction bytes generalizing start with
  | nil => rfl
  | cons b rest ih =>
    have hb : b = 0 := hZero b (by simp)
    have hRest : ∀ x ∈ rest, x = 0 := fun x hx => hZero x (by simp [hx])
    simp [positionsFrom, hb, ih (start + 1) hRest]

theorem no_defaults_has_no_wrappers (bytes : List UInt8)
    (hZero : ∀ b ∈ bytes, b = 0) :
    overloadPlans bytes = [] := by
  simp [overloadPlans, defaultPositions, positionsFrom_eq_nil_of_all_zero bytes 0 hZero,
    plansForThresholds]

theorem encodeOverloadPlans_head (bytes : List UInt8) :
    (encodeOverloadPlans bytes).head? = some (defaultPositions bytes).length := by
  simp [encodeOverloadPlans, encodePlans, overloadPlans_length]

end ParserProofs.JvmOverloadsPlan
