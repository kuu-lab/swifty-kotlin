import ParserProofs.FrontendLexer
import ParserProofs.Runtime.ParameterPrefixes
import ParserProofs.Runtime.TokenInput

-- Original module: ParserProofs.ASTDeclarationModifierPrefix
namespace ParserProofs.ASTDeclarationModifierPrefix

inductive TokenClass where
  | other
  | openAngle
  | closeAngle
  | openParen
  | closeParen
  | openBracket
  | closeBracket
  | openBrace
  | closeBrace
  | templateStart
  | templateEnd
  | dot
  | funKeyword
  | classKeyword
  | objectKeyword
  | interfaceKeyword
  | valKeyword
  | varKeyword
  | typealiasKeyword
  deriving DecidableEq, Repr

structure PrefixToken where
  kind : TokenClass := .other
  keyword : Nat := 0
  mappedModifier : Bool := false
  deriving DecidableEq, Repr

structure Depth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  deriving DecidableEq, Repr

def Depth.step (depth : Depth) : TokenClass → Depth
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | _ => depth

def Depth.isTopLevel (depth : Depth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def isDeclarationBoundary : TokenClass → Bool
  | .classKeyword | .objectKeyword | .interfaceKeyword | .valKeyword | .varKeyword | .typealiasKeyword => true
  | _ => false

def nextTopLevelKeywordIsInterface : List PrefixToken → Depth → Bool
  | [], _ => false
  | token :: rest, depth =>
    let depth := depth.step token.kind
    if depth.isTopLevel && token.keyword != 0 then
      token.kind == .interfaceKeyword
    else
      nextTopLevelKeywordIsInterface rest depth

structure ScanState where
  depth : Depth := {}
  seen : List Nat := []
  modifierIndices : List Nat := []
  repeatedIndices : List Nat := []
  targetIndex : Option Nat := none
  deriving DecidableEq, Repr

def insertFunModifier (state : ScanState) (token : PrefixToken) (index : Nat) : ScanState :=
  if state.seen.contains token.keyword then state
  else { state with
    seen := token.keyword :: state.seen,
    modifierIndices := index :: state.modifierIndices }

def insertModifier (state : ScanState) (token : PrefixToken) (index : Nat) (qualified : Bool) : ScanState :=
  if !token.mappedModifier || qualified then state
  else if state.seen.contains token.keyword then
    { state with repeatedIndices := index :: state.repeatedIndices }
  else
    { state with
      seen := token.keyword :: state.seen,
      modifierIndices := index :: state.modifierIndices }

def scanTokens (target : Nat) : List PrefixToken → ScanState → Nat → Bool → ScanState × Nat
  | [], state, index, _ => (state, index)
  | token :: rest, state, index, previousDot =>
    let depth := state.depth.step token.kind
    let atTop := depth.isTopLevel
    let state := { state with depth := depth }
    let state := if atTop && token.keyword != 0 && token.keyword == target && state.targetIndex.isNone then
        { state with targetIndex := some index }
      else state
    if atTop && token.keyword != 0 && token.kind == .funKeyword then
      if target == 0 && nextTopLevelKeywordIsInterface rest depth then
        scanTokens target rest (insertFunModifier state token index) (index + 1) false
      else
        (state, index)
    else if atTop && token.keyword != 0 && isDeclarationBoundary token.kind then
      (state, index)
    else
      let nextDot := match rest with
        | next :: _ => next.kind == .dot
        | [] => false
      let qualified := previousDot || nextDot
      scanTokens target rest (if atTop then insertModifier state token index qualified else state) (index + 1) (token.kind == .dot)

structure ScanResult where
  stopIndex : Nat
  modifierIndices : List Nat
  repeatedIndices : List Nat
  targetIndex : Option Nat
  deriving DecidableEq, Repr

def scan (tokens : List PrefixToken) (target : Nat) : ScanResult :=
  let (state, stopIndex) := scanTokens target tokens {} 0 false
  ⟨stopIndex, state.modifierIndices.reverse, state.repeatedIndices.reverse, state.targetIndex⟩

def decodeClass : Nat → TokenClass
  | 1 => .openAngle
  | 2 => .closeAngle
  | 3 => .openParen
  | 4 => .closeParen
  | 5 => .openBracket
  | 6 => .closeBracket
  | 7 => .openBrace
  | 8 => .closeBrace
  | 9 => .templateStart
  | 10 => .templateEnd
  | 11 => .dot
  | 12 => .funKeyword
  | 13 => .classKeyword
  | 14 => .objectKeyword
  | 15 => .interfaceKeyword
  | 16 => .valKeyword
  | 17 => .varKeyword
  | 18 => .typealiasKeyword
  | _ => .other

def decodeToken (word : Nat) : PrefixToken :=
  ⟨decodeClass (word % 256), (word / 256) % 256, (word / 65536) % 2 == 1⟩

def modifier (kind : TokenClass) (keyword : Nat) : PrefixToken :=
  ⟨kind, keyword, true⟩

def plain (kind : TokenClass) (keyword : Nat := 0) : PrefixToken :=
  ⟨kind, keyword, false⟩

theorem opening_delimiter_is_inside_before_its_token :
    (({} : Depth).step .openParen).isTopLevel = false := rfl

theorem closing_outer_delimiter_returns_to_top_level_before_its_token :
    (({ paren := 1 } : Depth).step .closeParen).isTopLevel = true := rfl

theorem repeat_scan_selects_the_later_duplicate :
    scan [modifier .other 7, modifier .other 7, plain .classKeyword 30] 0 =
      ⟨2, [0], [1], none⟩ := by
  decide

theorem qualified_modifier_keywords_are_not_prefix_modifiers :
    scan [modifier .other 7, plain .dot, modifier .other 8, plain .classKeyword 30] 0 =
      ⟨3, [], [], none⟩ := by
  decide

theorem nested_annotation_tokens_do_not_end_or_enter_the_prefix :
    scan [plain .openParen, modifier .other 7, plain .closeParen, modifier .other 8,
      plain .classKeyword 30] 0 =
      ⟨4, [3], [], none⟩ := by
  decide

theorem fun_interface_inserts_fun_before_the_interface_boundary :
    scan [modifier .other 1, modifier .funKeyword 9, plain .interfaceKeyword 10] 0 =
      ⟨2, [0, 1], [], none⟩ := by
  decide

theorem fun_before_another_keyword_is_a_boundary :
    scan [modifier .other 1, modifier .funKeyword 9, modifier .other 2, plain .interfaceKeyword 10] 0 =
      ⟨1, [0], [], none⟩ := by
  decide

theorem target_matching_precedes_the_declaration_boundary :
    scan [modifier .other 7, plain .classKeyword 30] 30 =
      ⟨1, [0], [], some 1⟩ := by
  decide


theorem target_lookup_does_not_use_the_fun_interface_continuation :
    scan [modifier .other 1, modifier .funKeyword 9, plain .interfaceKeyword 10,
      modifier .other 7] 7 =
      ⟨1, [0], [], none⟩ := by
  decide

theorem tokens_without_keyword_identity_do_not_match_or_stop :
    scan [modifier .other 7, plain .interfaceKeyword 0, modifier .other 8] 30 =
      ⟨3, [0, 2], [], none⟩ := by
  decide

end ParserProofs.ASTDeclarationModifierPrefix

-- Original module: ParserProofs.ASTModifiers
namespace ParserProofs.ASTModifiers

abbrev Modifier := Fin 31

namespace Modifier

-- Codes 0–28 are bit positions in Swift's Modifiers. The two remaining codes
-- represent the val/var keywords, which do not set bits in Modifiers.
def «public» : Modifier := 0
def internal : Modifier := 1
def «private» : Modifier := 2
def «protected» : Modifier := 3
def final : Modifier := 4
def «open» : Modifier := 5
def abstract : Modifier := 6
def sealed : Modifier := 7
def data : Modifier := 8
def inline : Modifier := 10
def crossinline : Modifier := 15
def noinline : Modifier := 16
def vararg : Modifier := 17
def external : Modifier := 18
def expect : Modifier := 19
def actual : Modifier := 20
def value : Modifier := 21
def inner : Modifier := 23
def const : Modifier := 25
def override : Modifier := 26
def funModifier : Modifier := 27
def lateinit : Modifier := 28
def val : Modifier := 29
def var : Modifier := 30

end Modifier

inductive ParameterSite where
  | function
  | inlineFunction
  | primaryParameter
  | primaryProperty
  | secondaryConstructor
  | setter
  deriving DecidableEq

inductive Site where
  | local (isMutable : Bool)
  | localInterface
  | parameter (site : ParameterSite)

inductive DiagnosticKind where
  | repeated
  | localInapplicable
  | immutableLateinit
  | valVar
  | setterVararg
  | inlineOnly
  | abstractProperty
  | parameterInapplicable
  | conflict (partnerIndex : Nat)
  | localInterfaceFunctionInapplicable
  | localInterfaceClassInapplicable
  | localInterfaceInapplicable
  deriving DecidableEq, Repr

structure Diagnostic where
  index : Nat
  kind : DiagnosticKind
  deriving DecidableEq, Repr

abbrev Occurrence := Modifier × Nat

def conflictPairs : List (Modifier × Modifier) := [
  (.private, .«public»), (.private, .internal), (.private, .protected),
  (.«public», .internal), (.«public», .protected), (.internal, .protected),
  (.abstract, .final), (.sealed, .final), (.final, .open), (.sealed, .open), (.sealed, .inner),
  (.data, .inner), (.data, .open), (.data, .abstract), (.data, .sealed), (.data, .value),
  (.inline, .data), (.value, .inline), (.private, .open), (.private, .abstract),
  (.expect, .actual), (.noinline, .crossinline)
]

def conflicts (a b : Modifier) : Bool :=
  conflictPairs.contains (a, b) || conflictPairs.contains (b, a)

theorem conflicts_symmetric (a b : Modifier) : conflicts a b = conflicts b a :=
  Bool.or_comm _ _

theorem conflicts_iff (a b : Modifier) :
    conflicts a b = true ↔ (a, b) ∈ conflictPairs ∨ (b, a) ∈ conflictPairs := by
  simp [conflicts]

def constructorPropertyModifiers : List Modifier := [
  .«public», .private, .internal, .protected, .open, .final, .override,
  .actual, .external, .lateinit, .const
]

def isPropertyMarker (modifier : Modifier) : Bool :=
  modifier == .val || modifier == .var

def isInlineModifier (modifier : Modifier) : Bool :=
  modifier == .noinline || modifier == .crossinline

def acceptsPropertyMarker : ParameterSite → Bool
  | .primaryParameter | .primaryProperty => true
  | _ => false

def localRule (isMutable repeated : Bool) (modifier : Modifier) : Option DiagnosticKind :=
  if repeated then some .repeated
  else if modifier != .lateinit then some .localInapplicable
  else if isMutable then none
  else some .immutableLateinit

def localStep (isMutable : Bool) (state : List Modifier × List Diagnostic)
    (entry : Occurrence) : List Modifier × List Diagnostic :=
  let (seen, diagnostics) := state
  let (modifier, index) := entry
  let repeated := seen.contains modifier
  let seen := if repeated then seen else modifier :: seen
  let diagnostics := match localRule isMutable repeated modifier with
    | none => diagnostics
    | some kind => ⟨index, kind⟩ :: diagnostics
  (seen, diagnostics)

def scanLocals (isMutable : Bool) (entries : List Occurrence) : List Modifier × List Diagnostic :=
  entries.foldl (localStep isMutable) ([], [])

def localPlan (isMutable : Bool) (entries : List Occurrence) : List Diagnostic :=
  (scanLocals isMutable entries).2.reverse

theorem local_append_in_order (isMutable : Bool) (entries : List Occurrence)
    (modifier : Modifier) (index : Nat) :
    localPlan isMutable (entries ++ [(modifier, index)]) =
      localPlan isMutable entries ++
        ((localRule isMutable ((scanLocals isMutable entries).1.contains modifier) modifier).toList.map
          fun kind => ⟨index, kind⟩) := by
  simp only [localPlan, scanLocals, List.foldl_append, List.foldl_cons, List.foldl_nil]
  generalize List.foldl (localStep isMutable) ([], []) entries = state
  rcases state with ⟨seen, diagnostics⟩
  simp only [localStep]
  cases localRule isMutable (seen.contains modifier) modifier <;> simp

structure PrefixScan where
  seen : List Modifier := []
  uniqueReversed : List Occurrence := []
  diagnosticsReversed : List Diagnostic := []

private def scanPrefixStep (site : ParameterSite) (state : PrefixScan) (entry : Occurrence) :
    PrefixScan :=
  let (modifier, index) := entry
  if isPropertyMarker modifier then
    if acceptsPropertyMarker site then state
    else { state with diagnosticsReversed := ⟨index, .valVar⟩ :: state.diagnosticsReversed }
  else if state.seen.contains modifier then
    { state with diagnosticsReversed := ⟨index, .repeated⟩ :: state.diagnosticsReversed }
  else
    { state with seen := modifier :: state.seen, uniqueReversed := entry :: state.uniqueReversed }

def scanPrefix (site : ParameterSite) (entries : List Occurrence) : PrefixScan :=
  entries.foldl (scanPrefixStep site) {}

private def scanPrefixFastGo (site : ParameterSite) :
    List Occurrence → PrefixScan → Nat → PrefixScan
  | [], state, _ => state
  | (modifier, index) :: rest, state, mask =>
    if isPropertyMarker modifier then
      if acceptsPropertyMarker site then
        scanPrefixFastGo site rest state mask
      else
        scanPrefixFastGo site rest
          { state with diagnosticsReversed := ⟨index, .valVar⟩ :: state.diagnosticsReversed } mask
    else if mask.testBit (Fin.val modifier) then
      scanPrefixFastGo site rest
        { state with diagnosticsReversed := ⟨index, .repeated⟩ :: state.diagnosticsReversed } mask
    else
      scanPrefixFastGo site rest
        { state with seen := modifier :: state.seen, uniqueReversed := (modifier, index) :: state.uniqueReversed }
        (mask ||| (1 <<< Fin.val modifier))

private def scanPrefixFast (site : ParameterSite) (entries : List Occurrence) : PrefixScan :=
  scanPrefixFastGo site entries {} 0

private theorem scanPrefixFastGo_eq (site : ParameterSite) (entries : List Occurrence)
    (state : PrefixScan) (mask : Nat)
    (hmask : ∀ m : Modifier, mask.testBit (Fin.val m) = state.seen.contains m) :
    scanPrefixFastGo site entries state mask = entries.foldl (scanPrefixStep site) state := by
  induction entries generalizing state mask with
  | nil => rfl
  | cons entry rest ih =>
    rcases entry with ⟨modifier, index⟩
    simp only [scanPrefixFastGo, List.foldl_cons, scanPrefixStep]
    by_cases hprop : isPropertyMarker modifier = true
    · simp only [hprop, ↓reduceIte]
      by_cases hacc : acceptsPropertyMarker site = true
      · simp only [hacc, ↓reduceIte]
        exact ih state mask hmask
      · simp only [hacc, Bool.false_eq_true, ↓reduceIte]
        exact ih { state with diagnosticsReversed := ⟨index, .valVar⟩ :: state.diagnosticsReversed } mask hmask
    · simp only [hprop, Bool.false_eq_true, ↓reduceIte, hmask modifier]
      by_cases hrep : state.seen.contains modifier = true
      · simp only [hrep, ↓reduceIte]
        exact ih { state with diagnosticsReversed := ⟨index, .repeated⟩ :: state.diagnosticsReversed } mask hmask
      · simp only [hrep, Bool.false_eq_true, ↓reduceIte]
        apply ih
        intro m
        rw [Nat.testBit_or, Nat.shiftLeft_eq, Nat.one_mul, Nat.testBit_two_pow, hmask m]
        by_cases hm : modifier = m
        · subst hm
          simp
        · have hne : Fin.val modifier ≠ Fin.val m := fun hv => hm (Fin.ext hv)
          simp [hne, Ne.symm hm]

@[csimp] private theorem scanPrefix_eq_fast : @scanPrefix = @scanPrefixFast := by
  funext site entries
  symm
  have h0 : ∀ m : Modifier, (0 : Nat).testBit (Fin.val m) = ([] : List Modifier).contains m := by
    intro m
    simp
  exact scanPrefixFastGo_eq site entries {} 0 h0

def isPartner (earlierOnly : Bool) (entry other : Occurrence) : Bool :=
  conflicts entry.1 other.1 && (!earlierOnly || other.2 < entry.2)

def firstPartner (earlierOnly : Bool) (entry : Occurrence) (entries : List Occurrence) :
    Option Occurrence :=
  entries.find? (isPartner earlierOnly entry)

theorem firstPartner_iff (earlierOnly : Bool) (entry : Occurrence) (entries : List Occurrence)
    (partner : Occurrence) :
    firstPartner earlierOnly entry entries = some partner ↔
      isPartner earlierOnly entry partner = true ∧
        ∃ before after, entries = before ++ partner :: after ∧
          ∀ other ∈ before, isPartner earlierOnly entry other = false := by
  simpa [firstPartner] using
    (List.find?_eq_some_iff_append (xs := entries) (p := isPartner earlierOnly entry)
      (b := partner))

theorem earlier_partner_index (entry partner : Occurrence) (entries : List Occurrence)
    (found : firstPartner true entry entries = some partner) :
    partner.2 < entry.2 := by
  have matched := ((firstPartner_iff true entry entries partner).mp found).1
  simp [isPartner] at matched
  exact matched.2

def conflictDiagnostic (entry : Occurrence) (partner : Option Occurrence) : List Diagnostic :=
  match partner with
  | some other => [⟨entry.2, .conflict other.2⟩]
  | none => []

def parameterRules (site : ParameterSite) (entries : List Occurrence)
    (firstInline : Option Occurrence) (entry : Occurrence) : List Diagnostic :=
  let (modifier, index) := entry
  if modifier == .vararg then
    if site == .setter then [⟨index, .setterVararg⟩] else []
  else if isInlineModifier modifier then
    let gate := if site != .inlineFunction && firstInline == some entry
      then [⟨index, .inlineOnly⟩] else []
    gate ++ conflictDiagnostic entry (firstPartner false entry entries)
  else if site == .primaryProperty && constructorPropertyModifiers.contains modifier then
    conflictDiagnostic entry (firstPartner false entry entries)
  else
    let earlier := firstPartner true entry entries
    let applicability := if site == .primaryProperty && modifier == .abstract then
        [⟨index, .abstractProperty⟩]
      else if earlier.isNone then
        [⟨index, .parameterInapplicable⟩]
      else []
    applicability ++ conflictDiagnostic entry earlier

def parameterPlan (site : ParameterSite) (entries : List Occurrence) : List Diagnostic :=
  let scan := scanPrefix site entries
  let unique := scan.uniqueReversed.reverse
  let firstInline := unique.find? (fun entry => isInlineModifier entry.1)
  scan.diagnosticsReversed.reverse ++ unique.flatMap (parameterRules site unique firstInline)

def localInterfaceRule (modifier : Modifier) : Option DiagnosticKind :=
  if [.private, .internal, .protected].contains modifier then some .localInterfaceFunctionInapplicable
  else if modifier == .external then some .localInterfaceClassInapplicable
  else if isPropertyMarker modifier ||
      [.funModifier, .«public», .open, .abstract, .sealed, .expect, .actual].contains modifier then none
  else some .localInterfaceInapplicable

def localInterfacePlan (entries : List Occurrence) : List Diagnostic :=
  entries.filterMap fun (modifier, index) =>
    (localInterfaceRule modifier).map fun kind => ⟨index, kind⟩

theorem localInterfacePlan_append (left right : List Occurrence) :
    localInterfacePlan (left ++ right) =
      localInterfacePlan left ++ localInterfacePlan right :=
  List.filterMap_append

def plan (site : Site) (modifiers : List Modifier) : List Diagnostic :=
  match site with
  | .local isMutable => localPlan isMutable modifiers.zipIdx
  | .localInterface => localInterfacePlan modifiers.zipIdx
  | .parameter site => parameterPlan site modifiers.zipIdx

theorem repeated_local_precedes_applicability (isMutable : Bool) (modifier : Modifier) :
    localRule isMutable true modifier = some .repeated := rfl

theorem no_modifier_conflicts_with_itself (modifier : Modifier) :
    conflicts modifier modifier = false := by
  have h : ∀ n : Fin 31, conflicts n n = false := by decide
  exact h modifier

theorem parameter_prefix_precedes_rules (site : ParameterSite) (entries : List Occurrence) :
    (scanPrefix site entries).diagnosticsReversed.reverse <+: parameterPlan site entries := by
  exact ⟨_, rfl⟩

theorem early_conflict_replaces_inapplicability (site : ParameterSite) (entries : List Occurrence)
    (firstInline : Option Occurrence) (modifier : Modifier) (index : Nat) (partner : Occurrence)
    (notVararg : (modifier == .vararg) = false) (notInline : isInlineModifier modifier = false)
    (notLegal : (site == .primaryProperty && constructorPropertyModifiers.contains modifier) = false)
    (notAbstract : (site == .primaryProperty && modifier == .abstract) = false)
    (earlier : firstPartner true (modifier, index) entries = some partner) :
    parameterRules site entries firstInline (modifier, index) = [⟨index, .conflict partner.2⟩] := by
  unfold parameterRules
  simp only [notVararg, notInline, notLegal, notAbstract, earlier, Bool.false_eq_true,
    ite_false, Option.isNone, List.nil_append, conflictDiagnostic]

theorem inline_gate_precedes_conflict (site : ParameterSite) (entries : List Occurrence)
    (modifier : Modifier) (index : Nat) (partner : Occurrence)
    (notVararg : (modifier == .vararg) = false) (inlineModifier : isInlineModifier modifier = true)
    (nonInlineSite : (site != .inlineFunction) = true)
    (found : firstPartner false (modifier, index) entries = some partner) :
    parameterRules site entries (some (modifier, index)) (modifier, index) =
      [⟨index, .inlineOnly⟩, ⟨index, .conflict partner.2⟩] := by
  simp [parameterRules, notVararg, inlineModifier, nonInlineSite, found, conflictDiagnostic]

end ParserProofs.ASTModifiers

-- Original module: ParserProofs.ConstructorDelegation
namespace ParserProofs.ConstructorDelegation

inductive DelegationKind where
  | omitted
  | thisCall
  | superCall
  deriving DecidableEq

inductive DelegationDiagnostic where
  | none
  | missingSuperclass
  | delegationCycle
  deriving DecidableEq

def hasDelegationCycle (hasPrimarySyntax : Bool) (kinds : List DelegationKind) : Bool :=
  !hasPrimarySyntax && !kinds.isEmpty && kinds.all (fun kind => decide (kind = .thisCall))

def diagnosticFor (hasSuperclass hasCycle : Bool) : DelegationKind → DelegationDiagnostic
  | .omitted => .none
  | .thisCall => if hasCycle then .delegationCycle else .none
  | .superCall => if hasSuperclass then .none else .missingSuperclass

def diagnosticPlan (hasPrimarySyntax hasSuperclass : Bool) (kinds : List DelegationKind) :
    List DelegationDiagnostic :=
  kinds.map (diagnosticFor hasSuperclass (hasDelegationCycle hasPrimarySyntax kinds))

theorem hasDelegationCycle_iff (hasPrimarySyntax : Bool) (kinds : List DelegationKind) :
    hasDelegationCycle hasPrimarySyntax kinds = true ↔
      hasPrimarySyntax = false ∧ kinds ≠ [] ∧ ∀ kind ∈ kinds, kind = .thisCall := by
  simp [hasDelegationCycle, List.all_eq_true, and_assoc]

theorem diagnosticPlan_length (hasPrimarySyntax hasSuperclass : Bool)
    (kinds : List DelegationKind) :
    (diagnosticPlan hasPrimarySyntax hasSuperclass kinds).length = kinds.length := by
  simp [diagnosticPlan]

private theorem missingSuperclass_iff (hasSuperclass hasCycle : Bool) (kind : DelegationKind) :
    diagnosticFor hasSuperclass hasCycle kind = .missingSuperclass ↔
      hasSuperclass = false ∧ kind = .superCall := by
  cases hasSuperclass <;> cases hasCycle <;> cases kind <;> simp [diagnosticFor]

private theorem delegationCycle_iff (hasSuperclass hasCycle : Bool) (kind : DelegationKind) :
    diagnosticFor hasSuperclass hasCycle kind = .delegationCycle ↔
      hasCycle = true ∧ kind = .thisCall := by
  cases hasSuperclass <;> cases hasCycle <;> cases kind <;> simp [diagnosticFor]

theorem missingSuperclass_at_iff (hasPrimarySyntax hasSuperclass : Bool)
    (kinds : List DelegationKind) (index : Nat) (h : index < kinds.length) :
    (diagnosticPlan hasPrimarySyntax hasSuperclass kinds)[index]'(by simpa [diagnosticPlan] using h)
      = .missingSuperclass ↔ hasSuperclass = false ∧ kinds[index] = .superCall := by
  simp only [diagnosticPlan, List.getElem_map, missingSuperclass_iff]

theorem delegationCycle_at_iff (hasPrimarySyntax hasSuperclass : Bool)
    (kinds : List DelegationKind) (index : Nat) (h : index < kinds.length) :
    (diagnosticPlan hasPrimarySyntax hasSuperclass kinds)[index]'(by simpa [diagnosticPlan] using h)
      = .delegationCycle ↔
        hasPrimarySyntax = false ∧ kinds ≠ [] ∧ ∀ kind ∈ kinds, kind = .thisCall := by
  rw [← hasDelegationCycle_iff]
  simp only [diagnosticPlan, List.getElem_map, delegationCycle_iff]
  exact ⟨And.left, fun hc => ⟨hc, ((hasDelegationCycle_iff _ _).mp hc).2.2 _ (List.getElem_mem h)⟩⟩

end ParserProofs.ConstructorDelegation

-- Original module: ParserProofs.ContextParamsScan
/-!
# Context function type parameter scan (KUU-4788)

Models the scanning structure of `parseContextFunctionTypeParams` in
`TypeRefParserCore.swift`: after `context (`, commas at paren-depth 1 and
bracket/brace/paren/angle top level separate the parameter segments, and the
paren-depth-zero close `)` ends the scan. Whether each segment is a valid
type (parsed exactly covering the segment) stays in Swift — the scan decides
only the structural boundaries and the close position.

Token classes:
- 0: other    1: `context` soft keyword    2: `(`    3: `)`    4: `,`
- 5: `[`    6: `]`    7: `{`    8: `}`
- 9: templateExprStart   10: templateExprEnd
- 11: open angle   12: close angle

Output: the list of comma boundary positions (0-based scan indices) plus the
close position; failure when the input ends first or the shape is wrong.
-/

namespace ParserProofs

structure CPState2 where
  depth : Nat
  parenB : Nat
  bracket : Nat
  brace : Nat
  angle : Nat
  /-- comma boundary positions, reversed -/
  commas : List Nat
  /-- scan index of the current segment start -/
  segStart : Nat
  deriving Repr

def CPState2.groupTop (st : CPState2) : Bool :=
  st.parenB == 0 && st.bracket == 0 && st.brace == 0

def CPState2.bracketTop (st : CPState2) : Bool :=
  st.groupTop && st.angle == 0

/-- Bracket depth tracking, applied only at paren-depth 1 like the host. -/
def cpTrack (st : CPState2) (cls : Nat) : CPState2 :=
  match cls with
  | 2 => { st with parenB := st.parenB + 1 }
  | 3 => { st with parenB := st.parenB - 1 }
  | 5 => { st with bracket := st.bracket + 1 }
  | 6 => { st with bracket := st.bracket - 1 }
  | 7 => { st with brace := st.brace + 1 }
  | 8 => { st with brace := st.brace - 1 }
  -- Angles inside grouped annotation expressions are not type-list delimiters.
  | 11 => if st.groupTop then { st with angle := st.angle + 1 } else st
  | 12 => if st.groupTop then { st with angle := st.angle - 1 } else st
  | _ => st

inductive CPResult where
  | failure
  | success (commas : List Nat) (closeIdx : Nat)
  deriving Repr, DecidableEq

/-- Forward scan starting after `context (`. `idx` is the scan index of the
    head token. -/
def cpScanAux : List Nat → Nat → CPState2 → CPResult
  | [], _, _ => .failure
  | c :: rest, idx, st =>
    if c == 2 then
      -- `(` increments depth and is never bracket-tracked (the new depth
      -- exceeds 1 before the host's track step).
      cpScanAux rest (idx + 1) { st with depth := st.depth + 1 }
    else if c == 3 then
      let depth' := st.depth - 1
      if depth' == 0 then
        -- Close paren: a nonempty final segment or one trailing comma
        -- after a prior nonempty segment.
        if st.angle = 0 ∧ (st.segStart < idx ∨ (st.segStart = idx ∧ st.commas ≠ [])) then
          .success st.commas.reverse idx
        else .failure
      else
        -- The host bracket-tracks `)` only when the new depth is 1.
        let st' := if depth' == 1 then cpTrack { st with depth := depth' } 3
                   else { st with depth := depth' }
        cpScanAux rest (idx + 1) st'
    else if c == 4 && st.depth == 1 && st.bracketTop then
      -- Segment boundary: must be non-empty.
      if st.segStart < idx then
        cpScanAux rest (idx + 1) { st with commas := idx :: st.commas, segStart := idx + 1 }
      else .failure
    else
      let st' := if st.depth == 1 then cpTrack st c else st
      cpScanAux rest (idx + 1) st'

/-- Entry point over the full classified token list starting at the
    `context` keyword position (scan indices are list positions). -/
def cpScan (tokens : List Nat) : CPResult :=
  match tokens with
  | 1 :: 2 :: rest =>
    cpScanAux rest 2 { depth := 1, parenB := 0, bracket := 0, brace := 0, angle := 0,
                       commas := [], segStart := 2 }
  | _ => .failure

end ParserProofs

-- Original module: ParserProofs.DeclarationIdentifiers

namespace ParserProofs.DeclarationIdentifiers

private def isStart (byte : UInt8) : Bool :=
  (0x41 ≤ byte && byte ≤ 0x5A) || (0x61 ≤ byte && byte ≤ 0x7A) || byte == 0x5F || 0x80 ≤ byte

private def isPart (byte : UInt8) : Bool :=
  isStart byte || (0x30 ≤ byte && byte ≤ 0x39)

private def isQuotedBody (byte : UInt8) : Bool :=
  byte != BacktickedIdentifier.delimiter && byte != 0x0A

@[inline] private def scanWhile (read : Nat → UInt8) (accept : UInt8 → Bool)
    (position remaining : Nat) : Nat :=
  LexerTrivia.scanRun (fun index => accept (read index)) position remaining

private theorem scanWhileBounds (read : Nat → UInt8) (accept : UInt8 → Bool)
    (position remaining : Nat) :
    position ≤ scanWhile read accept position remaining ∧
      scanWhile read accept position remaining ≤ position + remaining :=
  let spec := LexerTrivia.scanRun_spec (fun index => accept (read index)) position remaining
  ⟨spec.1, spec.2.1⟩

@[specialize] private def collect (read : Nat → UInt8) (size : Nat) (position : Nat) (spans : Array (Nat × Nat)) :
    Array (Nat × Nat) :=
  if position < size then
    let byte := read position
    let next := position + 1
    if byte == BacktickedIdentifier.delimiter then
      let close := scanWhile read isQuotedBody next (size - next)
      if close < size && read close == BacktickedIdentifier.delimiter then
        have := (scanWhileBounds read isQuotedBody (position + 1) (size - (position + 1))).1
        collect read size (close + 1) (spans.push (next, close))
      else
        collect read size next spans
    else if isStart byte then
      let close := scanWhile read isPart next (size - next)
      have := (scanWhileBounds read isPart (position + 1) (size - (position + 1))).1
      collect read size close (spans.push (position, close))
    else
      collect read size next spans
  else spans
termination_by size - position
decreasing_by all_goals (simp_wf; omega)

private theorem collectBounds (read : Nat → UInt8) (size : Nat) (position : Nat) (spans : Array (Nat × Nat))
    (valid : ∀ span ∈ spans, span.1 ≤ span.2 ∧ span.2 ≤ size) :
    ∀ span ∈ collect read size position spans, span.1 ≤ span.2 ∧ span.2 ≤ size := by
  fun_induction collect
  case case1 =>
    rename_i position spans inBounds byte quoted next close closes lower ih
    apply ih
    intro span member
    rw [Array.mem_push] at member
    rcases member with member | rfl
    · exact valid span member
    · simp only [Bool.and_eq_true, decide_eq_true_eq] at closes
      exact ⟨lower, Nat.le_of_lt closes.1⟩
  case case2 =>
    rename_i ih
    exact ih valid
  case case3 =>
    rename_i position spans inBounds byte next unquoted starts close lower ih
    apply ih
    intro span member
    rw [Array.mem_push] at member
    rcases member with member | rfl
    · exact valid span member
    · have upper := (scanWhileBounds read isPart next (size - next)).2
      dsimp [next] at upper
      change position ≤ close ∧ close ≤ size
      dsimp only [close, next] at upper ⊢
      omega
  case case4 =>
    rename_i ih
    exact ih valid
  case case5 => exact valid

@[inline] def scanInput (size : Nat) (read : Nat → UInt8) : Array (Nat × Nat) :=
  collect read size 0 #[]

theorem scanInputBounds (size : Nat) (read : Nat → UInt8) (span : Nat × Nat)
    (member : span ∈ scanInput size read) : span.1 ≤ span.2 ∧ span.2 ≤ size :=
  collectBounds read size 0 #[] (by simp) span member

def scan (bytes : ByteArray) : Array (Nat × Nat) :=
  scanInput bytes.size (fun index => bytes[index]!)

theorem spanBounds (bytes : ByteArray) (span : Nat × Nat) (member : span ∈ scan bytes) :
    span.1 ≤ span.2 ∧ span.2 ≤ bytes.size :=
  scanInputBounds bytes.size (fun index => bytes[index]!) span member

end ParserProofs.DeclarationIdentifiers

-- Original module: ParserProofs.ExplicitTypeArgsScan
/-!
# Explicit type-arguments scan in expressions (KUU-4787)

Models `tryParseExplicitTypeArgs()` in
`BuildASTPhase+ExpressionParserTypeRefs.swift`: after `<`, type references
separated by commas up to the closing `>`. A trailing comma is accepted
(`foo<T,>`), an empty list (`<>`) is rejected, and any failure (EOF,
missing comma, failed type parse) rolls the whole parse back.

Type parsing stays in Swift: the host precomputes, for every token position,
the width a type reference parse would consume there (0 = parse failure),
and the scan consults that oracle.

Input per token: `(class, typeWidth)` with classes
0 = other, 1 = `<`, 2 = `>`, 3 = `,`.
-/

namespace ParserProofs

inductive ETResult where
  | failure
  | success (consumed : Nat) (typePositions : List Nat)
  deriving Repr, DecidableEq

/-- Scan loop after the opening `<`. `cur` is scan-relative; `typePositions`
    accumulates (in reverse) the positions where type parses start. `fuel`
    bounds the iteration; the host passes the token count, which always
    suffices because each iteration consumes at least one token. -/
def etLoop : Nat → List (Nat × Nat) → Nat → Nat → List Nat → ETResult
  | 0, _, _, _, _ => .failure
  | _, [], _, _, _ => .failure
  | fuel + 1, (c, w) :: rest, cur, refs, acc =>
    if c == 2 then
      -- `>`: empty list rejected, otherwise consume and finish.
      if refs == 0 then .failure
      else .success (cur + 1) acc.reverse
    else if refs > 0 && c != 3 then
      -- After at least one type, only `,` or `>` may follow.
      .failure
    else if refs > 0 then
      -- Comma consumed: trailing comma before `>` is accepted.
      match rest with
      | [] => .failure
      | (c2, w2) :: rest2 =>
        if c2 == 2 then .success (cur + 2) acc.reverse
        else
          -- type parse at cur+1 (the token right after the comma)
          if w2 == 0 then .failure
          else etLoop fuel (rest2.drop (w2 - 1)) (cur + 1 + w2) (refs + 1) ((cur + 1) :: acc)
    else
      -- First type parse at cur.
      if w == 0 then .failure
      else etLoop fuel (rest.drop (w - 1)) (cur + w) 1 (cur :: acc)

/-- Entry: input starts at the `<` position. -/
def etScan (tokens : List (Nat × Nat)) : ETResult :=
  match tokens with
  | (1, _) :: rest => etLoop rest.length rest 1 0 []
  | _ => .failure

end ParserProofs

-- Original module: ParserProofs.FunctionParameterBoundaries

set_option warningAsError true

namespace FunctionParameterBoundaries

open TypeArguments.FFI

structure BracketDepth where
  angle : Nat := 0
  paren : Nat := 0
  bracket : Nat := 0
  brace : Nat := 0
  template : Nat := 0
  deriving DecidableEq

def BracketDepth.isAtTopLevel (depth : BracketDepth) : Bool :=
  depth.angle == 0 && depth.paren == 0 && depth.bracket == 0 && depth.brace == 0

def BracketDepth.track (depth : BracketDepth) : Kind → BracketDepth
  | .openAngle => { depth with angle := depth.angle + 1 }
  | .closeAngle => { depth with angle := depth.angle - 1 }
  | .openParen => { depth with paren := depth.paren + 1 }
  | .closeParen => { depth with paren := depth.paren - 1 }
  | .openBracket => { depth with bracket := depth.bracket + 1 }
  | .closeBracket => { depth with bracket := depth.bracket - 1 }
  | .openBrace => { depth with brace := depth.brace + 1 }
  | .closeBrace => { depth with brace := depth.brace - 1 }
  | .templateStart => { depth with template := depth.template + 1 }
  | .templateEnd => { depth with template := depth.template - 1 }
  | _ => depth

structure Boundary where
  separator : Nat
  typeStart : Nat
  hasComma : Bool
  deriving DecidableEq

def parameterTypeStart (input : Input) (segmentStart segmentEnd : Nat)
    (labelColonIndex : Option Nat) : Nat :=
  match labelColonIndex with
  | none => segmentStart
  | some colonIndex =>
    if decide (segmentStart < colonIndex) && decide (colonIndex < segmentEnd) &&
        (input.get (colonIndex - 1)).identifierLike then
      colonIndex + 1
    else segmentStart

def observeLabelColon (input : Input) (index : Nat) (depth : BracketDepth)
    (labelColonIndex : Option Nat) : Option Nat :=
  if depth.isAtTopLevel && (input.get index).kind == .colon && labelColonIndex.isNone then
    some index
  else labelColonIndex

def scanBoundary (input : Input) (segmentStart segmentEnd index : Nat)
    (depth : BracketDepth) (labelColonIndex : Option Nat) : Nat → Boundary
  | 0 => ⟨segmentEnd, parameterTypeStart input segmentStart segmentEnd labelColonIndex, false⟩
  | work + 1 =>
    if index < segmentEnd then
      let token := input.get index
      if depth.isAtTopLevel && token.kind == .comma then
        ⟨index, parameterTypeStart input segmentStart index labelColonIndex, true⟩
      else
        scanBoundary input segmentStart segmentEnd (index + 1) (depth.track token.kind)
          (observeLabelColon input index depth labelColonIndex) work
    else ⟨segmentEnd, parameterTypeStart input segmentStart segmentEnd labelColonIndex, false⟩
termination_by work => work

def nextBoundary (input : Input) (segmentStart segmentEnd : Nat) : Option Boundary :=
  if segmentStart ≤ segmentEnd then
    some (scanBoundary input segmentStart segmentEnd segmentStart {} none (segmentEnd - segmentStart))
  else none

theorem parameterTypeStartBounds (input : Input) (segmentStart segmentEnd : Nat)
    (labelColonIndex : Option Nat) (ordered : segmentStart ≤ segmentEnd) :
    segmentStart ≤ parameterTypeStart input segmentStart segmentEnd labelColonIndex ∧
      parameterTypeStart input segmentStart segmentEnd labelColonIndex ≤ segmentEnd := by
  cases labelColonIndex with
  | none =>
    simp [parameterTypeStart]
    omega
  | some colonIndex =>
    by_cases before : segmentStart < colonIndex
    · by_cases after : colonIndex < segmentEnd
      · by_cases label : (input.get (colonIndex - 1)).identifierLike
        · simp [parameterTypeStart, before, after, label]
          omega
        · simp [parameterTypeStart, before, after, label]
          omega
      · simp [parameterTypeStart, before, after]
        omega
    · simp [parameterTypeStart, before]
      omega

theorem scanBoundaryBounds (startBefore : segmentStart ≤ index) (indexBefore : index ≤ segmentEnd) :
    segmentStart ≤ (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator ∧
      (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator ≤ segmentEnd ∧
      segmentStart ≤ (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).typeStart ∧
      (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).typeStart ≤
        (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator := by
  induction work generalizing index depth labelColonIndex with
  | zero =>
    simp [scanBoundary]
    have typeBounds := parameterTypeStartBounds input segmentStart segmentEnd labelColonIndex (by omega)
    omega
  | succ work ih =>
    by_cases beforeEnd : index < segmentEnd
    · let token := input.get index
      by_cases separator : depth.isAtTopLevel && token.kind == .comma
      · simp [scanBoundary, beforeEnd, separator, token]
        have typeBounds := parameterTypeStartBounds input segmentStart index labelColonIndex (by omega)
        omega
      · simp [scanBoundary, beforeEnd, separator, token]
        have advanced := ih (index := index + 1) (depth := depth.track token.kind)
          (labelColonIndex := observeLabelColon input index depth labelColonIndex) (by omega) (by omega)
        exact advanced
    · have atEnd : index = segmentEnd := by omega
      simp [scanBoundary, atEnd]
      have typeBounds := parameterTypeStartBounds input segmentStart segmentEnd labelColonIndex (by omega)
      omega

theorem nextBoundaryBounds (ordered : segmentStart ≤ segmentEnd)
    (boundary : nextBoundary input segmentStart segmentEnd = some result) :
    segmentStart ≤ result.separator ∧ result.separator ≤ segmentEnd ∧
      segmentStart ≤ result.typeStart ∧ result.typeStart ≤ result.separator := by
  unfold nextBoundary at boundary
  simp only [ite_eq_left ordered, Option.some.injEq] at boundary
  subst result
  exact scanBoundaryBounds (input := input) (by omega) (by omega)

theorem scanBoundaryAdvancesWhenNotSeparator (beforeEnd : index < segmentEnd)
    (notSeparator : (depth.isAtTopLevel && (input.get index).kind == .comma) = false) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex (work + 1) =
      scanBoundary input segmentStart segmentEnd (index + 1) (depth.track (input.get index).kind)
        (observeLabelColon input index depth labelColonIndex) work := by
  simp [scanBoundary, beforeEnd, notSeparator]

theorem scanBoundaryAdvancesPastNestedComma (beforeEnd : index < segmentEnd)
    (nested : depth.isAtTopLevel = false)
    (comma : (input.get index).kind = .comma) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex (work + 1) =
      scanBoundary input segmentStart segmentEnd (index + 1) (depth.track .comma)
        (observeLabelColon input index depth labelColonIndex) work := by
  have notSeparator : (depth.isAtTopLevel && (input.get index).kind == .comma) = false := by
    simp [nested]
  have advanced := scanBoundaryAdvancesWhenNotSeparator
    (input := input) (segmentStart := segmentStart) (segmentEnd := segmentEnd)
    (index := index) (depth := depth) (labelColonIndex := labelColonIndex) (work := work)
    beforeEnd notSeparator
  simpa [comma] using advanced

theorem scanBoundaryStopsAtTopLevelComma (beforeEnd : index < segmentEnd)
    (topLevel : depth.isAtTopLevel = true)
    (comma : (input.get index).kind = .comma) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex (work + 1) =
      ⟨index, parameterTypeStart input segmentStart index labelColonIndex, true⟩ := by
  simp [scanBoundary, beforeEnd, topLevel, comma]

theorem scanBoundaryStopsAtRangeEnd (atEnd : index = segmentEnd) :
    scanBoundary input segmentStart segmentEnd index depth labelColonIndex work =
      ⟨segmentEnd, parameterTypeStart input segmentStart segmentEnd labelColonIndex, false⟩ := by
  subst index
  induction work with
  | zero => simp [scanBoundary]
  | succ work ih => simp [scanBoundary]

theorem scanBoundaryHasCommaExactlyBeforeRangeEnd :
    (scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).hasComma =
      decide ((scanBoundary input segmentStart segmentEnd index depth labelColonIndex work).separator <
        segmentEnd) := by
  induction work generalizing index depth labelColonIndex with
  | zero => simp [scanBoundary]
  | succ work ih =>
    by_cases beforeEnd : index < segmentEnd
    · let token := input.get index
      by_cases separator : depth.isAtTopLevel && token.kind == .comma
      · simp [scanBoundary, beforeEnd, separator, token]
      · simp [scanBoundary, beforeEnd, separator, token]
        exact ih (index := index + 1) (depth := depth.track token.kind)
          (labelColonIndex := observeLabelColon input index depth labelColonIndex)
    · simp [scanBoundary, beforeEnd]

theorem parameterTypeStartAfterLabelColon (labelBefore : segmentStart < colonIndex)
    (colonBeforeEnd : colonIndex < segmentEnd)
    (labelName : (input.get (colonIndex - 1)).identifierLike = true) :
    parameterTypeStart input segmentStart segmentEnd (some colonIndex) = colonIndex + 1 := by
  simp [parameterTypeStart, labelBefore, colonBeforeEnd, labelName]

theorem acceptedCommaMakesProgress (result : Boundary) (segmentStart : Nat)
    (typeStartsInRange : segmentStart ≤ result.typeStart)
    (hasType : result.typeStart < result.separator) (comma : result.hasComma = true) :
    result.hasComma = true ∧ segmentStart < result.separator + 1 := by
  exact ⟨comma, by omega⟩

theorem acceptedTrailingCommaAdvancesWithinRange (result : Boundary) (segmentStart segmentEnd : Nat)
    (typeStartsInRange : segmentStart ≤ result.typeStart)
    (hasType : result.typeStart < result.separator)
    (comma : result.hasComma = true)
    (separatorBeforeEnd : result.separator < segmentEnd) :
    result.hasComma = true ∧ segmentStart < result.separator + 1 ∧ result.separator + 1 ≤ segmentEnd := by
  exact ⟨comma, by omega, by omega⟩

def scanDefaultValueSeparator (input : Input) (segmentEnd index : Nat)
    (depth : BracketDepth) : Nat → Option Nat
  | 0 => none
  | work + 1 =>
    if index < segmentEnd then
      let token := input.get index
      if depth.isAtTopLevel && token.kind == .assign then some index
      else scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track token.kind) work
    else none
termination_by work => work

def defaultValueSeparator (input : Input) (segmentStart segmentEnd : Nat) : Option Nat :=
  if segmentStart ≤ segmentEnd then
    scanDefaultValueSeparator input segmentEnd segmentStart {} (segmentEnd - segmentStart)
  else none

theorem scanDefaultValueSeparatorStopsAtTopLevelAssign
    (beforeEnd : index < segmentEnd)
    (topLevel : depth.isAtTopLevel = true)
    (assign : (input.get index).kind = .assign) :
    scanDefaultValueSeparator input segmentEnd index depth (work + 1) = some index := by
  simp [scanDefaultValueSeparator, beforeEnd, topLevel, assign]

theorem scanDefaultValueSeparatorResumesAfterNestedAssign
    (beforeEnd : index < segmentEnd)
    (nested : depth.isAtTopLevel = false)
    (assign : (input.get index).kind = .assign) :
    scanDefaultValueSeparator input segmentEnd index depth (work + 1) =
      scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track .assign) work := by
  simp [scanDefaultValueSeparator, beforeEnd, nested, assign]

theorem scanDefaultValueSeparatorResumesAfterOtherToken
    (beforeEnd : index < segmentEnd)
    (notSeparator : (depth.isAtTopLevel && (input.get index).kind == .assign) = false) :
    scanDefaultValueSeparator input segmentEnd index depth (work + 1) =
      scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track (input.get index).kind) work := by
  simp [scanDefaultValueSeparator, beforeEnd, notSeparator]

theorem scanDefaultValueSeparatorStopsAtRangeEnd
    (atEnd : index = segmentEnd) :
    scanDefaultValueSeparator input segmentEnd index depth work = none := by
  subst index
  cases work <;> simp [scanDefaultValueSeparator]

theorem scanDefaultValueSeparatorBounds (input : Input) (segmentEnd index : Nat)
    (depth : BracketDepth) (work result : Nat)
    (indexBeforeEnd : index ≤ segmentEnd)
    (hit : scanDefaultValueSeparator input segmentEnd index depth work = some result) :
    index ≤ result ∧ result < segmentEnd := by
  induction work generalizing index depth result with
  | zero => simp [scanDefaultValueSeparator] at hit
  | succ work ih =>
    by_cases beforeEnd : index < segmentEnd
    · let token := input.get index
      by_cases separator : depth.isAtTopLevel && token.kind == .assign
      · simp [scanDefaultValueSeparator, beforeEnd, separator, token] at hit
        cases hit
        omega
      · have restHit :
          scanDefaultValueSeparator input segmentEnd (index + 1) (depth.track token.kind) work = some result := by
          simpa [scanDefaultValueSeparator, beforeEnd, separator, token] using hit
        have restBounds := ih (index := index + 1) (depth := depth.track token.kind)
          (result := result) (by omega) restHit
        omega
    · simp [scanDefaultValueSeparator, beforeEnd] at hit

theorem defaultValueSeparatorHitInRange (ordered : segmentStart ≤ segmentEnd)
    (hit : defaultValueSeparator input segmentStart segmentEnd = some result) :
    segmentStart ≤ result ∧ result < segmentEnd := by
  unfold defaultValueSeparator at hit
  simp only [ite_eq_left ordered] at hit
  exact scanDefaultValueSeparatorBounds input segmentEnd segmentStart {} (segmentEnd - segmentStart)
    result (by omega) hit

end FunctionParameterBoundaries

-- Original module: ParserProofs.PrimaryConstructorHeader

namespace ParserProofs.PrimaryConstructorHeader

open TypeArguments.FFI

structure AnnotationRange where
  start : Nat
  nameStart : Nat
  nameEnd : Nat
  argumentsStart : Nat
  endIndex : Nat
  deriving DecidableEq, Repr

structure Scan where
  stopIndex : Nat
  modifiers : List Nat
  annotations : List AnnotationRange
  deriving DecidableEq, Repr

-- An unclosed argument to the annotation's name leaves the opening `<` for the header scan.
def closedAngleEnd (input : Input) (index : Nat) (angles : Int) (depth : GroupDepth) :
    Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    match angleStep (input.get index).kind angles depth with
    | .eof => none
    | .closed => some (index + 1)
    | .advance angles depth => closedAngleEnd input (index + 1) angles depth fuel

def annotationRange (input : Input) (index : Nat) : Option AnnotationRange := do
  let nameStart := annotationName input (index + 1)
  if !(input.get nameStart).identifierLike then none else
    let nameEnd := endOfAnnotationName input nameStart
    let argumentsStart := if (input.get nameEnd).kind == .openAngle then
        (closedAngleEnd input nameEnd 0 {} (input.count - nameEnd)).getD nameEnd
      else nameEnd
    let endIndex := if (input.get argumentsStart).kind == .openParen then
        offsetPastParens input argumentsStart none
      else argumentsStart
    some ⟨index, nameStart, nameEnd, argumentsStart, endIndex⟩

structure Depth where
  angles : Nat := 0
  groups : GroupDepth := {}

def Depth.isTopLevel (depth : Depth) : Bool :=
  depth.angles == 0 && depth.groups.paren == 0 && depth.groups.bracket == 0 && depth.groups.brace == 0

def Depth.step (depth : Depth) (kind : Kind) : Depth :=
  match kind with
  | .openAngle => { depth with angles := depth.angles + 1 }
  | .closeAngle => { depth with angles := depth.angles - 1 }
  | _ => { depth with groups := depth.groups.step kind }

def stopsHeader (kind : Kind) : Bool :=
  kind == .constructorKeyword || kind == .openParen || kind == .colon || kind == .openBrace

def scanHeader (input : Input) (index : Nat) (depth : Depth)
    (modifiers : List Nat) (annotations : List AnnotationRange) : Nat → Scan
  | 0 => ⟨index, modifiers.reverse, annotations.reverse⟩
  | fuel + 1 =>
    if index >= input.count then ⟨index, modifiers.reverse, annotations.reverse⟩ else
      let kind := (input.get index).kind
      if !depth.isTopLevel then
        scanHeader input (index + 1) (depth.step kind) modifiers annotations fuel
      else if stopsHeader kind then ⟨index, modifiers.reverse, annotations.reverse⟩
      else if kind == .at then
        match annotationRange input index with
        | some range => scanHeader input range.endIndex depth modifiers (range :: annotations) fuel
        | none => scanHeader input (index + 1) depth modifiers annotations fuel
      else
        let modifiers := if kind == .modifier then index :: modifiers else modifiers
        scanHeader input (index + 1) (depth.step kind) modifiers annotations fuel

def scanAfterClass (input : Input) (index : Nat) : Nat → Scan
  | 0 => ⟨index, [], []⟩
  | fuel + 1 =>
    let kind := (input.get index).kind
    if kind == .identifier || kind == .backtickedIdentifier then
      scanHeader input (index + 1) {} [] [] fuel
    else scanAfterClass input (index + 1) fuel

def scan (input : Input) (start : Nat) : Scan :=
  scanAfterClass input start (input.count - start)

theorem insideTypeArgumentsAdvances (inBounds : index < input.count) (nested : 0 < depth.angles) :
    scanHeader input index depth modifiers annotations (fuel + 1) =
      scanHeader input (index + 1) (depth.step (input.get index).kind) modifiers annotations fuel := by
  have nonzero : depth.angles ≠ 0 := by omega
  simp [scanHeader, Nat.not_le.mpr inBounds, Depth.isTopLevel, nonzero]

theorem outerTerminatorStops (inBounds : index < input.count) (top : depth.isTopLevel = true)
    (terminator : stopsHeader (input.get index).kind = true) :
    scanHeader input index depth modifiers annotations (fuel + 1) =
      ⟨index, modifiers.reverse, annotations.reverse⟩ := by
  simp [scanHeader, Nat.not_le.mpr inBounds, top, terminator]

theorem missingAnnotationNameAdvances (inBounds : index < input.count) (top : depth.isTopLevel = true)
    (atSign : (input.get index).kind = .at)
    (missing : (input.get (annotationName input (index + 1))).identifierLike = false) :
    scanHeader input index depth modifiers annotations (fuel + 1) =
      scanHeader input (index + 1) depth modifiers annotations fuel := by
  simp [scanHeader, Nat.not_le.mpr inBounds, top, atSign, stopsHeader, annotationRange, missing]

end ParserProofs.PrimaryConstructorHeader

-- Original module: ParserProofs.LocalNominalHeader

namespace ParserProofs.LocalNominalHeader

open TypeArguments.FFI

structure Token where
  lex : LexToken := {}
  labelName : Bool := false
  declarationName : Bool := false

structure Head where
  index : Nat
  hasName : Bool
  deriving DecidableEq, Repr

def findHead (input : Input) (isLabelName : Nat → Bool) (index : Nat) : Nat → Option Nat
  | 0 => none
  | fuel + 1 =>
    if index >= input.count then none else
      let kind := (input.get index).kind
      if kind == .at then
        (PrimaryConstructorHeader.annotationRange input index).bind fun annotation =>
          findHead input isLabelName annotation.endIndex fuel
      else
        let next := (input.get (index + 1)).kind
        if kind == .modifier || (kind == .enumKeyword && index + 1 < input.count && next != .classKeyword) then
          findHead input isLabelName (index + 1) fuel
        else if isLabelName index && next == .at then none
        else some index

def nameIndex (input : Input) (index : Nat) : Option Nat :=
  match (input.get index).kind with
  | .classKeyword | .objectKeyword | .typeAliasKeyword => some (index + 1)
  | .enumKeyword =>
    if (input.get (index + 1)).kind == .classKeyword then some (index + 2) else none
  | _ => none

def scan (count : Nat) (read : Nat → Token) (start : Nat) : Option Head := do
  let input : Input := ⟨count, fun index => if index < count then (read index).lex else {}⟩
  let index ← findHead input (fun index => (read index).labelName) start (count - start)
  let hasName := (nameIndex input index).any (fun name => name < count && (read name).declarationName)
  return ⟨index, hasName⟩

end ParserProofs.LocalNominalHeader
