import Std.Data.HashMap
import Std.Data.HashSet
import ParserProofs.UnicodeCanonicalNormalization
import ParserProofs.UnicodeCaseMapping
import ParserProofs.UnicodeGrapheme

set_option warningAsError true

namespace ParserProofs.MavenDependencyTraversal

structure Request where
  version : UInt64
  strict : Bool := false
  deriving Inhabited

structure Edge where
  moduleID : UInt64
  request : Request

structure Descriptor where
  constraints : Array Edge
  dependencies : Array Edge

structure Traversal where
  excluded : Std.HashSet UInt64
  order : Array UInt64 := #[]
  requests : Std.HashMap UInt64 (List Request) := {}
  pendingConstraints : Std.HashMap UInt64 (List Request) := {}

def request (state : Traversal) (edge : Edge) : Traversal :=
  if state.excluded.contains edge.moduleID then state
  else
    match state.requests[edge.moduleID]? with
    | some requests =>
      { state with requests := state.requests.insert edge.moduleID (edge.request :: requests) }
    | none =>
      let pending := state.pendingConstraints[edge.moduleID]?.getD []
      { state with
        order := state.order.push edge.moduleID
        requests := state.requests.insert edge.moduleID (pending ++ [edge.request])
        pendingConstraints := state.pendingConstraints.erase edge.moduleID }

def constrain (state : Traversal) (edge : Edge) : Traversal :=
  let constraint := { edge.request with strict := false }
  match state.requests[edge.moduleID]? with
  | some requests =>
    { state with requests := state.requests.insert edge.moduleID (constraint :: requests) }
  | none =>
    let pending := state.pendingConstraints[edge.moduleID]?.getD []
    { state with pendingConstraints := state.pendingConstraints.insert edge.moduleID (constraint :: pending) }

def requestsFor (state : Traversal) (moduleID : UInt64) : List Request :=
  (state.requests[moduleID]?.getD []).reverse

def applyDescriptor (state : Traversal) (result : Option Descriptor) : Traversal :=
  match result with
  | none => state
  | some descriptor =>
    descriptor.dependencies.foldl request (descriptor.constraints.foldl constrain state)

def traverse (excluded : Std.HashSet UInt64) (roots : Array Edge)
    (load : UInt64 → List Request → IO (Option Descriptor)) : IO Traversal := do
  let mut state := roots.foldl request { excluded }
  let mut index := 0
  while index < state.order.size do
    let moduleID := state.order[index]!
    index := index + 1
    let result ← load moduleID (requestsFor state moduleID)
    state := applyDescriptor state result
  return state

theorem excluded_request (state : Traversal) (edge : Edge)
    (excluded : state.excluded.contains edge.moduleID = true) :
    request state edge = state := by
  simp [request, excluded]

theorem known_request_keeps_order (state : Traversal) (edge : Edge) (requests : List Request)
    (known : state.requests[edge.moduleID]? = some requests) :
    (request state edge).order = state.order := by
  by_cases excluded : state.excluded.contains edge.moduleID = true <;>
    simp [request, excluded, known]

theorem constraint_keeps_order (state : Traversal) (edge : Edge) :
    (constrain state edge).order = state.order := by
  unfold constrain
  split <;> rfl

end ParserProofs.MavenDependencyTraversal

namespace ParserProofs.MavenManagedVersions

abbrev MVBytes := List UInt8
abbrev MVModule := MVBytes × MVBytes
abbrev MVEntry := MVModule × MVBytes
abbrev MVEntries := List MVEntry
abbrev MVBoms := List MVEntries

def mvLookup (module : MVModule) : MVEntries → Option MVBytes
  | [] => none
  | (key, value) :: rest =>
    if key == module then some value else mvLookup module rest

/-- Insert one entry, replacing an earlier entry for the same module.  Later
    explicit declarations therefore win inside one POM as well as over the parent. -/
def mvUpsert (entries : MVEntries) (entry : MVEntry) : MVEntries :=
  entry :: entries.filter fun existing => existing.1 != entry.1

def mvExplicitBase (inherited explicit : MVEntries) : MVEntries :=
  explicit.foldl mvUpsert inherited

def mvAddImported (base entries : MVEntries) : MVEntries → MVEntries
  | [] => entries
  | entry :: rest =>
    if (mvLookup entry.1 base).isSome || (mvLookup entry.1 entries).isSome then
      mvAddImported base entries rest
    else
      mvAddImported base (entry :: entries) rest

def mvImportBoms (base : MVEntries) (imported : MVEntries) : MVBoms → MVEntries
  | [] => imported
  | bom :: rest => mvImportBoms base (mvAddImported base imported bom) rest

/-- The first list is inherited parent management, the second is this POM's
    explicit declarations in document order, and the BOM lists are in import order. -/
def mvMerge (inherited explicit : MVEntries) (boms : MVBoms) : MVEntries :=
  let base := mvExplicitBase inherited explicit
  base ++ mvImportBoms base [] boms

theorem mvExplicit_overrides_inherited_and_blocks_bom
    (module : MVModule) (inheritedVersion explicitVersion bomVersion : MVBytes) :
    mvLookup module (mvMerge [(module, inheritedVersion)] [(module, explicitVersion)] [[(module, bomVersion)]]) =
      some explicitVersion := by
  simp [mvMerge, mvImportBoms, mvAddImported, mvExplicitBase, mvUpsert, mvLookup]

theorem mvInherited_without_explicit_blocks_bom
    (module : MVModule) (inheritedVersion bomVersion : MVBytes) :
    mvLookup module (mvMerge [(module, inheritedVersion)] [] [[(module, bomVersion)]]) =
      some inheritedVersion := by
  simp [mvMerge, mvImportBoms, mvAddImported, mvExplicitBase, mvLookup]

theorem mvFirst_imported_bom_wins
    (module : MVModule) (firstVersion secondVersion : MVBytes) :
    mvLookup module (mvMerge [] [] [[(module, firstVersion)], [(module, secondVersion)]]) =
      some firstVersion := by
  simp [mvMerge, mvImportBoms, mvAddImported, mvExplicitBase, mvLookup]

private def mvBytes (text : String) : MVBytes := text.toUTF8.toList
private def mvModule (group artifact : String) : MVModule := (mvBytes group, mvBytes artifact)
private def mvEntry (group artifact version : String) : MVEntry := (mvModule group artifact, mvBytes version)

theorem mvMerge_representative_precedence_order :
    mvLookup (mvModule "g" "m")
      (mvMerge [mvEntry "g" "m" "parent"] [mvEntry "g" "m" "child"]
        [[mvEntry "g" "m" "bom1", mvEntry "g" "bom" "first"], [mvEntry "g" "bom" "second"]]) =
        some (mvBytes "child") ∧
    mvLookup (mvModule "g" "parent-only")
      (mvMerge [mvEntry "g" "parent-only" "parent"] [] [[mvEntry "g" "parent-only" "bom"]]) =
        some (mvBytes "parent") ∧
    mvLookup (mvModule "g" "bom")
      (mvMerge [mvEntry "g" "m" "parent"] [mvEntry "g" "m" "child"]
        [[mvEntry "g" "m" "bom1", mvEntry "g" "bom" "first"], [mvEntry "g" "bom" "second"]]) =
        some (mvBytes "first") := by
  decide +kernel

end ParserProofs.MavenManagedVersions

namespace ParserProofs.MavenPOMExpansion

abbrev MPBytes := List UInt8
abbrev MPProperty := MPBytes × MPBytes

def mpDollar : UInt8 := 0x24
def mpOpenBrace : UInt8 := 0x7B
def mpCloseBrace : UInt8 := 0x7D
def mpMaxSteps : Nat := 8

/-- Finds the first literal `${`. The returned lists are the bytes before the
marker and the bytes after it. -/
def mpFindOpenLoop : List UInt8 → List UInt8 → Option (MPBytes × MPBytes)
  | [], _ => none
  | byte :: rest, reversedPrefix =>
    if byte == mpDollar then
      match rest with
      | [] => none
      | next :: tail =>
        if next == mpOpenBrace then
          some (reversedPrefix.reverse, tail)
        else
          mpFindOpenLoop rest (byte :: reversedPrefix)
    else
      mpFindOpenLoop rest (byte :: reversedPrefix)

def mpFindOpen (bytes : MPBytes) : Option (MPBytes × MPBytes) :=
  mpFindOpenLoop bytes []

/-- Finds the first `}` after an opening marker. The first result component is
the key and the second is the suffix after the close brace. -/
def mpScanCloseLoop : List UInt8 → List UInt8 → Option (MPBytes × MPBytes)
  | [], _ => none
  | byte :: rest, reversedKey =>
    if byte == mpCloseBrace then
      some (reversedKey.reverse, rest)
    else
      mpScanCloseLoop rest (byte :: reversedKey)

def mpScanClose (bytes : MPBytes) : Option (MPBytes × MPBytes) :=
  mpScanCloseLoop bytes []

def mpLookup (key : MPBytes) : List MPProperty → Option MPBytes
  | [] => none
  | entry :: rest =>
    if entry.1 == key then some entry.2 else mpLookup key rest

/-- One expansion step replaces only the first complete, defined `${...}`
placeholder. `none` models Swift's early break for no marker, an unclosed
marker, or an unknown key. -/
def mpExpandStep (text : MPBytes) (properties : List MPProperty) : Option MPBytes := do
  let (beforeOpen, afterOpen) ← mpFindOpen text
  let (key, suffix) ← mpScanClose afterOpen
  let value ← mpLookup key properties
  some (beforeOpen ++ value ++ suffix)

def mpExpandFuel : Nat → MPBytes → List MPProperty → MPBytes
  | 0, text, _ => text
  | fuel + 1, text, properties =>
    match mpExpandStep text properties with
    | some next => mpExpandFuel fuel next properties
    | none => text

def mpExpand (text : MPBytes) (properties : List MPProperty) : MPBytes :=
  mpExpandFuel mpMaxSteps text properties

def mpBytes (text : String) : MPBytes := text.toUTF8.toList
def mpProp (key value : String) : MPProperty := (mpBytes key, mpBytes value)

theorem mpStep_replaces_only_first_placeholder :
    mpExpandStep (mpBytes "a${x}b${y}c") [mpProp "x" "X", mpProp "y" "Y"] =
      some (mpBytes "aXb${y}c") := by
  decide +kernel

theorem mpUnknown_key_stops_before_later_known_key :
    mpExpand (mpBytes "${missing}${x}") [mpProp "x" "X"] = mpBytes "${missing}${x}" := by
  decide +kernel

theorem mpUnclosed_marker_returns_current_text :
    mpExpand (mpBytes "a${x") [mpProp "x" "X"] = mpBytes "a${x" := by
  decide +kernel

theorem mpChain_length_eight_completes_and_length_nine_stops_at_budget :
    mpExpand (mpBytes "${a0}") [
      mpProp "a0" "${a1}", mpProp "a1" "${a2}", mpProp "a2" "${a3}",
      mpProp "a3" "${a4}", mpProp "a4" "${a5}", mpProp "a5" "${a6}",
      mpProp "a6" "${a7}", mpProp "a7" "z"
    ] = mpBytes "z" ∧
    mpExpand (mpBytes "${a0}") [
      mpProp "a0" "${a1}", mpProp "a1" "${a2}", mpProp "a2" "${a3}",
      mpProp "a3" "${a4}", mpProp "a4" "${a5}", mpProp "a5" "${a6}",
      mpProp "a6" "${a7}", mpProp "a7" "${a8}", mpProp "a8" "z"
    ] = mpBytes "${a8}" := by
  decide +kernel

theorem mpSelf_and_mutual_cycles_stop_at_budget :
    mpExpand (mpBytes "${a}") [mpProp "a" "${a}"] = mpBytes "${a}" ∧
    mpExpand (mpBytes "${a}") [mpProp "a" "${b}", mpProp "b" "${a}"] = mpBytes "${a}" := by
  decide +kernel

end ParserProofs.MavenPOMExpansion

namespace ParserProofs.MavenRepositoryFetch

inductive CacheDecision where
  | returnCached
  | returnMissing
  | rejectOffline
  | searchRepositories
  deriving DecidableEq

def decideCache (hasArtifact hasMarker offline : Bool) : CacheDecision :=
  if hasArtifact then .returnCached
  else if hasMarker then .returnMissing
  else if offline then .rejectOffline
  else .searchRepositories

theorem cache_priority (hasMarker offline : Bool) :
    decideCache true hasMarker offline = .returnCached ∧
    decideCache false true offline = .returnMissing ∧
    decideCache false false true = .rejectOffline ∧
    decideCache false false false = .searchRepositories := by
  simp [decideCache]

inductive SearchDecision where
  | tryRepository
  | storeArtifact
  | markMissing
  | returnMissing
  deriving DecidableEq

def decideSearch (found hasNext : Bool) (suffix : String) : SearchDecision :=
  if found then .storeArtifact
  else if hasNext then .tryRepository
  else if suffix == ".module" then .markMissing
  else .returnMissing

theorem download_ends_search (hasNext : Bool) (suffix : String) :
    decideSearch true hasNext suffix = .storeArtifact := by
  simp [decideSearch]

theorem absent_with_repositories_advances (suffix : String) :
    decideSearch false true suffix = .tryRepository := by
  simp [decideSearch]

theorem mark_missing_iff (found hasNext : Bool) (suffix : String) :
    decideSearch found hasNext suffix = .markMissing ↔
      found = false ∧ hasNext = false ∧ suffix = ".module" := by
  cases found <;> cases hasNext <;> simp [decideSearch] <;>
    by_cases h : suffix = ".module" <;> simp [h]

end ParserProofs.MavenRepositoryFetch

namespace ParserProofs.MavenVersion

open ParserProofs.UnicodeCanonicalNormalization
open ParserProofs.UnicodeCaseMapping
open ParserProofs.UnicodeGrapheme

/-- Swift tokenizes the spelling and supplies numeric values or lowercase NFC UTF-8. -/
inductive Part where
  | number (value : Nat)
  | word (key : List UInt8)
  deriving DecidableEq

def qualifierRanks : List (List UInt8 × Nat) :=
  ([("dev", 0), ("rc", 2), ("snapshot", 3), ("final", 4), ("ga", 5),
    ("release", 6), ("sp", 7)] : List (String × Nat)).map
      fun (word, rank) => (word.toUTF8.data.toList, rank)

def qualifierRank (key : List UInt8) : Nat :=
  (qualifierRanks.lookup key).getD 1

def comparePart : Part → Part → Ordering
  | .number left, .number right => compare left right
  | .word left, .word right =>
    (compare (qualifierRank left) (qualifierRank right)).then (compare left right)
  | .word _, .number _ => .lt
  | .number _, .word _ => .gt

def compareExtra : Part → Ordering
  | .number _ => .gt
  | .word _ => .lt

def compareVersion : List Part → List Part → Ordering
  | [], [] => .eq
  | [], right :: _ => (compareExtra right).swap
  | left :: _, [] => compareExtra left
  | left :: leftRest, right :: rightRest =>
    match comparePart left right with
    | .eq => compareVersion leftRest rightRest
    | order => order

structure VersionToken where
  chars : List Char
  isDigit : Bool
  deriving Repr, BEq, DecidableEq

def isAsciiDigitChar (char : Char) : Bool :=
  48 <= char.toNat && char.toNat <= 57

def isSingletonChar (cluster : List Char) (expected : Char) : Bool :=
  cluster == [expected]

def isVersionSeparatorCluster (cluster : List Char) : Bool :=
  isSingletonChar cluster '.' || isSingletonChar cluster '-' ||
    isSingletonChar cluster '_' || isSingletonChar cluster '+'

def clusterIsAsciiDigit (cluster : List Char) : Bool :=
  match cluster with
  | [char] => isAsciiDigitChar char
  | _ => false

def continuesGraphemeCluster (currentRev : List Char) (char : Char) : Bool :=
  if isGraphemeContinuation char.toNat then
    true
  else
    match currentRev with
    | [] => false
    | previous :: _ =>
      if isPrepend previous.toNat then
        true
      else if isZWJ previous.toNat && isExtendedPictographic char.toNat then
        true
      else
        isRegionalIndicator char.toNat && isRegionalIndicator previous.toNat &&
          (currentRev.filter fun item => isRegionalIndicator item.toNat).length % 2 == 1

def prependGraphemeCluster (clustersRev : List (List Char)) (currentRev : List Char) : List (List Char) :=
  if currentRev == [] then clustersRev else currentRev.reverse :: clustersRev

def graphemeClusterLoop : List Char → List Char → List (List Char) → List (List Char)
  | [], currentRev, clustersRev => prependGraphemeCluster clustersRev currentRev
  | char :: rest, currentRev, clustersRev =>
    if currentRev == [] then
      graphemeClusterLoop rest [char] clustersRev
    else if continuesGraphemeCluster currentRev char then
      graphemeClusterLoop rest (char :: currentRev) clustersRev
    else
      graphemeClusterLoop rest [char] (prependGraphemeCluster clustersRev currentRev)

def graphemeClusters (text : String) : List (List Char) :=
  (graphemeClusterLoop text.toList [] []).reverse

def prependVersionToken (tokensRev : List VersionToken) (charsRev : List Char) (isDigit : Bool) : List VersionToken :=
  if charsRev == [] then tokensRev else ⟨charsRev.reverse, isDigit⟩ :: tokensRev

def scanVersionClusters :
    List (List Char) → List Char → Bool → List VersionToken → List VersionToken
  | [], currentRev, isDigit, tokensRev => prependVersionToken tokensRev currentRev isDigit
  | cluster :: rest, currentRev, currentIsDigit, tokensRev =>
    if isVersionSeparatorCluster cluster then
      scanVersionClusters rest [] false (prependVersionToken tokensRev currentRev currentIsDigit)
    else
      let isDigit := clusterIsAsciiDigit cluster
      if currentRev == [] then
        scanVersionClusters rest cluster.reverse isDigit tokensRev
      else if isDigit == currentIsDigit then
        scanVersionClusters rest (cluster.reverse ++ currentRev) currentIsDigit tokensRev
      else
        scanVersionClusters rest cluster.reverse isDigit (prependVersionToken tokensRev currentRev currentIsDigit)

def versionTokens (version : String) : List VersionToken :=
  (scanVersionClusters (graphemeClusters version) [] false []).reverse

def lowerNFCC (chars : List Char) : List Char :=
  normalizeNFCChars (chars.flatMap lowerScalars)

def tokenKeyBytes (chars : List Char) : List UInt8 :=
  (String.ofList (lowerNFCC chars)).toUTF8.data.toList

def intMaxValue : Nat := 9223372036854775807

def asciiDigitValue (char : Char) : Nat :=
  char.toNat - 48

def parseAsciiDigits : List Char → Nat → Option Nat
  | [], value => some value
  | char :: rest, value =>
    let digit := asciiDigitValue char
    if value > (intMaxValue - digit) / 10 then
      none
    else
      parseAsciiDigits rest (value * 10 + digit)

def encodeVersionToken (token : VersionToken) : Part :=
  if token.isDigit then
    match parseAsciiDigits token.chars 0 with
    | some value => .number value
    | none => .word (tokenKeyBytes token.chars)
  else
    .word (tokenKeyBytes token.chars)

def encodeVersion (version : String) : List Part :=
  (versionTokens version).map encodeVersionToken

def encodePartWords : Part → List Nat
  | .number value => [0, value]
  | .word key => key.length :: key.map UInt8.toNat

def encodedVersionWords (version : String) : List Nat :=
  (encodeVersion version).flatMap encodePartWords

theorem empty_and_separator_only_versions_have_no_tokens :
    encodeVersion "" = [] ∧ encodeVersion ".-_+" = [] := by decide +kernel

theorem digit_letter_boundaries_split_tokens :
    encodeVersion "1RC1" = [.number 1, .word "rc".toUTF8.data.toList, .number 1] := by decide +kernel

theorem lowercase_and_nfc_encoding_compose_before_comparison :
    encodeVersion "1-É" = encodeVersion "1-e\u0301" ∧
    encodeVersion "1-Ä" = encodeVersion "1-a\u0308" := by decide +kernel

theorem unicode_case_expansion_and_compatibility_boundaries :
    encodeVersion "1-İ" = encodeVersion "1-i\u0307" ∧
    encodedVersionWords "1-ﬁ" ≠ encodedVersionWords "1-fi" := by decide +kernel

theorem grapheme_cluster_digit_boundary_instance :
    encodeVersion "1️⃣" = [.word "1️⃣".toUTF8.data.toList] := by decide +kernel

theorem non_ascii_utf8_bytes_are_preserved_instance :
    encodeVersion "1-🙂" = [.number 1, .word [0xF0, 0x9F, 0x99, 0x82]] := by decide +kernel

theorem integer_overflow_keeps_word_encoding_instance :
    encodeVersion (String.ofList (List.replicate 25 '9')) =
      [.word (String.ofList (List.replicate 25 '9')).toUTF8.data.toList] := by decide +kernel

end ParserProofs.MavenVersion

namespace ParserProofs.MavenRequests

open ParserProofs.MavenVersion

structure MRRequest where
  parts : List Part
  strict : Bool

private def mrAbsent : MRRequest := { parts := [], strict := false }

private def mrAt (requests : Array MRRequest) (position : Nat) : MRRequest :=
  (requests[position]?).getD mrAbsent

private def mrStrictAt (requests : Array MRRequest) (position : Nat) : Bool :=
  (mrAt requests position).strict

/-- Positions eligible for selection: the strict subsequence when any strict
request exists, otherwise the whole arrival-order request sequence. -/
def mrPoolPositions (requests : Array MRRequest) : List Nat :=
  let positions := List.range requests.size
  if positions.any (mrStrictAt requests) then
    positions.filter (mrStrictAt requests)
  else
    positions

private def mrCompare (requests : Array MRRequest) (left right : Nat) : Ordering :=
  compareVersion (mrAt requests left).parts (mrAt requests right).parts

/-- `position` is the first maximum in the eligible positions: no eligible
request compares greater, and no earlier eligible request is comparison-equal.
Because selection returns positions rather than versions, equal-comparing but
differently spelled coordinates remain distinct. -/
def mrFirstMax (requests : Array MRRequest) (pool : List Nat) (position : Nat) : Bool :=
  pool.contains position &&
    pool.all fun other =>
      mrCompare requests other position != .gt &&
        (if other < position then mrCompare requests other position != .eq else true)

/-- Selects the first position satisfying `mrFirstMax`. The direct specification
is intentional: request lists per module are small, and making the specification
executable keeps the production result tied to the proved predicate. -/
def mrSelect (requests : Array MRRequest) : Option Nat :=
  let pool := mrPoolPositions requests
  pool.find? fun position => mrFirstMax requests pool position

theorem mrSelect_iff (requests : Array MRRequest) (position : Nat) :
    mrSelect requests = some position ↔
      mrFirstMax requests (mrPoolPositions requests) position = true ∧
        ∃ before after, mrPoolPositions requests = before ++ position :: after ∧
          ∀ other ∈ before, mrFirstMax requests (mrPoolPositions requests) other = false := by
  simpa [mrSelect] using
    (List.find?_eq_some_iff_append (xs := mrPoolPositions requests)
      (p := fun candidate => mrFirstMax requests (mrPoolPositions requests) candidate)
      (b := position))

theorem mrSelect_mem_pool {requests : Array MRRequest} {position : Nat}
    (selected : mrSelect requests = some position) :
    position ∈ mrPoolPositions requests := by
  have specification := (mrSelect_iff requests position).mp selected
  obtain ⟨before, after, poolShape, _⟩ := specification.2
  rw [poolShape]
  exact List.mem_append.2 (Or.inr List.mem_cons_self)

private theorem compare_nat_self (a : Nat) : compare a a = .eq := by
  exact Std.ReflOrd.compare_self

private theorem compare_nat_swap (a b : Nat) : compare a b = (compare b a).swap := by
  exact Std.OrientedOrd.eq_swap

private theorem compare_nat_eq_iff (a b : Nat) : compare a b = .eq ↔ a = b := by
  exact Std.LawfulEqOrd.compare_eq_iff_eq

private theorem compare_nat_lt_iff (a b : Nat) : compare a b = .lt ↔ a < b := by
  simp only [compare, compareOfLessAndEq]
  by_cases hlt : a < b
  · simp [hlt]
  · by_cases heq : a = b <;> simp [hlt, heq]

private theorem compare_bytes_self (a : List UInt8) : compare a a = .eq := by
  exact Std.ReflOrd.compare_self

private theorem compare_bytes_swap (a b : List UInt8) : compare a b = (compare b a).swap := by
  exact Std.OrientedOrd.eq_swap

private theorem compare_bytes_eq_iff (a b : List UInt8) : compare a b = .eq ↔ a = b := by
  exact Std.LawfulEqOrd.compare_eq_iff_eq

private theorem compare_bytes_trans_lt (a b c : List UInt8)
    (hab : compare a b = .lt) (hbc : compare b c = .lt) : compare a c = .lt := by
  exact Std.TransCmp.lt_trans hab hbc

private theorem comparePart_self (a : Part) : comparePart a a = .eq := by
  cases a <;> simp [comparePart]

private theorem comparePart_swap (a b : Part) : comparePart a b = (comparePart b a).swap := by
  cases a <;> cases b <;> simp only [comparePart]
  · exact compare_nat_swap _ _
  · rfl
  · rfl
  · rw [compare_nat_swap (qualifierRank _) (qualifierRank _), compare_bytes_swap]
    cases compare (qualifierRank _) (qualifierRank _) <;> rfl

private theorem comparePart_eq_iff (a b : Part) : comparePart a b = .eq ↔ a = b := by
  cases a <;> cases b <;> simp only [comparePart]
  · simp
  · simp
  · simp
  · cases h : compare (qualifierRank _) (qualifierRank _) with
    | lt =>
      simp only [Ordering.then, reduceCtorEq, false_iff, Part.word.injEq]
      intro heq; subst heq; simp at h
    | gt =>
      simp only [Ordering.then, reduceCtorEq, false_iff, Part.word.injEq]
      intro heq; subst heq; simp at h
    | eq =>
      simp [Ordering.then]

private theorem comparePart_trans_lt (a b c : Part)
    (hab : comparePart a b = .lt) (hbc : comparePart b c = .lt) : comparePart a c = .lt := by
  cases a with
  | number na =>
    cases b with
    | number nb =>
      cases c with
      | number nc =>
        simp only [comparePart] at hab hbc ⊢
        exact (compare_nat_lt_iff _ _).mpr
          (Nat.lt_trans ((compare_nat_lt_iff _ _).mp hab) ((compare_nat_lt_iff _ _).mp hbc))
      | word _ => exact absurd hbc (by simp [comparePart])
    | word _ => exact absurd hab (by simp [comparePart])
  | word ka =>
    cases b with
    | number _ =>
      cases c with
      | number _ => rfl
      | word _ => exact absurd hbc (by simp [comparePart])
    | word kb =>
      cases c with
      | number _ => rfl
      | word kc =>
        simp only [comparePart, Ordering.then] at hab hbc ⊢
        cases h1 : compare (qualifierRank ka) (qualifierRank kb) with
        | gt => simp [h1] at hab
        | lt =>
          cases h2 : compare (qualifierRank kb) (qualifierRank kc) with
          | gt => simp [h2] at hbc
          | eq =>
            have heq := (compare_nat_eq_iff _ _).mp h2
            have h13 : compare (qualifierRank ka) (qualifierRank kc) = .lt := by rw [← heq]; exact h1
            simp [h13]
          | lt =>
            have hlt := Nat.lt_trans ((compare_nat_lt_iff _ _).mp h1) ((compare_nat_lt_iff _ _).mp h2)
            rw [(compare_nat_lt_iff _ _).mpr hlt]
        | eq =>
          have heq1 := (compare_nat_eq_iff _ _).mp h1
          simp [h1] at hab
          cases h2 : compare (qualifierRank kb) (qualifierRank kc) with
          | gt => simp [h2] at hbc
          | lt =>
            have h13 : compare (qualifierRank ka) (qualifierRank kc) = .lt := by rw [heq1]; exact h2
            simp [h13]
          | eq =>
            have heq2 := (compare_nat_eq_iff _ _).mp h2
            simp [h2] at hbc
            have h13 : compare (qualifierRank ka) (qualifierRank kc) = .eq := by
              rw [heq1, heq2, compare_nat_self]
            simp only [h13]
            exact compare_bytes_trans_lt ka kb kc hab hbc

private theorem compareVersion_self (a : List Part) : compareVersion a a = .eq := by
  induction a with
  | nil => rfl
  | cons x xs ih => simp [compareVersion, comparePart_self, ih]

private theorem compareVersion_swap (a b : List Part) :
    compareVersion a b = (compareVersion b a).swap := by
  induction a generalizing b with
  | nil =>
    cases b with
    | nil => rfl
    | cons y ys => simp [compareVersion]
  | cons x xs ih =>
    cases b with
    | nil => simp [compareVersion]
    | cons y ys =>
      simp only [compareVersion, comparePart_swap x y]
      cases comparePart y x <;> simp [Ordering.swap, ih ys]

private theorem compareVersion_eq_iff (a b : List Part) : compareVersion a b = .eq ↔ a = b := by
  induction a generalizing b with
  | nil =>
    cases b with
    | nil => simp [compareVersion]
    | cons y ys => cases y <;> simp [compareVersion, compareExtra, Ordering.swap]
  | cons x xs ih =>
    cases b with
    | nil => cases x <;> simp [compareVersion, compareExtra]
    | cons y ys =>
      simp only [compareVersion]
      cases hxy : comparePart x y with
      | lt =>
        have hne : x ≠ y := fun h => by subst h; simp [comparePart_self] at hxy
        simp [hne]
      | gt =>
        have hne : x ≠ y := fun h => by subst h; simp [comparePart_self] at hxy
        simp [hne]
      | eq =>
        have heq := (comparePart_eq_iff x y).mp hxy
        subst heq
        simp [ih ys]

private theorem compareVersion_trans_lt (a b c : List Part)
    (hab : compareVersion a b = .lt) (hbc : compareVersion b c = .lt) :
    compareVersion a c = .lt := by
  induction a generalizing b c with
  | nil =>
    cases b with
    | nil => simp [compareVersion] at hab
    | cons y ys =>
      cases c with
      | nil =>
        cases y <;> simp [compareVersion, compareExtra, Ordering.swap] at hab hbc
      | cons z zs =>
        cases y <;> cases z <;> simp [compareVersion, compareExtra, Ordering.swap, comparePart] at hab hbc ⊢
  | cons x xs ih =>
    cases b with
    | nil =>
      cases c with
      | nil => simp [compareVersion] at hbc
      | cons z zs =>
        cases x <;> cases z <;> simp [compareVersion, compareExtra, Ordering.swap, comparePart] at hab hbc ⊢
    | cons y ys =>
      cases c with
      | nil =>
        cases x <;> cases y <;> simp [compareVersion, compareExtra, comparePart] at hab hbc ⊢
      | cons z zs =>
        simp only [compareVersion] at hab hbc ⊢
        cases h1 : comparePart x y <;> simp [h1] at hab
        · cases h2 : comparePart y z <;> simp [h2] at hbc
          · rw [comparePart_trans_lt x y z h1 h2]
          · have heq := (comparePart_eq_iff y z).mp h2; subst heq; rw [h1]
        · have heq := (comparePart_eq_iff x y).mp h1; subst heq
          cases h2 : comparePart x z <;> simp [h2] at hbc ⊢
          exact ih ys zs hab hbc

private def mrSelectFastGo (requests : Array MRRequest) (best : Nat) : List Nat → Nat
  | [] => best
  | pos :: rest =>
    if mrCompare requests pos best == .gt then
      mrSelectFastGo requests pos rest
    else
      mrSelectFastGo requests best rest

private def mrSelectFast (requests : Array MRRequest) : Option Nat :=
  match mrPoolPositions requests with
  | [] => none
  | first :: rest => some (mrSelectFastGo requests first rest)

private theorem mrSelectFastGo_spec (requests : Array MRRequest)
    (seen rest : List Nat) (best : Nat)
    (hbest_mem : best ∈ seen)
    (hbest_dom : ∀ x ∈ seen, mrCompare requests x best ≠ .gt ∧
      (x < best → mrCompare requests x best ≠ .eq))
    (hinc : (seen ++ rest).Pairwise (· < ·)) :
    let winner := mrSelectFastGo requests best rest
    winner ∈ seen ++ rest ∧
      ∀ x ∈ seen ++ rest, mrCompare requests x winner ≠ .gt ∧
        (x < winner → mrCompare requests x winner ≠ .eq) := by
  induction rest generalizing seen best with
  | nil =>
    exact ⟨by simpa [mrSelectFastGo] using hbest_mem, by simpa [mrSelectFastGo] using hbest_dom⟩
  | cons pos tail ih =>
    simp only [mrSelectFastGo]
    have hsplit : seen ++ pos :: tail = (seen ++ [pos]) ++ tail := by simp [List.append_assoc]
    have hpos_gt : ∀ x ∈ seen, x < pos := by
      have hp := hinc
      rw [List.pairwise_append] at hp
      intro x hx
      exact hp.2.2 x hx pos (by simp)
    have hpos_gt_best : best < pos := hpos_gt best hbest_mem
    by_cases hgt : (mrCompare requests pos best == .gt) = true
    · simp only [hgt, ↓reduceIte]
      have hpos_gt' : mrCompare requests pos best = .gt := eq_of_beq hgt
      have hbest_lt_pos : mrCompare requests best pos = .lt := by
        have := compareVersion_swap (mrAt requests pos).parts (mrAt requests best).parts
        change compareVersion (mrAt requests pos).parts (mrAt requests best).parts = .gt at hpos_gt'
        rw [hpos_gt'] at this
        change compareVersion (mrAt requests best).parts (mrAt requests pos).parts = .lt
        cases hbp : compareVersion (mrAt requests best).parts (mrAt requests pos).parts <;>
          simp [hbp, Ordering.swap] at this ⊢
      have hres := ih (seen ++ [pos]) pos (by simp) (by
        intro x hx
        rcases List.mem_append.mp hx with hxs | hxp
        · have hlt_best := hbest_dom x hxs
          have hxb : mrCompare requests x best ≠ .gt := hlt_best.1
          have hx_lt_pos : mrCompare requests x pos = .lt := by
            cases hc : mrCompare requests x best with
            | lt => exact compareVersion_trans_lt _ _ _ hc hbest_lt_pos
            | eq =>
              have heq := (compareVersion_eq_iff _ _).mp hc
              change compareVersion (mrAt requests x).parts (mrAt requests pos).parts = .lt
              rw [heq]; exact hbest_lt_pos
            | gt => exact absurd hc hxb
          simp [hx_lt_pos]
        · have heq : x = pos := by simpa using hxp
          subst heq
          simp [mrCompare, compareVersion_self]) (by rw [← hsplit]; exact hinc)
      rw [hsplit]
      exact hres
    · simp only [hgt, Bool.false_eq_true, ↓reduceIte]
      have hpos_ngt : mrCompare requests pos best ≠ .gt := fun h => hgt (beq_of_eq h)
      have hres := ih (seen ++ [pos]) best (by simp [hbest_mem]) (by
        intro x hx
        rcases List.mem_append.mp hx with hxs | hxp
        · exact hbest_dom x hxs
        · have heq : x = pos := by simpa using hxp
          subst heq
          exact ⟨hpos_ngt, fun hlt => absurd hlt (by omega)⟩) (by rw [← hsplit]; exact hinc)
      rw [hsplit]
      exact hres

@[csimp] private theorem mrSelect_eq_fast : @mrSelect = @mrSelectFast := by
  funext requests
  symm
  unfold mrSelectFast
  cases hpool : mrPoolPositions requests with
  | nil => simp [mrSelect, hpool]
  | cons first rest =>
    have hpw : (mrPoolPositions requests).Pairwise (· < ·) := by
      unfold mrPoolPositions
      dsimp only
      split
      · exact (List.pairwise_lt_range (n := requests.size)).filter _
      · exact List.pairwise_lt_range (n := requests.size)
    rw [hpool] at hpw
    have hspec := mrSelectFastGo_spec requests [first] rest first (by simp)
      (by intro x hx; have := List.mem_singleton.mp hx; subst this; simp [mrCompare, compareVersion_self])
      hpw
    dsimp only at hspec
    let winner := mrSelectFastGo requests first rest
    have hwin_mem : winner ∈ first :: rest := by simpa [winner] using hspec.1
    have hwin_dom : ∀ x ∈ first :: rest, mrCompare requests x winner ≠ .gt ∧
        (x < winner → mrCompare requests x winner ≠ .eq) := by
      simpa [winner] using hspec.2
    obtain ⟨before, after, hsplit⟩ := List.append_of_mem hwin_mem
    have hfirstmax : mrFirstMax requests (first :: rest) winner = true := by
      simp only [mrFirstMax, Bool.and_eq_true, List.contains_iff_mem, List.all_eq_true, bne_iff_ne]
      refine ⟨hwin_mem, fun other ho => ?_⟩
      have hd := hwin_dom other ho
      refine ⟨hd.1, ?_⟩
      by_cases hlt : other < winner
      · simp [hlt, hd.2 hlt]
      · simp [hlt]
    have hbefore_false : ∀ other ∈ before, mrFirstMax requests (first :: rest) other = false := by
      intro other ho
      have hpw' := hpw
      rw [hsplit, List.pairwise_append] at hpw'
      have hlt : other < winner := hpw'.2.2 other ho winner (by simp)
      have ho_mem : other ∈ first :: rest := by rw [hsplit]; simp [ho]
      have hd := hwin_dom other ho_mem
      have hlt_cmp : mrCompare requests other winner = .lt := by
        cases hc : mrCompare requests other winner with
        | lt => rfl
        | eq => exact absurd hc (hd.2 hlt)
        | gt => exact absurd hc hd.1
      have hgt_cmp : mrCompare requests winner other = .gt := by
        have := compareVersion_swap (mrAt requests other).parts (mrAt requests winner).parts
        change compareVersion (mrAt requests other).parts (mrAt requests winner).parts = .lt at hlt_cmp
        rw [hlt_cmp] at this
        change compareVersion (mrAt requests winner).parts (mrAt requests other).parts = .gt
        cases hwo : compareVersion (mrAt requests winner).parts (mrAt requests other).parts <;>
          simp [hwo, Ordering.swap] at this ⊢
      simp only [mrFirstMax, Bool.and_eq_false_iff, List.all_eq_false]
      right
      refine ⟨winner, hwin_mem, ?_⟩
      simp [hgt_cmp]
    exact ((mrSelect_iff requests winner).mpr ⟨by rw [hpool]; exact hfirstmax,
      before, after, by rw [hpool]; exact hsplit, by rw [hpool]; exact hbefore_false⟩).symm

end ParserProofs.MavenRequests
