import Init.Omega
import ParserProofs.CoroutineGC

set_option warningAsError true

namespace ParserProofs.KlibIrFlags

inductive Visibility where
  | internal
  | «private»
  | «protected»
  | «public»
  | privateToThis
  | local
  deriving Repr, DecidableEq

inductive Modality where
  | final
  | open
  | abstract
  | sealed
  deriving Repr, DecidableEq

inductive ClassKind where
  | «class»
  | interface
  | enumClass
  | enumEntry
  | annotationClass
  | object
  | companionObject
  deriving Repr, DecidableEq

inductive MemberKind where
  | declaration
  | fakeOverride
  | delegation
  | synthesized
  deriving Repr, DecidableEq

inductive Variance where
  | «in»
  | out
  | invariant
  deriving Repr, DecidableEq

/-- Boolean decisions exposed by `IrFlags`. Aliased bits are intentionally
    repeated under each declaration-specific public name. -/
structure DecodedFlags where
  visibility : Visibility
  modality : Modality
  classKind : ClassKind
  memberKind : MemberKind
  typeParameterVariance : Variance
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
  deriving Repr, DecidableEq

def bit (raw : UInt64) (index : Nat) : Bool :=
  (raw >>> UInt64.ofNat index) &&& 1 == 1

def visibilityBits (raw : UInt64) : UInt64 :=
  (raw >>> 1) &&& 7

def modalityBits (raw : UInt64) : UInt64 :=
  (raw >>> 4) &&& 3

def classKindBits (raw : UInt64) : UInt64 :=
  (raw >>> 6) &&& 7

def memberKindBits (raw : UInt64) : UInt64 :=
  (raw >>> 6) &&& 3

def varianceBits (raw : UInt64) : UInt64 :=
  (raw >>> 1) &&& 3

/-- Visibility occupies bits 1–3. Encodings 6 and 7 are outside the Kotlin IR
    enum and retain the legacy Swift fallback to public. -/
def decodeVisibility (raw : UInt64) : Visibility :=
  let value := visibilityBits raw
  if value == 0 then .internal
  else if value == 1 then .«private»
  else if value == 2 then .«protected»
  else if value == 3 then .«public»
  else if value == 4 then .privateToThis
  else if value == 5 then .local
  else .«public»

/-- Modality occupies bits 4–5. The two-bit encoding is exhaustive; the final
    fallback is retained for compatibility with the previous total decoder. -/
def decodeModality (raw : UInt64) : Modality :=
  let value := modalityBits raw
  if value == 1 then .open
  else if value == 2 then .abstract
  else if value == 3 then .sealed
  else .final

/-- Class kind occupies bits 6–8. Encoding 7 is outside the Kotlin IR enum and
    falls back to class. -/
def decodeClassKind (raw : UInt64) : ClassKind :=
  let value := classKindBits raw
  if value == 1 then .interface
  else if value == 2 then .enumClass
  else if value == 3 then .enumEntry
  else if value == 4 then .annotationClass
  else if value == 5 then .object
  else if value == 6 then .companionObject
  else .«class»

/-- Member kind occupies bits 6–7. The two-bit encoding is exhaustive; the
    declaration fallback is retained for compatibility with the previous total
    decoder. -/
def decodeMemberKind (raw : UInt64) : MemberKind :=
  let value := memberKindBits raw
  if value == 1 then .fakeOverride
  else if value == 2 then .delegation
  else if value == 3 then .synthesized
  else .declaration

/-- Type-parameter variance occupies bits 1–2. Encoding 3 is outside the
    Kotlin IR enum and falls back to invariant. -/
def decodeVariance (raw : UInt64) : Variance :=
  let value := varianceBits raw
  if value == 0 then .«in»
  else if value == 1 then .out
  else .invariant

def decode (raw : UInt64) : DecodedFlags :=
  { visibility := decodeVisibility raw
    modality := decodeModality raw
    classKind := decodeClassKind raw
    memberKind := decodeMemberKind raw
    typeParameterVariance := decodeVariance raw
    isData := bit raw 10
    isExpectClass := bit raw 12
    isValueClass := bit raw 13
    isFunInterface := bit raw 14
    isOperator := bit raw 8
    isInfix := bit raw 9
    isInline := bit raw 10
    isTailrec := bit raw 11
    isExternalFunction := bit raw 12
    isSuspend := bit raw 13
    isExpectFunction := bit raw 14
    hasNonStableParameterNames := bit raw 15
    isPrimaryConstructor := bit raw 15
    isVar := bit raw 8
    isConst := bit raw 11
    isExpectProperty := bit raw 16
    isInlineAccessor := bit raw 8
    isReified := bit raw 3
    isActual := bit raw 4
    isFinalField := bit raw 4
    isStaticField := bit raw 6
    isFakeOverrideField := bit raw 7
    isLocalVar := bit raw 1 }

example : (decode ((0 : UInt64) <<< 1)).visibility = .internal := by decide
example : (decode ((1 : UInt64) <<< 1)).visibility = .«private» := by decide
example : (decode ((2 : UInt64) <<< 1)).visibility = .«protected» := by decide
example : (decode ((3 : UInt64) <<< 1)).visibility = .«public» := by decide
example : (decode ((4 : UInt64) <<< 1)).visibility = .privateToThis := by decide
example : (decode ((5 : UInt64) <<< 1)).visibility = .local := by decide
example : (decode ((6 : UInt64) <<< 1)).visibility = .«public» := by decide
example : (decode ((7 : UInt64) <<< 1)).visibility = .«public» := by decide

example : (decode ((0 : UInt64) <<< 4)).modality = .final := by decide
example : (decode ((1 : UInt64) <<< 4)).modality = .open := by decide
example : (decode ((2 : UInt64) <<< 4)).modality = .abstract := by decide
example : (decode ((3 : UInt64) <<< 4)).modality = .sealed := by decide

example : (decode ((0 : UInt64) <<< 6)).classKind = .«class» := by decide
example : (decode ((1 : UInt64) <<< 6)).classKind = .interface := by decide
example : (decode ((2 : UInt64) <<< 6)).classKind = .enumClass := by decide
example : (decode ((3 : UInt64) <<< 6)).classKind = .enumEntry := by decide
example : (decode ((4 : UInt64) <<< 6)).classKind = .annotationClass := by decide
example : (decode ((5 : UInt64) <<< 6)).classKind = .object := by decide
example : (decode ((6 : UInt64) <<< 6)).classKind = .companionObject := by decide
example : (decode ((7 : UInt64) <<< 6)).classKind = .«class» := by decide

example : (decode ((0 : UInt64) <<< 6)).memberKind = .declaration := by decide
example : (decode ((1 : UInt64) <<< 6)).memberKind = .fakeOverride := by decide
example : (decode ((2 : UInt64) <<< 6)).memberKind = .delegation := by decide
example : (decode ((3 : UInt64) <<< 6)).memberKind = .synthesized := by decide

example : (decode ((0 : UInt64) <<< 1)).typeParameterVariance = .«in» := by decide
example : (decode ((1 : UInt64) <<< 1)).typeParameterVariance = .out := by decide
example : (decode ((2 : UInt64) <<< 1)).typeParameterVariance = .invariant := by decide
example : (decode ((3 : UInt64) <<< 1)).typeParameterVariance = .invariant := by decide

example : (decode ((1 : UInt64) <<< 10)).isData = true := by decide
example : (decode ((1 : UInt64) <<< 10)).isInline = true := by decide
example : (decode ((1 : UInt64) <<< 9)).isData = false := by decide
example : (decode ((1 : UInt64) <<< 11)).isData = false := by decide
example : (decode ((1 : UInt64) <<< 15)).hasNonStableParameterNames = true := by decide
example : (decode ((1 : UInt64) <<< 15)).isPrimaryConstructor = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isOperator = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isVar = true := by decide
example : (decode ((1 : UInt64) <<< 8)).isInlineAccessor = true := by decide
example : (decode ((1 : UInt64) <<< 16)).isExpectProperty = true := by decide
example : (decode ((1 : UInt64) <<< 16)).hasNonStableParameterNames = false := by decide

end ParserProofs.KlibIrFlags

namespace ParserProofs.KlibIrIndex

inductive IndexError where
  | invalidSize (size : Int)
  | incompleteSizeHeader
  | truncatedPayload
  deriving DecidableEq, Repr

private def scanSizes (chunkSize : Nat) (sizes : List Int) (offset : Nat)
    (reversedOffsets : List Nat) : Except IndexError (List Nat × Nat) :=
  match sizes with
  | [] => .ok (reversedOffsets, offset)
  | size :: rest =>
    let next := offset + size.toNat
    if size < 0 ∨ chunkSize < next then .error (.invalidSize size)
    else scanSizes chunkSize rest next (next :: reversedOffsets)

/-- `headerSize = none` means that decoding failed after the supplied prefix.
    Check the prefix first to preserve the first error in the size stream. -/
def offsets (chunkSize : Nat) (headerSize : Option Nat) (sizes : List Int) :
    Except IndexError (List Nat) := do
  let (reversedOffsets, payloadSize) ← scanSizes chunkSize sizes 0 [0]
  let some headerSize := headerSize | throw .incompleteSizeHeader
  if headerSize + payloadSize ≤ chunkSize then
    return reversedOffsets.reverse.map (headerSize + ·)
  else
    throw .truncatedPayload

private theorem scanSizes_properties {chunkSize sizes offset reversedOffsets result payloadSize}
    (bounded : ∀ value ∈ reversedOffsets, value ≤ offset)
    (ordered : reversedOffsets.Pairwise (· ≥ ·))
    (success : scanSizes chunkSize sizes offset reversedOffsets = .ok (result, payloadSize)) :
    (∀ value ∈ result, value ≤ payloadSize) ∧ result.Pairwise (· ≥ ·) ∧
      payloadSize = offset + (sizes.map Int.toNat).sum ∧
      result.length = reversedOffsets.length + sizes.length := by
  induction sizes generalizing offset reversedOffsets with
  | nil =>
    simp only [scanSizes, Except.ok.injEq, Prod.mk.injEq] at success
    obtain ⟨rfl, rfl⟩ := success
    simpa using And.intro bounded ordered
  | cons size rest ih =>
    rw [scanSizes] at success
    split at success
    · contradiction
    · have nextBound : ∀ value ∈ (offset + size.toNat) :: reversedOffsets,
          value ≤ offset + size.toNat := by
        intro value member
        rcases List.mem_cons.mp member with rfl | member
        · exact Nat.le_refl _
        · exact Nat.le_trans (bounded value member) (Nat.le_add_right _ _)
      have nextOrder : ((offset + size.toNat) :: reversedOffsets).Pairwise (· ≥ ·) :=
        List.pairwise_cons.mpr ⟨fun value member => nextBound value (List.mem_cons_of_mem _ member), ordered⟩
      obtain ⟨resultBound, resultOrder, payload, length⟩ := ih nextBound nextOrder success
      exact ⟨resultBound, resultOrder, by simpa [Nat.add_assoc] using payload,
        by simp only [List.length_cons] at length ⊢; omega⟩

private theorem scanSizes_complete {chunkSize sizes offset reversedOffsets}
    (nonnegative : ∀ size ∈ sizes, 0 ≤ size)
    (fits : offset + (sizes.map Int.toNat).sum ≤ chunkSize) :
    ∃ result, scanSizes chunkSize sizes offset reversedOffsets =
      .ok (result, offset + (sizes.map Int.toNat).sum) := by
  induction sizes generalizing offset reversedOffsets with
  | nil => exact ⟨reversedOffsets, by simp [scanSizes]⟩
  | cons size rest ih =>
    simp only [List.map_cons, List.sum_cons, ← Nat.add_assoc] at fits ⊢
    have nonnegativeSize := nonnegative size (List.mem_cons_self ..)
    have nextFits : offset + size.toNat ≤ chunkSize := by omega
    have restNonnegative : ∀ value ∈ rest, 0 ≤ value := fun value member =>
      nonnegative value (List.mem_cons_of_mem _ member)
    rw [scanSizes, ite_eq_right (by omega)]
    exact ih restNonnegative fits

theorem accepted_offsets {chunkSize headerSize sizes result}
    (success : offsets chunkSize (some headerSize) sizes = .ok result) :
    result.Pairwise (· ≤ ·) ∧ (∀ value ∈ result, headerSize ≤ value ∧ value ≤ chunkSize) ∧
      result.length = sizes.length + 1 ∧ headerSize + (sizes.map Int.toNat).sum ≤ chunkSize := by
  unfold offsets at success
  cases scan : scanSizes chunkSize sizes 0 [0] with
  | error error => simp [scan, bind, Except.bind] at success
  | ok scanned =>
    obtain ⟨reversedOffsets, payloadSize⟩ := scanned
    simp only [scan, bind, Except.bind] at success
    split at success
    · rename_i fits
      simp only [pure, Except.pure, Except.ok.injEq] at success
      subst result
      obtain ⟨bounded, ordered, payload, length⟩ :=
        scanSizes_properties (by simp) (by simp) scan
      refine ⟨?_, ?_, ?_, ?_⟩
      · rw [List.pairwise_map, List.pairwise_reverse]
        exact ordered.imp (fun h => Nat.add_le_add_left h _)
      · intro value member
        obtain ⟨offset, offsetMember, rfl⟩ := List.mem_map.mp member
        have := bounded offset (List.mem_reverse.mp offsetMember)
        omega
      · simpa [Nat.add_comm] using length
      · simpa [payload] using fits
    · contradiction

theorem incomplete_size_header_rejected (chunkSize : Nat) (sizes : List Int) :
    ∃ error, offsets chunkSize none sizes = .error error := by
  unfold offsets
  cases scanSizes chunkSize sizes 0 [0] with
  | error error => exact ⟨error, rfl⟩
  | ok scanned =>
    cases scanned
    exact ⟨.incompleteSizeHeader, rfl⟩

theorem truncated_payload_rejected {chunkSize headerSize : Nat} {sizes : List Int}
    (truncated : chunkSize < headerSize + (sizes.map Int.toNat).sum) :
    ∃ error, offsets chunkSize (some headerSize) sizes = .error error := by
  cases computed : offsets chunkSize (some headerSize) sizes with
  | error error => exact ⟨error, rfl⟩
  | ok result =>
    have fits := (accepted_offsets computed).2.2.2
    omega

theorem truncated_payload_error {chunkSize headerSize : Nat} {sizes : List Int}
    (nonnegative : ∀ size ∈ sizes, 0 ≤ size)
    (payloadFits : (sizes.map Int.toNat).sum ≤ chunkSize)
    (truncated : chunkSize < headerSize + (sizes.map Int.toNat).sum) :
    offsets chunkSize (some headerSize) sizes = .error .truncatedPayload := by
  obtain ⟨result, scanned⟩ := scanSizes_complete (offset := 0) (reversedOffsets := [0])
    nonnegative (by simpa using payloadFits)
  simp [offsets, scanned, bind, Except.bind, Nat.not_le.mpr truncated]
  rfl

end ParserProofs.KlibIrIndex

/-!
Graph model for imported lambda capture collection.

Swift decodes each serialized body once and supplies the body-to-body reference
edges discovered while scanning it, the get/set signature references attributed
to each body, and the lexically available signature indexes. This file proves
that filtering the available indexes through graph reachability is exactly the
intersection with references in reachable bodies, and that the result preserves
the sorted duplicate-free canonical input order.
-/

namespace ParserProofs.KlibLambdaCaptures

structure CaptureEdge where
  source : Nat
  target : Nat
deriving DecidableEq

structure CaptureReference where
  body : Nat
  signature : Nat
deriving DecidableEq

abbrev Graph := ParserProofs.CoroutineReachability.Graph

private def addEdge (graph : Graph) (source target : Nat) : Graph :=
  if source < graph.size && target < graph.size then
    let row := graph[source]?.getD []
    if target ∈ row then graph else graph.setIfInBounds source (target :: row)
  else
    graph

/-- Node zero is an artificial root. Serialized body `n` is graph node `n + 1`,
so even body zero is distinct from the root. Edges are directional references
from the containing body to a nested function or initializer body. -/
def captureGraph (nodeCount root : Nat) (edges : List CaptureEdge) : Graph :=
  let base := Array.replicate nodeCount []
  let rooted := addEdge base 0 (root + 1)
  edges.foldl (fun graph edge => addEdge graph (edge.source + 1) (edge.target + 1)) rooted

private def captured (refs : List CaptureReference) (graph : Graph) (signature : Nat) : Bool :=
  refs.any fun ref => ref.signature == signature &&
    (ref.body + 1) ∈ ParserProofs.CoroutineReachability.blockOrder graph

/-- Canonical capture list. `available` is expected to be strictly ascending;
the production wrapper validates that shape before calling this model. -/
def captureSignatures (nodeCount root : Nat) (edges : List CaptureEdge)
    (refs : List CaptureReference) (available : List Nat) : List Nat :=
  available.filter fun signature => captured refs (captureGraph nodeCount root edges) signature

/-- The result is exactly the intersection of the available set with signatures
referenced by bodies reachable from the root body. Because membership is the
proved graph reachability closure, revisiting one body or following a cycle does
not add a second result or change the verdict for that body. -/
theorem mem_captureSignatures {nodeCount root : Nat} {edges : List CaptureEdge}
    {refs : List CaptureReference} {available : List Nat} {signature : Nat} :
    signature ∈ captureSignatures nodeCount root edges refs available ↔
      signature ∈ available ∧
        ∃ ref ∈ refs, ref.signature = signature ∧
          ParserProofs.CoroutineReachability.Reachable (captureGraph nodeCount root edges) (ref.body + 1) := by
  simp [captureSignatures, captured, ParserProofs.CoroutineReachability.mem_blockOrder]

theorem captureSignatures_sorted (nodeCount root : Nat) (edges : List CaptureEdge)
    (refs : List CaptureReference) (available : List Nat)
    (sorted : available.Pairwise (· < ·)) :
    (captureSignatures nodeCount root edges refs available).Pairwise (· < ·) :=
  List.Pairwise.sublist List.filter_sublist sorted

theorem captureSignatures_nodup (nodeCount root : Nat) (edges : List CaptureEdge)
    (refs : List CaptureReference) (available : List Nat)
    (sorted : available.Pairwise (· < ·)) :
    (captureSignatures nodeCount root edges refs available).Nodup :=
  (captureSignatures_sorted nodeCount root edges refs available sorted).imp Nat.ne_of_lt

example :
    captureSignatures 4 0
      [{ source := 0, target := 1 }, { source := 1, target := 0 }]
      [{ body := 1, signature := 7 }, { body := 1, signature := 3 }, { body := 0, signature := 5 }]
      [3, 5, 7, 9] = [3, 5, 7] := by
  simp [captureSignatures, captured, captureGraph, addEdge,
    ParserProofs.CoroutineReachability.blockOrder, ParserProofs.CoroutineReachability.reachableMask,
    ParserProofs.CoroutineReachability.initial, ParserProofs.CoroutineReachability.visit,
    ParserProofs.CoroutineReachability.successors]

example :
    captureSignatures 3 0
      [{ source := 0, target := 0 }]
      [{ body := 0, signature := 4 }] [4] = [4] := by
  simp [captureSignatures, captured, captureGraph, addEdge,
    ParserProofs.CoroutineReachability.blockOrder, ParserProofs.CoroutineReachability.reachableMask,
    ParserProofs.CoroutineReachability.initial, ParserProofs.CoroutineReachability.visit,
    ParserProofs.CoroutineReachability.successors]

end ParserProofs.KlibLambdaCaptures

namespace ParserProofs.KlibCallableSignature

inductive TypeSource (Index : Type) where
  | indexed (index : Index)
  | ownerSelf
  deriving DecidableEq

structure Callable (Index : Type) where
  isConstructor : Bool
  isSuspend : Bool
  hasDispatchReceiver : Bool
  extensionReceiver : Option Index
  declaredReturn : Index
  contextParameters : Array Index
  valueParameters : Array (Index × Option Index)

def receiverSource (callable : Callable Index) : Option (TypeSource Index) :=
  match callable.extensionReceiver with
  | some index => some (.indexed index)
  | none =>
    if callable.hasDispatchReceiver || callable.isConstructor then some .ownerSelf else none

def returnSource (callable : Callable Index) : TypeSource Index :=
  if callable.isConstructor then .ownerSelf else .indexed callable.declaredReturn

def valueSource (parameter : Index × Option Index) : TypeSource Index :=
  .indexed (parameter.2.getD parameter.1)

def render (isSuspend : Bool) (receiver : Option String) (context values : Array String)
    (result : String) : String := Id.run do
  let mut text := (if isSuspend then "SF" else "F") ++ toString values.size ++ "<"
  if !context.isEmpty then
    text := text ++ "C" ++ toString context.size ++ "<" ++ String.intercalate "," context.toList ++ ">,"
  if let some receiver := receiver then
    text := text ++ "R" ++ receiver ++ ","
  for value in values do
    text := text ++ value ++ ","
  return text ++ result ++ ">"

def materialize [Monad m] (callable : Callable Index)
    (resolve : TypeSource Index → m (Option String)) : m (Option String) := do
  let receiver ← match receiverSource callable with
    | some source => resolve source
    | none => pure none
  let some result ← resolve (returnSource callable) | return none
  let mut context := #[]
  for index in callable.contextParameters do
    if let some text ← resolve (.indexed index) then
      context := context.push text
  if context.size != callable.contextParameters.size then return none
  let mut values := #[]
  for parameter in callable.valueParameters do
    let some text ← resolve (valueSource parameter) | return none
    values := values.push text
  return some (render callable.isSuspend receiver context values result)

theorem extensionReceiverTakesPriority (callable : Callable Index) (index : Index)
    (present : callable.extensionReceiver = some index) :
    receiverSource callable = some (.indexed index) := by
  simp [receiverSource, present]

theorem constructorReturnsOwnerSelf (callable : Callable Index)
    (constructor : callable.isConstructor = true) : returnSource callable = .ownerSelf := by
  simp [returnSource, constructor]

theorem varargUsesElementType (declared element : Index) :
    valueSource (declared, some element) = .indexed element := rfl

example : render true (some "Lfixtures.Owner<T0>;") #["C", "F0<U>"] #["Q<I>"] "U" =
    "SF1<C2<C,F0<U>>,RLfixtures.Owner<T0>;,Q<I>,U>" := by decide

end ParserProofs.KlibCallableSignature

namespace ParserProofs.KlibFunctionTypeShape

structure Shape where
  arity : Nat
  isSuspend : Bool
  deriving DecidableEq, Repr

/-- ASCII/UTF-8 spellings of the two classifier prefixes. Every suffix digit is
    ASCII, so UTF-8 units and UTF-16 units have the same representation here. -/
def functionPrefix : List Nat := "kotlin.Function".toUTF8.data.toList.map UInt8.toNat
def suspendPrefix : List Nat := "kotlin.coroutines.SuspendFunction".toUTF8.data.toList.map UInt8.toNat

def arityUnits (arity : Nat) : List Nat :=
  (toString arity).toUTF8.data.toList.map UInt8.toNat

/-- Search the finite supported arity domain. Comparing against the generated
    spelling makes canonical decimal notation (including rejection of leading
    zeroes) part of the parser rather than a separate unchecked invariant. -/
def findArity : List Nat → List Nat → Option Nat
  | [], _ => none
  | candidate :: rest, suffix =>
    if arityUnits candidate == suffix then
      some candidate
    else
      findArity rest suffix

def parseArity (suffix : List Nat) : Option Nat :=
  findArity (List.range 256) suffix

def hasPrefix (expectedPrefix units : List Nat) : Bool :=
  units.take expectedPrefix.length == expectedPrefix

/-- Parse a fully qualified `kotlin.FunctionN` or
    `kotlin.coroutines.SuspendFunctionN` classifier name. -/
def parseShape (units : List Nat) : Option Shape :=
  if hasPrefix functionPrefix units then
    match parseArity (units.drop functionPrefix.length) with
    | some arity => some ⟨arity, false⟩
    | none => none
  else if hasPrefix suspendPrefix units then
    match parseArity (units.drop suspendPrefix.length) with
    | some arity => some ⟨arity, true⟩
    | none => none
  else
    none

theorem findArity_some_generated {candidates suffix : List Nat} {arity : Nat}
    (bounded : ∀ candidate ∈ candidates, candidate < 256)
    (found : findArity candidates suffix = some arity) :
    arity < 256 ∧ suffix = arityUnits arity := by
  induction candidates with
  | nil => contradiction
  | cons candidate rest ih =>
    by_cases matching : arityUnits candidate == suffix
    · have foundSome : some candidate = some arity := by
        simpa [findArity, matching] using found
      injection foundSome with chosen
      subst chosen
      constructor
      · exact bounded candidate (List.mem_cons_self ..)
      · exact (beq_iff_eq.mp matching).symm
    · have tail : findArity rest suffix = some arity := by
        simpa [findArity, matching] using found
      exact ih (fun value member => bounded value (List.mem_cons_of_mem candidate member)) tail

theorem parseArity_some_generated {suffix : List Nat} {arity : Nat}
    (parsed : parseArity suffix = some arity) :
    arity < 256 ∧ suffix = arityUnits arity := by
  apply findArity_some_generated (candidates := List.range 256) _ parsed
  intro candidate member
  exact List.mem_range.mp member

/-- Accepted ordinary-classifier shapes are exactly a valid generated prefix and
    canonical decimal arity spelling. -/
theorem function_shape_accepted_generated {units : List Nat} {arity : Nat}
    (parsed : parseShape units = some ⟨arity, false⟩) :
    arity < 256 ∧ units = functionPrefix ++ arityUnits arity := by
  by_cases function : hasPrefix functionPrefix units = true
  · rw [parseShape, ite_eq_left function] at parsed
    cases parsedArity : parseArity (units.drop functionPrefix.length) with
    | none =>
      rw [parsedArity] at parsed
      contradiction
    | some value =>
      rw [parsedArity] at parsed
      injection parsed with shapeEq
      injection shapeEq with arityEq _
      subst arity
      obtain ⟨bound, generated⟩ := parseArity_some_generated parsedArity
      constructor
      · exact bound
      · have prefixUnits : units.take functionPrefix.length = functionPrefix := by
          simpa [hasPrefix] using function
        calc
          units = units.take functionPrefix.length ++ units.drop functionPrefix.length := by
            exact (List.take_append_drop functionPrefix.length units).symm
          _ = functionPrefix ++ arityUnits value := by rw [prefixUnits, generated]
  · rw [parseShape, ite_eq_right function] at parsed
    by_cases suspend : hasPrefix suspendPrefix units = true
    · rw [ite_eq_left suspend] at parsed
      cases parsedAritySuspend : parseArity (units.drop suspendPrefix.length) with
      | none =>
        rw [parsedAritySuspend] at parsed
        contradiction
      | some value =>
        rw [parsedAritySuspend] at parsed
        injection parsed with shapeEq
        injection shapeEq with _ suspendEq
        contradiction
    · rw [ite_eq_right suspend] at parsed
      contradiction

/-- Accepted suspend-classifier shapes are exactly a valid generated prefix and
    canonical decimal arity spelling. -/
theorem suspend_shape_accepted_generated {units : List Nat} {arity : Nat}
    (parsed : parseShape units = some ⟨arity, true⟩) :
    arity < 256 ∧ units = suspendPrefix ++ arityUnits arity := by
  by_cases function : hasPrefix functionPrefix units = true
  · rw [parseShape, ite_eq_left function] at parsed
    cases parsedArityFunction : parseArity (units.drop functionPrefix.length) with
    | none =>
      rw [parsedArityFunction] at parsed
      contradiction
    | some value =>
      rw [parsedArityFunction] at parsed
      injection parsed with shapeEq
      injection shapeEq with _ suspendEq
      contradiction
  · rw [parseShape, ite_eq_right function] at parsed
    by_cases suspend : hasPrefix suspendPrefix units = true
    · rw [ite_eq_left suspend] at parsed
      cases parsedArity : parseArity (units.drop suspendPrefix.length) with
      | none =>
        rw [parsedArity] at parsed
        contradiction
      | some value =>
        rw [parsedArity] at parsed
        injection parsed with shapeEq
        injection shapeEq with arityEq _
        subst arity
        obtain ⟨bound, generated⟩ := parseArity_some_generated parsedArity
        constructor
        · exact bound
        · have prefixUnits : units.take suspendPrefix.length = suspendPrefix := by
            simpa [hasPrefix] using suspend
          calc
            units = units.take suspendPrefix.length ++ units.drop suspendPrefix.length := by
              exact (List.take_append_drop suspendPrefix.length units).symm
            _ = suspendPrefix ++ arityUnits value := by rw [prefixUnits, generated]
    · rw [ite_eq_right suspend] at parsed
      contradiction

private def digitsVal (ds : List Nat) : Nat :=
  ds.foldl (fun acc d => acc * 10 + (d - 48)) 0

private theorem digitsVal_arityUnits_lt :
    (List.range 256).all (fun n => digitsVal (arityUnits n) == n) = true := by
  decide +kernel

private theorem findArity_of_unique {candidates : List Nat} {arity : Nat}
    (hmem : arity ∈ candidates)
    (hinj : ∀ c ∈ candidates, arityUnits c = arityUnits arity → c = arity) :
    findArity candidates (arityUnits arity) = some arity := by
  induction candidates with
  | nil => simp at hmem
  | cons c rest ih =>
    unfold findArity
    by_cases heq : arityUnits c == arityUnits arity
    · have hca : c = arity := hinj c (List.mem_cons_self ..) (beq_iff_eq.mp heq)
      simp [hca]
    · simp only [heq, Bool.false_eq_true, ↓reduceIte]
      have hne : arity ≠ c := by
        intro h; subst h; simp at heq
      have hmem' : arity ∈ rest := by
        rcases List.mem_cons.mp hmem with rfl | h
        · exact absurd rfl hne
        · exact h
      exact ih hmem' (fun x hx => hinj x (List.mem_cons_of_mem c hx))

private theorem parseArity_arityUnits {arity : Nat} (hlt : arity < 256) :
    parseArity (arityUnits arity) = some arity := by
  apply findArity_of_unique (List.mem_range.mpr hlt)
  intro c hc heq
  have h1 : digitsVal (arityUnits c) = c :=
    beq_iff_eq.mp (List.all_eq_true.mp digitsVal_arityUnits_lt c hc)
  have h2 : digitsVal (arityUnits arity) = arity :=
    beq_iff_eq.mp (List.all_eq_true.mp digitsVal_arityUnits_lt arity (List.mem_range.mpr hlt))
  rw [heq] at h1
  omega

private theorem hasPrefix_function_suspend (suffix : List Nat) :
    hasPrefix functionPrefix (suspendPrefix ++ suffix) = false := by
  have hlen : (suspendPrefix ++ suffix).take functionPrefix.length = suspendPrefix.take functionPrefix.length := by
    rw [List.take_append_of_le_length (by decide)]
  rw [hasPrefix, hlen]
  decide

/-- All 512 valid `(arity, isSuspend)` pairs round-trip through name generation
    and parsing. -/
theorem all_valid_shapes_roundtrip :
    (List.range 256).all (fun arity =>
      (parseShape (functionPrefix ++ arityUnits arity) == some ⟨arity, false⟩) &&
      (parseShape (suspendPrefix ++ arityUnits arity) == some ⟨arity, true⟩)) = true := by
  rw [List.all_eq_true]
  intro arity hmem
  have hlt : arity < 256 := List.mem_range.mp hmem
  have hfp : hasPrefix functionPrefix (functionPrefix ++ arityUnits arity) = true := by
    simp [hasPrefix]
  have hsp : hasPrefix suspendPrefix (suspendPrefix ++ arityUnits arity) = true := by
    simp [hasPrefix]
  have hpa := parseArity_arityUnits hlt
  simp [parseShape, hfp, hsp, hasPrefix_function_suspend, hpa]

theorem boundary_examples :
    parseShape (functionPrefix ++ arityUnits 0) = some ⟨0, false⟩ ∧
    parseShape (functionPrefix ++ arityUnits 255) = some ⟨255, false⟩ ∧
    parseShape (suspendPrefix ++ arityUnits 255) = some ⟨255, true⟩ ∧
    parseShape (functionPrefix ++ arityUnits 256) = none ∧
    parseShape (functionPrefix ++ [48, 49]) = none ∧
    parseShape functionPrefix = none := by
  decide +kernel

end ParserProofs.KlibFunctionTypeShape

namespace ParserProofs.KlibPublicSignature

inductive Signature where
  | common
  | accessor (property : UInt64)
  | composite (container inner : UInt64)
  | fileLocal
  | scopedLocal
  | local
  | file

inductive Failure where
  | depthLimit
  | decoding

def resolve [Monad m]
    (read : Nat → UInt64 → ExceptT Failure m Signature)
    (assemble : Nat → ExceptT Failure m Unit) :
    Nat → UInt64 → ExceptT Failure m Bool
  | 0, _ => throw .depthLimit
  | fuel + 1, index => do
    match ← read fuel index with
    | .fileLocal | .scopedLocal | .local | .file => return false
    | .common => pure ()
    | .accessor property =>
      unless ← resolve read assemble fuel property do return false
    | .composite container inner =>
      unless ← resolve read assemble fuel container do return false
      unless ← resolve read assemble fuel inner do return false
    assemble fuel
    return true

theorem depthLimitBeforeRead [Monad m]
    (read : Nat → UInt64 → ExceptT Failure m Signature)
    (assemble : Nat → ExceptT Failure m Unit) (index : UInt64) :
    resolve read assemble 0 index = throw .depthLimit :=
  rfl

theorem privateContainerSkipsInnerAndAssembly :
    (resolve (m := Id)
      (fun _ index => match index with
        | 0 => pure (.composite 1 2)
        | 1 => pure .fileLocal
        | _ => throw .decoding)
      (fun _ => throw .decoding) 2 0).run = .ok false :=
  rfl

theorem privatePropertySkipsAccessorAssembly :
    (resolve (m := Id)
      (fun _ index => match index with
        | 0 => pure (.accessor 1)
        | _ => pure .local)
      (fun _ => throw .decoding) 2 0).run = .ok false :=
  rfl

end ParserProofs.KlibPublicSignature
