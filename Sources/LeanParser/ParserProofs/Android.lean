import Init.Data.List.Nat.Range
import Init.Data.List.Sort
import Init.Omega
import Std.Data.HashSet.Lemmas

set_option warningAsError true

/-!
# Android resource overlay planning

This is the pure planning half of `AndroidResourceLink.run`. The host still
performs manifest merging, file-system validation, compilation, and tool
execution; this module decides the order and shape of the resource inputs:

- dependency resources are overlaid before the libraries that depend on them
  (the resolver passes dependents first, so positions are reversed);
- the app's resources are the final resource input;
- app resources are a positional base input only when there are no library
  overlays, and `-R` overlays otherwise;
- `R` classes are generated when either library or app resources exist;
- extra library package names are deduplicated, the app package is removed,
  and the rest are ordered lexicographically by their UTF-8 comparison keys.
-/

namespace ParserProofs.AndroidResourceOverlay

abbrev AOBytes := List Nat

inductive AOAppResourceInput where
  | none
  | base
  | overlay
  deriving Repr, DecidableEq

structure AOIndexedPackage where
  key : AOBytes
  index : Nat
  deriving Repr, DecidableEq

instance : BEq AOIndexedPackage where
  beq lhs rhs := lhs.key == rhs.key

structure AOPlan where
  resourceInputOrder : List Nat
  appResourceInput : AOAppResourceInput
  generatesR : Bool
  extraPackageIndices : List Nat
  deriving Repr, DecidableEq

/-- Library compile and overlay positions. Maven resolution lists dependents
    before their dependencies, so aapt2 overlays consume the reverse order. -/
def aoReversePositions (count : Nat) : List Nat :=
  (List.range count).reverse

/-- The resource inputs in link order. `count` is the application marker: all
    library positions are below it, so placing it after the reversed library
    positions makes the app the final resource input. -/
def aoResourceInputOrder (count : Nat) (hasAppResources : Bool) : List Nat :=
  aoReversePositions count ++ if hasAppResources then [count] else []

def aoAppResourceInput (libraryCount : Nat) (hasAppResources : Bool) : AOAppResourceInput :=
  if !hasAppResources then
    .none
  else if libraryCount == 0 then
    .base
  else
    .overlay

def aoPackagesWithPositions (libraries : List (Option AOBytes)) : List AOIndexedPackage :=
  libraries.zipIdx.filterMap fun entry => do
    let key ← entry.1
    some ⟨key, entry.2⟩

/-- Non-strict lexicographic ordering of UTF-8 byte values. -/
def aoByteLE : AOBytes → AOBytes → Bool
  | [], _ => true
  | _ :: _, [] => false
  | x :: xs, y :: ys =>
    if x == y then aoByteLE xs ys else x < y

def aoPackageEntryLE (lhs rhs : AOIndexedPackage) : Bool :=
  aoByteLE lhs.key rhs.key

theorem aoByteLE_trans (xs ys zs : AOBytes) :
    aoByteLE xs ys → aoByteLE ys zs → aoByteLE xs zs := by
  induction xs generalizing ys zs with
  | nil => intro _ _; simp [aoByteLE]
  | cons x xs ih =>
    cases ys with
    | nil => intro xy _; simp [aoByteLE] at xy
    | cons y ys =>
      cases zs with
      | nil => intro _ yz; simp [aoByteLE] at yz
      | cons z zs =>
        intro xy yz
        by_cases exy : x = y
        · subst y
          by_cases exz : x = z
          · subst z
            simp [aoByteLE] at xy yz ⊢
            exact ih ys zs xy yz
          · simp [aoByteLE, exz] at yz ⊢
            exact yz
        · have xlt : x < y := by simpa [aoByteLE, exy] using xy
          have xltz : x < z := by
            by_cases eyz : y = z
            · subst z
              exact xlt
            · have ylt : y < z := by simpa [aoByteLE, eyz] using yz
              exact Nat.lt_trans xlt ylt
          have exz : x ≠ z := by omega
          simp [aoByteLE, exz, xltz]

theorem aoByteLE_total (xs ys : AOBytes) : aoByteLE xs ys || aoByteLE ys xs := by
  induction xs generalizing ys with
  | nil => cases ys <;> simp [aoByteLE]
  | cons x xs ih =>
    cases ys with
    | nil => simp [aoByteLE]
    | cons y ys =>
      rw [Bool.or_eq_true]
      by_cases equal : x = y
      · subst y
        have hrec := ih ys
        rw [Bool.or_eq_true] at hrec
        rcases hrec with forward | backward
        · left
          simpa [aoByteLE] using forward
        · right
          simpa [aoByteLE] using backward
      · have lt_or_gt : x < y ∨ y < x := by omega
        rcases lt_or_gt with forward | backward
        · left
          simp [aoByteLE, equal, forward]
        · right
          have ne : y ≠ x := fun h => equal h.symm
          simp [aoByteLE, ne, backward]

def aoSortedPackageEntries (entries : List AOIndexedPackage) : List AOIndexedPackage :=
  entries.mergeSort aoPackageEntryLE

def aoExtraPackageIndices (libraries : List (Option AOBytes)) (appPackage : AOBytes) : List Nat :=
  let deduplicated := (aoPackagesWithPositions libraries).eraseDups
  let withoutApp := deduplicated.filter fun entry => entry.key != appPackage
  (aoSortedPackageEntries withoutApp).map AOIndexedPackage.index

private def aoDedupFastGo (entries : List AOIndexedPackage) (seen : Std.HashSet AOBytes)
    (acc : List AOIndexedPackage) : List AOIndexedPackage :=
  match entries with
  | [] => acc.reverse
  | entry :: rest =>
    if seen.contains entry.key then aoDedupFastGo rest seen acc
    else aoDedupFastGo rest (seen.insert entry.key) (entry :: acc)

private theorem aoDedupFastGo_eq (entries acc : List AOIndexedPackage)
    (seen : Std.HashSet AOBytes)
    (hseen : ∀ k, seen.contains k = acc.any (fun e => e.key == k)) :
    aoDedupFastGo entries seen acc =
      List.eraseDupsBy.loop (fun lhs rhs : AOIndexedPackage => lhs == rhs) entries acc := by
  induction entries generalizing acc seen with
  | nil => simp [aoDedupFastGo, List.eraseDupsBy.loop]
  | cons entry rest ih =>
    rw [aoDedupFastGo, List.eraseDupsBy.loop, hseen entry.key]
    have hbeq : acc.any (fun rhs => entry == rhs) = acc.any (fun e => e.key == entry.key) := by
      apply List.any_congr rfl
      intro e
      change (entry.key == e.key) = (e.key == entry.key)
      exact Bool.eq_iff_iff.mpr ⟨fun h => eq_of_beq h |>.symm |> beq_of_eq, fun h => eq_of_beq h |>.symm |> beq_of_eq⟩
    rw [hbeq]
    cases hdup : acc.any (fun e => e.key == entry.key)
    · simp only [Bool.false_eq_true, ↓reduceIte]
      apply ih
      intro k
      simp [Std.HashSet.contains_insert, hseen k]
    · simp only [↓reduceIte]
      exact ih acc seen hseen

private def aoExtraPackageIndicesFast (libraries : List (Option AOBytes))
    (appPackage : AOBytes) : List Nat :=
  let deduplicated := aoDedupFastGo (aoPackagesWithPositions libraries) {} []
  let withoutApp := deduplicated.filter fun entry => entry.key != appPackage
  (aoSortedPackageEntries withoutApp).map AOIndexedPackage.index

@[csimp] private theorem aoExtraPackageIndices_eq_fast :
    @aoExtraPackageIndices = @aoExtraPackageIndicesFast := by
  funext libraries appPackage
  simp only [aoExtraPackageIndices, aoExtraPackageIndicesFast]
  have hdedup : aoDedupFastGo (aoPackagesWithPositions libraries) {} [] =
      (aoPackagesWithPositions libraries).eraseDups := by
    have h := aoDedupFastGo_eq (aoPackagesWithPositions libraries) [] {} (by simp)
    simpa [List.eraseDups, List.eraseDupsBy] using h
  rw [hdedup]

def aoPlan (libraries : List (Option AOBytes)) (appPackage : AOBytes) (hasAppResources : Bool) : AOPlan :=
  let count := libraries.length
  ⟨aoResourceInputOrder count hasAppResources,
   aoAppResourceInput count hasAppResources,
   count != 0 || hasAppResources,
   aoExtraPackageIndices libraries appPackage⟩

theorem aoResourceInputOrder_app_is_last (count : Nat) :
    (aoResourceInputOrder count true).getLast? = some count := by
  simp [aoResourceInputOrder]

theorem aoResourceInputOrder_without_app_is_reverse (count : Nat) :
    aoResourceInputOrder count false = (List.range count).reverse := by
  simp [aoResourceInputOrder, aoReversePositions]

theorem aoResourceInputOrder_app_length (count : Nat) :
    (aoResourceInputOrder count true).length = count + 1 := by
  simp [aoResourceInputOrder, aoReversePositions]

theorem aoResourceInputOrder_nodup (count : Nat) (hasAppResources : Bool) :
    (aoResourceInputOrder count hasAppResources).Nodup := by
  unfold aoResourceInputOrder aoReversePositions
  have hreverse : (List.range count).reverse.Nodup := by
    rw [List.Nodup, List.pairwise_reverse]
    exact List.nodup_range.imp fun different => Ne.symm different
  cases hasAppResources
  · simpa using hreverse
  · rw [List.Nodup, List.pairwise_append]
    refine ⟨hreverse, by simp, ?_⟩
    intro a aMem b bMem
    simp at bMem
    have bIsApp : b = count := by simpa using bMem
    subst b
    have inRange : a ∈ List.range count := by simpa using aMem
    exact Nat.ne_of_lt (List.mem_range.mp inRange)

theorem aoAppResourceInput_overlay_iff (libraryCount : Nat) (hasAppResources : Bool) :
    aoAppResourceInput libraryCount hasAppResources = .overlay ↔
      hasAppResources = true ∧ libraryCount ≠ 0 := by
  unfold aoAppResourceInput
  cases hasAppResources <;> cases libraryCount <;> simp

theorem aoAppResourceInput_base_iff (libraryCount : Nat) (hasAppResources : Bool) :
    aoAppResourceInput libraryCount hasAppResources = .base ↔
      hasAppResources = true ∧ libraryCount = 0 := by
  unfold aoAppResourceInput
  cases hasAppResources <;> cases libraryCount <;> simp

theorem aoAppResourceInput_none_iff (libraryCount : Nat) (hasAppResources : Bool) :
    aoAppResourceInput libraryCount hasAppResources = .none ↔ hasAppResources = false := by
  unfold aoAppResourceInput
  cases hasAppResources <;> cases libraryCount <;> simp

theorem aoSortedPackageEntries_sorted (entries : List AOIndexedPackage) :
    (aoSortedPackageEntries entries).Pairwise (fun lhs rhs => aoPackageEntryLE lhs rhs = true) := by
  unfold aoSortedPackageEntries
  apply List.pairwise_mergeSort
  · intro lhs mid rhs lhsMid midRhs
    exact aoByteLE_trans lhs.key mid.key rhs.key lhsMid midRhs
  · intro lhs rhs
    exact aoByteLE_total lhs.key rhs.key

theorem aoSortedPackageEntries_perm (entries : List AOIndexedPackage) :
    List.Perm (aoSortedPackageEntries entries) entries := by
  unfold aoSortedPackageEntries
  exact List.mergeSort_perm entries aoPackageEntryLE

end ParserProofs.AndroidResourceOverlay

namespace ParserProofs.AndroidSDKVersion

abbrev AVBytes := List UInt8

def avDot : UInt8 := 0x2E
def avPlus : UInt8 := 0x2B
def avMinus : UInt8 := 0x2D

/-- Split at ASCII dots with Swift's default `split(separator:)` behavior:
empty components are omitted. -/
def avSplitLoop : List UInt8 → List UInt8 → List AVBytes → List AVBytes
  | [], current, reversed =>
    (if current.isEmpty then reversed else current.reverse :: reversed).reverse
  | byte :: rest, current, reversed =>
    if byte == avDot then
      avSplitLoop rest [] (if current.isEmpty then reversed else current.reverse :: reversed)
    else
      avSplitLoop rest (byte :: current) reversed

def avSplit (bytes : AVBytes) : List AVBytes :=
  avSplitLoop bytes [] []

def avIsDigit (byte : UInt8) : Bool :=
  byte.toNat >= 48 && byte.toNat <= 57

def avDigitValue (byte : UInt8) : Nat :=
  byte.toNat - 48

def avUnsignedValue (bytes : List UInt8) : Nat :=
  bytes.foldl (fun value byte => value * 10 + avDigitValue byte) 0

def avValidDigits (bytes : List UInt8) : Bool :=
  !bytes.isEmpty && bytes.all avIsDigit

def avPositiveMagnitudeValid (magnitude : Nat) : Bool :=
  magnitude <= 9223372036854775807

def avNegativeMagnitudeValid (magnitude : Nat) : Bool :=
  magnitude <= 9223372036854775808

/-- Decimal component parsing matching Swift's `Int(component) ?? -1` for the
SDK-version alphabet, including explicit signs and 64-bit overflow rejection. -/
def avParseComponent (bytes : List UInt8) : Int :=
  match bytes with
  | [] => -1
  | sign :: digits =>
    if sign == avPlus || sign == avMinus then
      if avValidDigits digits then
        let magnitude := avUnsignedValue digits
        if sign == avMinus then
          if avNegativeMagnitudeValid magnitude then -(Int.ofNat magnitude) else -1
        else
          if avPositiveMagnitudeValid magnitude then Int.ofNat magnitude else -1
      else
        -1
    else if avValidDigits bytes then
      let magnitude := avUnsignedValue bytes
      if avPositiveMagnitudeValid magnitude then Int.ofNat magnitude else -1
    else
      -1

def avComponents (bytes : AVBytes) : List Int :=
  (avSplit bytes).map avParseComponent

def avStripReversedZeros : List Int → List Int
  | [] => []
  | value :: rest =>
    if value = 0 then avStripReversedZeros rest else value :: rest

def avNormalizeComponents (components : List Int) : List Int :=
  (avStripReversedZeros components.reverse).reverse

def avNormalized (bytes : AVBytes) : List Int :=
  avNormalizeComponents (avComponents bytes)

def avPlatformVersionMatches (lhs rhs : AVBytes) : Bool :=
  lhs == rhs || avNormalized lhs == avNormalized rhs

def avComponentAt (components : List Int) (index : Nat) : Int :=
  components.getD index (-1)

def avCompareComponentsLoop (lhs rhs : List Int) (index : Nat) : Nat → Ordering
  | 0 => .eq
  | fuel + 1 =>
    let lv := avComponentAt lhs index
    let rv := avComponentAt rhs index
    if lv == rv then
      avCompareComponentsLoop lhs rhs (index + 1) fuel
    else if lv < rv then
      .lt
    else
      .gt

def avComponentsOrdering (lhs rhs : List Int) : Ordering :=
  avCompareComponentsLoop lhs rhs 0 (max lhs.length rhs.length)

def avBytesLess : AVBytes → AVBytes → Bool
  | [], [] => false
  | [], _ :: _ => true
  | _ :: _, [] => false
  | left :: leftRest, right :: rightRest =>
    if left == right then
      avBytesLess leftRest rightRest
    else
      left.toNat < right.toNat

/-- Strict ascending version order. Missing and non-numeric components both
use Swift's -1 sentinel; equal component vectors fall back to the original
string's lexicographic order. -/
def avVersionAscending (lhs rhs : AVBytes) : Bool :=
  match avComponentsOrdering (avComponents lhs) (avComponents rhs) with
  | .lt => true
  | .gt => false
  | .eq => avBytesLess lhs rhs

structure BuildToolsCandidate where
  version : AVBytes
  matchesRequested : Bool

inductive BuildToolsPlan where
  | useRequested
  | missingRequested (installed : List Nat)
  | probe (order : List Nat) (fallback : Nat)
  | empty
  deriving DecidableEq

def avBuildToolsPlan (requested : Bool) (candidates : List BuildToolsCandidate) : BuildToolsPlan :=
  if requested && candidates.any (·.matchesRequested) then
    .useRequested
  else
    let order := (candidates.zipIdx.mergeSort fun (lhs, _) (rhs, _) =>
      !avVersionAscending lhs.version rhs.version).map Prod.snd
    if requested then
      .missingRequested order
    else
      match order with
      | [] => .empty
      | newest :: _ => .probe order newest

def avBuildToolsSelection (executable : Option Nat) (fallback : Nat) : Nat :=
  executable.getD fallback

def avBytes (text : String) : AVBytes := text.toUTF8.toList

theorem avNormalizeComponents_appending_zero_is_noop (components : List Int) :
    avNormalizeComponents (components ++ [0]) = avNormalizeComponents components := by
  unfold avNormalizeComponents
  simp [List.reverse_append, avStripReversedZeros]

theorem avPlatform_match_normalizes_trailing_zero :
    avPlatformVersionMatches (avBytes "35") (avBytes "35.0") = true ∧
    avPlatformVersionMatches (avBytes "35.0") (avBytes "35") = true := by
  decide +kernel

theorem avPlatform_match_preserves_significant_digits :
    avPlatformVersionMatches (avBytes "35.1") (avBytes "35") = false ∧
    avPlatformVersionMatches (avBytes "35.0.1") (avBytes "35") = false := by
  decide +kernel

theorem avOrdering_compares_numeric_components_not_width :
    avVersionAscending (avBytes "9.0.0") (avBytes "10.0.0") = true ∧
    avVersionAscending (avBytes "10.0.0") (avBytes "9.0.0") = false := by
  decide +kernel

theorem avOrdering_missing_and_nonnumeric_use_sentinel :
    avVersionAscending (avBytes "35") (avBytes "35.0") = true ∧
    avVersionAscending (avBytes "35.x") (avBytes "35.0") = true ∧
    avVersionAscending (avBytes "35.0") (avBytes "35.x") = false := by
  decide +kernel

theorem avOrdering_numeric_tie_uses_original_spelling :
    avVersionAscending (avBytes "35.0") (avBytes "35.00") = true ∧
    avVersionAscending (avBytes "35.00") (avBytes "35.0") = false ∧
    avVersionAscending (avBytes "35.0") (avBytes "35.0") = false := by
  decide +kernel

theorem avBuildToolsPlan_uses_requested_when_matched
    (candidates : List BuildToolsCandidate) (c : BuildToolsCandidate)
    (hMem : c ∈ candidates) (hMatch : c.matchesRequested = true) :
    avBuildToolsPlan true candidates = .useRequested := by
  have hAny : candidates.any (·.matchesRequested) = true :=
    List.any_eq_true.mpr ⟨c, hMem, hMatch⟩
  simp [avBuildToolsPlan, hAny]

theorem avBuildToolsPlan_missing_requested_when_unmatched
    (candidates : List BuildToolsCandidate)
    (hNone : ∀ c ∈ candidates, c.matchesRequested = false) :
    ∃ order, avBuildToolsPlan true candidates = .missingRequested order := by
  have hAny : candidates.any (·.matchesRequested) = false := by
    cases h : candidates.any (·.matchesRequested) with
    | false => rfl
    | true =>
      rcases List.any_eq_true.mp h with ⟨c, hc, hm⟩
      rw [hNone c hc] at hm
      contradiction
  simp only [avBuildToolsPlan, Bool.true_and, hAny, Bool.false_eq_true, ↓reduceIte]
  exact ⟨_, rfl⟩

theorem avBuildToolsPlan_empty_candidates :
    avBuildToolsPlan false [] = .empty ∧
    avBuildToolsPlan true [] = .missingRequested [] := by
  simp [avBuildToolsPlan]

theorem avBuildToolsPlan_probes_when_unrequested_nonempty
    (candidates : List BuildToolsCandidate) (hNonEmpty : candidates ≠ []) :
    ∃ order newest, avBuildToolsPlan false candidates = .probe order newest ∧ order.head? = some newest := by
  unfold avBuildToolsPlan
  simp only [Bool.false_and, Bool.false_eq_true, ↓reduceIte]
  generalize hOrd :
    List.map Prod.snd (List.mergeSort candidates.zipIdx fun x1 x2 => !avVersionAscending x1.1.version x2.1.version) = order
  cases order with
  | nil =>
    exfalso
    have hLen : (List.map Prod.snd (List.mergeSort candidates.zipIdx fun x1 x2 =>
        !avVersionAscending x1.1.version x2.1.version)).length = candidates.length := by
      simp [List.length_mergeSort]
    rw [hOrd] at hLen
    exact hNonEmpty (List.eq_nil_of_length_eq_zero hLen.symm)
  | cons newest rest =>
    exact ⟨newest :: rest, newest, rfl, rfl⟩

theorem avBuildToolsSelection_prefers_executable (executable fallback : Nat) :
    avBuildToolsSelection (some executable) fallback = executable := rfl

theorem avBuildToolsSelection_uses_fallback_without_executable (fallback : Nat) :
    avBuildToolsSelection none fallback = fallback := rfl

end ParserProofs.AndroidSDKVersion

namespace ParserProofs.AndroidSDKPlatform

open ParserProofs.AndroidSDKVersion

inductive Selection where
  | empty
  | selected (index : Nat)
  | requestedMissing (installed : List Nat)
  deriving DecidableEq

def select (versions : List AVBytes) (requested : Option AVBytes) : Selection :=
  let indexed := versions.zipIdx
  match requested with
  | some version =>
    match indexed.find? (fun candidate => avPlatformVersionMatches candidate.1 version) with
    | some candidate => .selected candidate.2
    | none =>
      let installed := indexed.mergeSort (fun left right => !avVersionAscending left.1 right.1)
      .requestedMissing (installed.map Prod.snd)
  | none =>
    match indexed with
    | [] => .empty
    | first :: rest =>
      let latest := rest.foldl (fun best candidate =>
        if avVersionAscending best.1 candidate.1 then candidate else best) first
      .selected latest.2

theorem explicit_selection_uses_first_normalized_match :
    select (["34", "35.0", "35"].map avBytes) (some (avBytes "35")) = .selected 1 ∧
    select (["34", "35", "35.0"].map avBytes) (some (avBytes "35.0")) = .selected 1 := by
  decide +kernel

theorem automatic_selection_keeps_first_maximum :
    select (["9", "10.00", "10", "10.0", "10.00"].map avBytes) none = .selected 1 := by
  decide +kernel

theorem missing_platform_lists_installed_in_descending_order :
    select (["9", "10.0", "10.x", "10.00", "10"].map avBytes) (some (avBytes "99")) =
      .requestedMissing [3, 1, 2, 4, 0] := by
  have h1 : List.find? (fun candidate : AVBytes × Nat => avPlatformVersionMatches candidate.1 (avBytes "99"))
      [(avBytes "9", 0), (avBytes "10.0", 1), (avBytes "10.x", 2), (avBytes "10.00", 3), (avBytes "10", 4)] = none := by
    decide +kernel
  have h2 : avVersionAscending (avBytes "9") (avBytes "10.0") = true := by decide +kernel
  have h3 : avVersionAscending (avBytes "10.00") (avBytes "10") = false := by decide +kernel
  have h4 : avVersionAscending (avBytes "10.0") (avBytes "10.x") = false := by decide +kernel
  have h5 : avVersionAscending (avBytes "9") (avBytes "10.x") = true := by decide +kernel
  have h6 : avVersionAscending (avBytes "10.0") (avBytes "10.00") = true := by decide +kernel
  have h7 : avVersionAscending (avBytes "10.0") (avBytes "10") = false := by decide +kernel
  have h8 : avVersionAscending (avBytes "10.x") (avBytes "10") = false := by decide +kernel
  have h9 : avVersionAscending (avBytes "9") (avBytes "10") = true := by decide +kernel
  simp [select, h1, List.mergeSort, h2, h3, h4, h5, h6, h7, h8, h9]

theorem empty_selection (requested : AVBytes) :
    select [] none = .empty ∧ select [] (some requested) = .requestedMissing [] := by
  simp [select]

end ParserProofs.AndroidSDKPlatform

namespace ParserProofs.AndroidXMLAttributeOrder

inductive Rank where
  | namespaceDeclaration
  | manifestIdentity
  | other
  deriving DecidableEq

def rank (name : List UInt8) : Rank :=
  if "xmlns".toUTF8.data.toList.isPrefixOf name then .namespaceDeclaration
  else if name == "package".toUTF8.data.toList || name == "android:name".toUTF8.data.toList then
    .manifestIdentity
  else .other

def groupByRank (entries : List (Rank × α)) : List (Rank × α) :=
  entries.filter (fun e => decide (e.1 = .namespaceDeclaration)) ++
    entries.filter (fun e => decide (e.1 = .manifestIdentity)) ++
    entries.filter (fun e => decide (e.1 = .other))

def orderedIndices (names : List (List UInt8)) : List Nat :=
  (groupByRank (names.zipIdx.map fun (name, index) => (rank name, index))).map Prod.snd

theorem groupByRank_preservesTies (entries : List (Rank × α)) (r : Rank) :
    (groupByRank entries).filter (fun e => decide (e.1 = r)) =
      entries.filter (fun e => decide (e.1 = r)) := by
  have intersect (a b : Rank) :
      (fun e : Rank × α => decide (e.1 = a) && decide (e.1 = b)) =
        if a = b then (fun e => decide (e.1 = a)) else (fun _ => false) := by
    funext e
    rcases e with ⟨rank, value⟩
    cases a <;> cases b <;> cases rank <;> rfl
  have empty : entries.filter (fun _ => false) = [] := by simp
  simp only [groupByRank, List.filter_append, List.filter_filter, intersect]
  cases r <;> simp [empty]

theorem groupByRank_perm (entries : List (Rank × α)) : List.Perm (groupByRank entries) entries := by
  induction entries with
  | nil => simp [groupByRank]
  | cons entry entries ih =>
    rcases entry with ⟨r, value⟩
    cases r <;> simp [groupByRank] at ih ⊢
    · exact ih
    · exact List.perm_middle.trans (ih.cons _)
    · rw [← List.append_assoc]
      apply List.perm_middle.trans
      simpa only [List.append_assoc, List.perm_cons] using ih

theorem orderedIndices_perm (names : List (List UInt8)) :
    List.Perm (orderedIndices names) (names.zipIdx.map Prod.snd) := by
  simpa [orderedIndices, List.map_map, Function.comp_def] using
    (groupByRank_perm (names.zipIdx.map fun (name, index) => (rank name, index))).map Prod.snd

end ParserProofs.AndroidXMLAttributeOrder

namespace ParserProofs.AndroidXMLEscape

private def appendEscapedByte (output : ByteArray) (byte : UInt8) : ByteArray :=
  if byte = '&'.toUInt8 then output ++ "&amp;".toUTF8
  else if byte = '<'.toUInt8 then output ++ "&lt;".toUTF8
  else if byte = '>'.toUInt8 then output ++ "&gt;".toUTF8
  else if byte = '"'.toUInt8 then output ++ "&quot;".toUTF8
  else output.push byte

theorem appendEscapedByte_preservesOtherBytes (output : ByteArray) (byte : UInt8)
    (amp : byte ≠ '&'.toUInt8) (lt : byte ≠ '<'.toUInt8)
    (gt : byte ≠ '>'.toUInt8) (quot : byte ≠ '"'.toUInt8) :
    appendEscapedByte output byte = output.push byte := by
  simp [appendEscapedByte, amp, lt, gt, quot]

def escape (input : ByteArray) : ByteArray :=
  input.foldl appendEscapedByte (ByteArray.emptyWithCapacity input.size)

end ParserProofs.AndroidXMLEscape

namespace ParserProofs.AndroidXMLSerialization

def utf8 (text : String) : List UInt8 := text.toUTF8.data.toList

abbrev XMLAttribute := List UInt8 × List UInt8

inductive XMLEvent where
  | start (depth : Nat) (name : List UInt8) (attributes : List XMLAttribute)
      (text : List UInt8) (childCount : Nat)
  | end (depth : Nat) (name : List UInt8)
  deriving Repr, BEq, DecidableEq

def escapeBytes : List UInt8 → List UInt8
  | [] => []
  | byte :: rest =>
    let escaped :=
      if byte == 38 then utf8 "&amp;"
      else if byte == 60 then utf8 "&lt;"
      else if byte == 62 then utf8 "&gt;"
      else if byte == 34 then utf8 "&quot;"
      else [byte]
    escaped ++ escapeBytes rest

def isXMLWhitespace (char : Char) : Bool :=
  let value := char.toNat
  (value >= 9 && value <= 13) || value == 32 || value == 133 || value == 160 ||
    value == 5760 || (value >= 8192 && value <= 8202) || value == 8232 ||
    value == 8233 || value == 8239 || value == 8287 || value == 12288 || value == 8203

def trimChars (chars : List Char) : List Char :=
  let withoutLeading := chars.dropWhile isXMLWhitespace
  (withoutLeading.reverse.dropWhile isXMLWhitespace).reverse

def trimUTF8 (bytes : List UInt8) : List UInt8 :=
  match String.fromUTF8? bytes.toByteArray with
  | some text => (String.ofList (trimChars text.toList)).toUTF8.data.toList
  | none => bytes

def indentBytes (depth : Nat) : List UInt8 :=
  List.replicate (depth * 4) 32

def attributeBytes (attributes : List XMLAttribute) : List UInt8 :=
  attributes.flatMap fun pair =>
    [32] ++ pair.1 ++ [61, 34] ++ escapeBytes pair.2 ++ [34]

def closeBytes (name : List UInt8) : List UInt8 :=
  utf8 "</" ++ name ++ utf8 ">\n"


def eventBytes : XMLEvent → List UInt8
  | .start depth name attributes text childCount =>
    let trimmed := trimUTF8 text
    indentBytes depth ++ [60] ++ name ++ attributeBytes attributes ++
      if childCount == 0 && trimmed == [] then
        utf8 " />\n"
      else
        [62] ++ escapeBytes trimmed ++
          if childCount == 0 then
            closeBytes name
          else
            [10]
  | .end depth name => indentBytes depth ++ closeBytes name

def documentPrefix : List UInt8 :=
  utf8 "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"

def serializeEvents (events : List XMLEvent) : List UInt8 :=
  documentPrefix ++ events.flatMap eventBytes

theorem escapeBytes_append (a b : List UInt8) :
    escapeBytes (a ++ b) = escapeBytes a ++ escapeBytes b := by
  induction a with
  | nil => rfl
  | cons byte rest ih =>
    simp [escapeBytes, ih, List.append_assoc]

theorem escapeBytes_specials (rest : List UInt8) :
    escapeBytes (38 :: rest) = utf8 "&amp;" ++ escapeBytes rest ∧
    escapeBytes (60 :: rest) = utf8 "&lt;" ++ escapeBytes rest ∧
    escapeBytes (62 :: rest) = utf8 "&gt;" ++ escapeBytes rest ∧
    escapeBytes (34 :: rest) = utf8 "&quot;" ++ escapeBytes rest := by
  simp [escapeBytes]

theorem escapeBytes_passthrough (byte : UInt8) (rest : List UInt8)
    (hAmp : byte ≠ 38) (hLt : byte ≠ 60) (hGt : byte ≠ 62) (hQuot : byte ≠ 34) :
    escapeBytes (byte :: rest) = byte :: escapeBytes rest := by
  simp [escapeBytes, hAmp, hLt, hGt, hQuot]

theorem eventBytes_self_closing
    (depth : Nat) (name : List UInt8) (attributes : List XMLAttribute) (text : List UInt8)
    (hEmpty : trimUTF8 text = []) :
    eventBytes (.start depth name attributes text 0) =
      indentBytes depth ++ [60] ++ name ++ attributeBytes attributes ++ utf8 " />\n" := by
  simp [eventBytes, hEmpty]

theorem eventBytes_leaf_with_text
    (depth : Nat) (name : List UInt8) (attributes : List XMLAttribute) (text : List UInt8)
    (hNonEmpty : trimUTF8 text ≠ []) :
    eventBytes (.start depth name attributes text 0) =
      indentBytes depth ++ [60] ++ name ++ attributeBytes attributes ++
        [62] ++ escapeBytes (trimUTF8 text) ++ closeBytes name := by
  simp [eventBytes, hNonEmpty]

theorem eventBytes_container_start
    (depth : Nat) (name : List UInt8) (attributes : List XMLAttribute) (text : List UInt8)
    (childCount : Nat) (hChildren : childCount ≠ 0) :
    eventBytes (.start depth name attributes text childCount) =
      indentBytes depth ++ [60] ++ name ++ attributeBytes attributes ++
        [62] ++ escapeBytes (trimUTF8 text) ++ [10] := by
  simp [eventBytes, hChildren]

theorem indentBytes_length (depth : Nat) :
    (indentBytes depth).length = depth * 4 := by
  simp [indentBytes]

theorem attributeBytes_append (a b : List XMLAttribute) :
    attributeBytes (a ++ b) = attributeBytes a ++ attributeBytes b := by
  simp [attributeBytes, List.flatMap_append]

private theorem dropWhile_append_of_all {α : Type} (p : α → Bool) (ws rest : List α)
    (hAll : ∀ w ∈ ws, p w = true) :
    (ws ++ rest).dropWhile p = rest.dropWhile p := by
  induction ws with
  | nil => rfl
  | cons w tail ih =>
    have hw : p w = true := hAll w (by simp)
    have hTail : ∀ x ∈ tail, p x = true := fun x hx => hAll x (by simp [hx])
    simp [hw, ih hTail]

theorem trimChars_drops_surrounding_whitespace
    (wsL wsR : List Char) (c : Char)
    (hL : ∀ w ∈ wsL, isXMLWhitespace w = true)
    (hR : ∀ w ∈ wsR, isXMLWhitespace w = true)
    (hC : isXMLWhitespace c = false) :
    trimChars (wsL ++ [c] ++ wsR) = [c] := by
  unfold trimChars
  have hAssoc : wsL ++ [c] ++ wsR = wsL ++ (c :: wsR) := by simp
  rw [hAssoc, dropWhile_append_of_all isXMLWhitespace wsL (c :: wsR) hL]
  simp only [List.dropWhile, hC, List.reverse_cons]
  have hRevR : ∀ w ∈ wsR.reverse, isXMLWhitespace w = true := fun w hw => hR w (List.mem_reverse.mp hw)
  rw [dropWhile_append_of_all isXMLWhitespace wsR.reverse [c] hRevR]
  simp [List.dropWhile, hC]

end ParserProofs.AndroidXMLSerialization
