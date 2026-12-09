namespace ParserProofs.ASTModifiers

abbrev Modifier := Fin 31

namespace Modifier

-- Codes 0–28 are bit positions in Swift's Modifiers. The two remaining codes
-- represent the val/var keywords, which do not set bits in Modifiers.
def public : Modifier := 0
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
  (.private, .public), (.private, .internal), (.private, .protected),
  (.public, .internal), (.public, .protected), (.internal, .protected),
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
  simp [conflicts, List.contains_iff_mem]

def constructorPropertyModifiers : List Modifier := [
  .public, .private, .internal, .protected, .open, .final, .override,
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

def scanPrefix (site : ParameterSite) (entries : List Occurrence) : PrefixScan :=
  entries.foldl (fun state entry =>
    let (modifier, index) := entry
    if isPropertyMarker modifier then
      if acceptsPropertyMarker site then state
      else { state with diagnosticsReversed := ⟨index, .valVar⟩ :: state.diagnosticsReversed }
    else if state.seen.contains modifier then
      { state with diagnosticsReversed := ⟨index, .repeated⟩ :: state.diagnosticsReversed }
    else
      { state with seen := modifier :: state.seen, uniqueReversed := entry :: state.uniqueReversed }) {}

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
      [.funModifier, .public, .open, .abstract, .sealed, .expect, .actual].contains modifier then none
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
    if_false, Option.isNone, List.nil_append, conflictDiagnostic]

theorem inline_gate_precedes_conflict (site : ParameterSite) (entries : List Occurrence)
    (modifier : Modifier) (index : Nat) (partner : Occurrence)
    (notVararg : (modifier == .vararg) = false) (inlineModifier : isInlineModifier modifier = true)
    (nonInlineSite : (site != .inlineFunction) = true)
    (found : firstPartner false (modifier, index) entries = some partner) :
    parameterRules site entries (some (modifier, index)) (modifier, index) =
      [⟨index, .inlineOnly⟩, ⟨index, .conflict partner.2⟩] := by
  simp [parameterRules, notVararg, inlineModifier, nonInlineSite, found, conflictDiagnostic]

end ParserProofs.ASTModifiers
