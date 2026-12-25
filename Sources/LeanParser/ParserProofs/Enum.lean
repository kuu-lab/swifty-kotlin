import Init.Omega

set_option warningAsError true

namespace ParserProofs.EnumConstructorPropertyCall

/-- UTF-8 bytes for compile-time ASCII constants. -/
def asciiBytes (text : String) : List UInt8 := text.toUTF8.data.toList

def getterPrefix : List UInt8 := asciiBytes "$enumConstructorProperty$"
def setterPrefix : List UInt8 := asciiBytes "$enumPropertySetter$"
def dollarByte : UInt8 := 0x24

inductive AccessKind where
  | none
  | getter
  | setter
deriving Repr, DecidableEq

def accessPrefix : AccessKind → List UInt8
  | .none => []
  | .getter => getterPrefix
  | .setter => setterPrefix

def accessCode : AccessKind → UInt8
  | .none => 0
  | .getter => 1
  | .setter => 2

def accessFromCode : UInt8 → AccessKind
  | 1 => .getter
  | 2 => .setter
  | _ => .none

/-- The stable helper name deliberately has no owner symbol ID component.
    The enum's fully-qualified owner scopes the helper at use sites. -/
def stableHelperName (access : AccessKind) (property : List UInt8) : List UInt8 :=
  accessPrefix access ++ property

structure PlaceholderParse where
  access : AccessKind
  classIDBits : Nat
  propertyBytes : List UInt8
deriving Repr, DecidableEq

def hasPrefixBytes (bytes expectedPrefix : List UInt8) : Bool :=
  bytes.take expectedPrefix.length == expectedPrefix

def selectAccess (bytes : List UInt8) (argumentCount : Nat) (symbolIsNil : Bool) : Option AccessKind :=
  if symbolIsNil && argumentCount == 1 && hasPrefixBytes bytes getterPrefix then
    some .getter
  else if symbolIsNil && argumentCount == 2 && hasPrefixBytes bytes setterPrefix then
    some .setter
  else
    none

/-- Split at the first separator, preserving every later separator in the suffix. -/
def splitAtFirst (needle : UInt8) : List UInt8 → Option (List UInt8 × List UInt8)
  | [] => none
  | byte :: rest =>
    if byte == needle then
      some ([], rest)
    else do
      let (before, after) ← splitAtFirst needle rest
      some (byte :: before, after)

def unsignedDigitsValueLoop : List UInt8 → Nat → Option Nat
  | [], value => some value
  | byte :: rest, value =>
    if byte.toNat >= 48 && byte.toNat <= 57 then
      unsignedDigitsValueLoop rest (value * 10 + byte.toNat - 48)
    else
      none

def unsignedDigitsValue : List UInt8 → Option Nat
  | [] => none
  | bytes => unsignedDigitsValueLoop bytes 0

/-- Parse the same signed decimal shape as Swift's `Int32.init?(_:)`, but
    return the two's-complement bit pattern for transport in a machine word. -/
def parseInt32Bits : List UInt8 → Option Nat
  | [] => none
  | sign :: rest =>
    if sign == 43 then do
      let magnitude ← unsignedDigitsValue rest
      if magnitude <= 2147483647 then some magnitude else none
    else if sign == 45 then do
      let magnitude ← unsignedDigitsValue rest
      if magnitude <= 2147483648 then some ((4294967296 - magnitude) % 4294967296) else none
    else do
      let magnitude ← unsignedDigitsValue (sign :: rest)
      if magnitude <= 2147483647 then some magnitude else none

/-- Parse `$enumConstructorProperty$<owner>$<property>` and
    `$enumPropertySetter$<owner>$<property>` placeholders. The owner ID is
    only a lookup key in the caller's symbol table; the stable helper emitted
    from the parse is independent of that ID. -/
def parsePlaceholder (bytes : List UInt8) (argumentCount : Nat) (symbolIsNil : Bool) :
    Option PlaceholderParse := do
    let access ← selectAccess bytes argumentCount symbolIsNil
    let remainder := bytes.drop (accessPrefix access).length
    do
      let (digits, property) ← splitAtFirst dollarByte remainder
      if property.isEmpty then
        none
      else do
        let classIDBits ← parseInt32Bits digits
        some ⟨access, classIDBits, property⟩

structure RewritePlan where
  rewrite : Bool
  useExistingResult : Bool
  resultType : Nat
deriving Repr, DecidableEq

/-- Property lookup failure intentionally falls back to `Any`; setter
    temporaries are always `Unit`. -/
def temporaryResultType (access : AccessKind) (propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) : Nat :=
  match access with
  | .setter => unitType
  | .getter => if propertyTypeAvailable then propertyType else anyType
  | .none => 0

/-- Decide whether the placeholder can be rewritten and which result slot the
    rewritten call must use. An existing result always wins; otherwise the
    temporary type follows the accessor-specific rule above. Missing owner or
    helper resolution preserves the original instruction. -/
def planRewrite (access : AccessKind) (classIsEnum helperFound resultExists propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) : RewritePlan :=
  match access with
  | .none => ⟨false, false, 0⟩
  | .getter | .setter =>
    if !classIsEnum || !helperFound then
      ⟨false, false, 0⟩
    else if resultExists then
      ⟨true, true, 0⟩
    else
      ⟨true, false, temporaryResultType access propertyTypeAvailable propertyType anyType unitType⟩

theorem stable_helper_uses_access_prefix (access : AccessKind) (property : List UInt8) :
    stableHelperName access property = accessPrefix access ++ property := rfl

theorem getter_helper_shape (property : List UInt8) :
    stableHelperName .getter property = getterPrefix ++ property := rfl

theorem setter_helper_shape (property : List UInt8) :
    stableHelperName .setter property = setterPrefix ++ property := rfl

theorem unresolved_property_getter_falls_back_to_any (propertyType anyType unitType : Nat) :
    temporaryResultType .getter false propertyType anyType unitType = anyType := rfl

theorem resolved_property_getter_uses_property_type (propertyType anyType unitType : Nat) :
    temporaryResultType .getter true propertyType anyType unitType = propertyType := rfl

theorem setter_always_uses_unit (available : Bool) (propertyType anyType unitType : Nat) :
    temporaryResultType .setter available propertyType anyType unitType = unitType := rfl

theorem existing_getter_result_never_allocates (propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) :
    planRewrite .getter true true true propertyTypeAvailable propertyType anyType unitType =
      ⟨true, true, 0⟩ := rfl

theorem existing_setter_result_never_allocates (propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) :
    planRewrite .setter true true true propertyTypeAvailable propertyType anyType unitType =
      ⟨true, true, 0⟩ := rfl

theorem missing_helper_preserves_original (access : AccessKind) (classIsEnum resultExists : Bool)
    (propertyTypeAvailable : Bool) (propertyType anyType unitType : Nat) :
    (planRewrite access classIsEnum false resultExists propertyTypeAvailable propertyType anyType unitType).rewrite = false := by
  cases access <;> simp [planRewrite]

theorem non_enum_owner_preserves_original (access : AccessKind) (helperFound resultExists : Bool)
    (propertyTypeAvailable : Bool) (propertyType anyType unitType : Nat) :
    (planRewrite access false helperFound resultExists propertyTypeAvailable propertyType anyType unitType).rewrite = false := by
  cases access <;> simp [planRewrite]

theorem invalid_access_preserves_original (classIsEnum helperFound resultExists propertyTypeAvailable : Bool)
    (propertyType anyType unitType : Nat) :
    planRewrite .none classIsEnum helperFound resultExists propertyTypeAvailable propertyType anyType unitType =
      ⟨false, false, 0⟩ := rfl

theorem splitAtFirst_preserves_later_separators (needle : UInt8) (before after : List UInt8)
    (hNoNeedle : needle ∉ before) :
    splitAtFirst needle (before ++ needle :: after) = some (before, after) := by
  induction before with
  | nil => simp [splitAtFirst]
  | cons b rest ih =>
    have hNe : b ≠ needle := fun h => hNoNeedle (by simp [h])
    have hRest : needle ∉ rest := fun h => hNoNeedle (by simp [h])
    simp [splitAtFirst, hNe, ih hRest]

theorem getter_parse_extracts_id_and_property
    (digits property : List UInt8) (classIDBits : Nat)
    (hNoDollar : dollarByte ∉ digits)
    (hNonEmpty : property ≠ [])
    (hBits : parseInt32Bits digits = some classIDBits) :
    parsePlaceholder (getterPrefix ++ digits ++ [dollarByte] ++ property) 1 true =
      some ⟨.getter, classIDBits, property⟩ := by
  have hTake : (getterPrefix ++ (digits ++ dollarByte :: property)).take getterPrefix.length = getterPrefix := by
    simp
  have hDrop : (getterPrefix ++ (digits ++ dollarByte :: property)).drop getterPrefix.length =
      digits ++ dollarByte :: property := by
    simp
  have hAssoc : getterPrefix ++ digits ++ [dollarByte] ++ property =
      getterPrefix ++ (digits ++ dollarByte :: property) := by
    simp [List.append_assoc]
  rw [hAssoc]
  unfold parsePlaceholder selectAccess hasPrefixBytes
  simp only [beq_self_eq_true, Bool.true_and, hTake, ↓reduceIte, accessPrefix, hDrop, Option.bind_eq_bind, Option.bind_some]
  rw [splitAtFirst_preserves_later_separators dollarByte digits property hNoDollar]
  cases property with
  | nil => exact absurd rfl hNonEmpty
  | cons _ _ => simp [hBits]

theorem setter_parse_extracts_id_and_property
    (digits property : List UInt8) (classIDBits : Nat)
    (hNoDollar : dollarByte ∉ digits)
    (hNonEmpty : property ≠ [])
    (hBits : parseInt32Bits digits = some classIDBits) :
    parsePlaceholder (setterPrefix ++ digits ++ [dollarByte] ++ property) 2 true =
      some ⟨.setter, classIDBits, property⟩ := by
  have hTake : (setterPrefix ++ (digits ++ dollarByte :: property)).take setterPrefix.length = setterPrefix := by
    simp
  have hDrop : (setterPrefix ++ (digits ++ dollarByte :: property)).drop setterPrefix.length =
      digits ++ dollarByte :: property := by
    simp
  have hAssoc : setterPrefix ++ digits ++ [dollarByte] ++ property =
      setterPrefix ++ (digits ++ dollarByte :: property) := by
    simp [List.append_assoc]
  rw [hAssoc]
  unfold parsePlaceholder selectAccess hasPrefixBytes
  have hNe21 : ¬ ((2 : Nat) == 1) = true := by decide
  simp only [hNe21, Bool.and_false, Bool.false_and, Bool.false_eq_true, ↓reduceIte,
    beq_self_eq_true, Bool.true_and, hTake, accessPrefix, hDrop, Option.bind_eq_bind, Option.bind_some]
  rw [splitAtFirst_preserves_later_separators dollarByte digits property hNoDollar]
  cases property with
  | nil => exact absurd rfl hNonEmpty
  | cons _ _ => simp [hBits]

theorem parseInt32Bits_plus_prefix (rest : List UInt8) (magnitude : Nat)
    (hMag : unsignedDigitsValue rest = some magnitude) :
    parseInt32Bits (43 :: rest) =
      if magnitude ≤ 2147483647 then some magnitude else none := by
  simp [parseInt32Bits, hMag]

theorem parseInt32Bits_minus_prefix (rest : List UInt8) (magnitude : Nat)
    (hMag : unsignedDigitsValue rest = some magnitude) :
    parseInt32Bits (45 :: rest) =
      if magnitude ≤ 2147483648 then some ((4294967296 - magnitude) % 4294967296) else none := by
  simp [parseInt32Bits, hMag]

theorem parseInt32Bits_unsigned (sign : UInt8) (rest : List UInt8) (magnitude : Nat)
    (hNotPlus : sign ≠ 43) (hNotMinus : sign ≠ 45)
    (hMag : unsignedDigitsValue (sign :: rest) = some magnitude) :
    parseInt32Bits (sign :: rest) =
      if magnitude ≤ 2147483647 then some magnitude else none := by
  simp [parseInt32Bits, hNotPlus, hNotMinus, hMag]

theorem parsePlaceholder_rejects_non_nil_symbol (bytes : List UInt8) (argumentCount : Nat) :
    parsePlaceholder bytes argumentCount false = none := by
  simp [parsePlaceholder, selectAccess]

theorem parsePlaceholder_rejects_wrong_arity (bytes : List UInt8) (argumentCount : Nat)
    (hNe1 : argumentCount ≠ 1) (hNe2 : argumentCount ≠ 2) :
    parsePlaceholder bytes argumentCount true = none := by
  simp [parsePlaceholder, selectAccess, hNe1, hNe2]

theorem parsePlaceholder_rejects_empty_property (digits : List UInt8)
    (hNoDollar : dollarByte ∉ digits) :
    parsePlaceholder (getterPrefix ++ digits ++ [dollarByte]) 1 true = none := by
  have hTake : (getterPrefix ++ (digits ++ [dollarByte])).take getterPrefix.length = getterPrefix := by
    simp
  have hDrop : (getterPrefix ++ (digits ++ [dollarByte])).drop getterPrefix.length =
      digits ++ [dollarByte] := by
    simp
  have hAssoc : getterPrefix ++ digits ++ [dollarByte] =
      getterPrefix ++ (digits ++ [dollarByte]) := by
    simp [List.append_assoc]
  rw [hAssoc]
  unfold parsePlaceholder selectAccess hasPrefixBytes
  simp only [beq_self_eq_true, Bool.true_and, hTake, ↓reduceIte, accessPrefix, hDrop, Option.bind_eq_bind, Option.bind_some]
  rw [splitAtFirst_preserves_later_separators dollarByte digits [] hNoDollar]
  rfl

theorem getter_and_setter_rewrite_plans (propertyType anyType unitType : Nat) :
    planRewrite .getter true true false false propertyType anyType unitType = ⟨true, false, anyType⟩ ∧
    planRewrite .getter true true false true propertyType anyType unitType = ⟨true, false, propertyType⟩ ∧
    planRewrite .setter true true false true propertyType anyType unitType = ⟨true, false, unitType⟩ := by
  simp [planRewrite, temporaryResultType]

end ParserProofs.EnumConstructorPropertyCall

namespace ParserProofs

structure EnumEntryConstructorParameter where
  supplied : Bool
  isVararg : Bool
  hasDefault : Bool
  deriving Repr, DecidableEq

def enumEntryConstructorDefaultEvaluationOrder
    (parameters : List EnumEntryConstructorParameter) : List Nat :=
  (List.range parameters.length).filter fun index =>
    match parameters[index]? with
    | some parameter => !parameter.supplied && (!parameter.isVararg || parameter.hasDefault)
    | none => false

end ParserProofs

/-
  EnumHeaderScan.lean — Lean model of `parseEnumHeaderTail`'s token-stream scan
  (KotlinParser+Declarations.swift), shared with the flat header scan in
  KotlinParser+Statements.swift.

  The scan walks the token stream tracking bracket depth and the delegate
  expression brace tracker.  A top-level `{` that does NOT continue a delegate
  expression ends the header (the enum body starts there); a top-level `}`,
  a newline before a declaration-start token, or EOF end it without a body.

  Token encoding: bits 0-5 token class, bit 6 leadingNewline, bit 7 declarationStart.
  Classes:
    0 other, 1 lBrace, 2 rBrace, 3 lParen, 4 rParen, 5 lBracket, 6 rBracket,
    7 lessThan, 8 greaterThan, 9 comma, 10 templateExprStart, 11 templateExprEnd,
    12 bySoft, 13 objectKw, 14 whenKw, 15 ifKw, 16 elseKw, 17 tryKw, 18 finallyKw,
    19 doKw, 20 catchKw, 21 forKw, 22 whileKw
-/

namespace ParserProofs

structure EHState where
  angle : Nat
  paren : Nat
  bracket : Nat
  brace : Nat
  sawBy : Bool
  objectPendingBody : Bool
  previous : Nat          -- token class of previous token, 0 = none/other
  parenControl : List Bool  -- stack: paren follows control keyword
  closedParenControl : Bool
  deriving Repr, DecidableEq

private def ehClass (w : Nat) : Nat := w % 64
private def ehNewline (w : Nat) : Bool := (w / 64) % 2 == 1
private def ehDeclStart (w : Nat) : Bool := (w / 128) % 2 == 1

private def isControlKw (cls : Nat) : Bool :=
  cls == 14 || cls == 15 || cls == 20 || cls == 21 || cls == 22  -- when if catch for while

/-- braceContinuesDelegateExpression over the encoded state. -/
private def ehBraceContinuesDelegate (st : EHState) : Bool :=
  if !st.sawBy then false
  else if st.objectPendingBody then true
  else
    st.previous == 12 || st.previous == 14 || st.previous == 15 || st.previous == 16 ||
    st.previous == 17 || st.previous == 18 || st.previous == 19 || st.previous == 13 ||
    (st.previous == 4 && st.closedParenControl)

inductive EHOutcome where
  | bodyFound (index : Nat)      -- position of the top-level `{` that starts the body
  | noBody (index : Nat)         -- stop position (rBrace / newline-decl / EOF)
  deriving Repr, DecidableEq

/-- The scan. `ehScan st input index` — structurally recursive on input. -/
def ehScan (st : EHState) : List Nat → Nat → EHOutcome
  | [], index => .noBody index
  | w :: rest, index =>
    let cls := ehClass w
    let atTop := st.paren == 0 && st.bracket == 0 && st.brace == 0 && st.angle == 0
    if atTop && cls == 1 then
      if ehBraceContinuesDelegate st then
        -- consume the brace as a delegate-continuation token
        let st' := ehTrack (ehNote st cls atTop) cls
        ehScan st' rest (index + 1)
      else
        .bodyFound index
    else if atTop && cls == 2 then
      .noBody index
    else if atTop && ehNewline w && ehDeclStart w then
      .noBody index
    else
      let st' := ehTrack (ehNote st cls atTop) cls
      ehScan st' rest (index + 1)
where
  ehNote (st : EHState) (cls : Nat) (atTop : Bool) : EHState :=
    ehNoteImpl st cls atTop
  ehTrack (st : EHState) (cls : Nat) : EHState :=
    { st with
      angle := if cls == 7 then st.angle + 1 else if cls == 8 then st.angle - 1 else st.angle,
      paren := if cls == 3 then st.paren + 1 else if cls == 4 then st.paren - 1 else st.paren,
      bracket := if cls == 5 then st.bracket + 1 else if cls == 6 then st.bracket - 1 else st.bracket,
      brace := if cls == 1 then st.brace + 1 else if cls == 2 then st.brace - 1 else st.brace }
  ehNoteImpl (st : EHState) (cls : Nat) (atTop : Bool) : EHState :=
    let sawBy :=
      if atTop then
        if cls == 12 then true
        else if cls == 9 && !st.objectPendingBody then false
        else st.sawBy
      else st.sawBy
    let objectPending :=
      if atTop then
        if sawBy && cls == 13 then true
        else if st.objectPendingBody && cls == 1 then false
        else st.objectPendingBody
      else st.objectPendingBody
    let (parenControl, closedControl) :=
      if sawBy then
        if cls == 3 then (isControlKw st.previous :: st.parenControl, st.closedParenControl)
        else if cls == 4 then
          match st.parenControl with
          | [] => ([], false)
          | x :: rest => (rest, x)
        else (st.parenControl, st.closedParenControl)
      else (st.parenControl, st.closedParenControl)
    { st with sawBy, objectPendingBody := objectPending, previous := cls,
              parenControl, closedParenControl := closedControl }

def ehScanHeader (input : List Nat) : EHOutcome :=
  ehScan { angle := 0, paren := 0, bracket := 0, brace := 0,
           sawBy := false, objectPendingBody := false, previous := 0,
           parenControl := [], closedParenControl := false } input 0

end ParserProofs

namespace ParserProofs.EnumLazyInitTriggers

inductive Trigger where
  | entry (enumInit companionInit blockInit : Option UInt64)
  | companionCall (enumInit : Option UInt64)

def plan (function : UInt64) (isEnumInitializer : Bool) (trigger : Trigger) : List UInt64 :=
  if isEnumInitializer then []
  else
    match trigger with
    | .entry enumInit companionInit blockInit =>
      enumInit.toList ++ ((companionInit.orElse fun _ => blockInit).filter (· != function)).toList
    | .companionCall enumInit =>
      (enumInit.filter (· != function)).toList

theorem enum_initializer_excludes_all_triggers (function : UInt64) (trigger : Trigger) :
    plan function true trigger = [] := rfl

theorem entry_initializes_enum_before_explicit_companion
    (function enumInit companionInit : UInt64) (blockInit : Option UInt64)
    (different : companionInit ≠ function) :
    plan function false (.entry (some enumInit) (some companionInit) blockInit) =
      [enumInit, companionInit] := by
  simp [plan, Option.orElse, Option.filter, different]

theorem entry_falls_back_to_block
    (function blockInit : UInt64) (enumInit : Option UInt64) (different : blockInit ≠ function) :
    plan function false (.entry enumInit none (some blockInit)) = enumInit.toList ++ [blockInit] := by
  simp [plan, Option.orElse, Option.filter, different]

theorem entry_in_companion_excludes_that_companion
    (function : UInt64) (enumInit blockInit : Option UInt64) :
    plan function false (.entry enumInit (some function) blockInit) = enumInit.toList := by
  simp [plan, Option.orElse, Option.filter]

theorem direct_companion_call_initializes_its_enum (function enumInit : UInt64)
    (different : enumInit ≠ function) :
    plan function false (.companionCall (some enumInit)) = [enumInit] := by
  simp [plan, Option.filter, different]

end ParserProofs.EnumLazyInitTriggers

section

/- Original module: EnumEntryOverrideToStorage. -/
set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.EnumEntryOverride

inductive Observation where
  | hasCandidates (value : Bool)
  | isFunction (value : Bool)
  | hasSourceBackedFunction (value : Bool)
  | hasCompleteFunctionIndex (value : Bool)
  | hasCompleteOtherMemberIndex (value : Bool)
  | hasFunctionNamesake (value : Bool)
  | parentIsOverridable (value : Option Bool)

inductive Action where
  | checkParent
  | checkMemberKind
  | checkSourceBackedFunction
  | checkFunctionIndex
  | checkOtherMemberIndex
  | checkFunctionNamesake
  | reportOverrideNothing
  | reportFinalParent
  | finish
  deriving DecidableEq

def next : Observation → Action
  | .hasCandidates value => if value then .checkParent else .checkMemberKind
  | .isFunction value => if value then .checkSourceBackedFunction else .checkOtherMemberIndex
  | .hasSourceBackedFunction value => if value then .reportOverrideNothing else .checkFunctionIndex
  | .hasCompleteFunctionIndex value => if value then .checkFunctionNamesake else .finish
  | .hasCompleteOtherMemberIndex value => if value then .reportOverrideNothing else .finish
  | .hasFunctionNamesake value => if value then .finish else .reportOverrideNothing
  | .parentIsOverridable (some false) => .reportFinalParent
  | .parentIsOverridable _ => .checkParent

theorem reportsOverrideNothingForFunction (sourceBacked complete namesake : Bool) :
    (match next (.hasSourceBackedFunction sourceBacked) with
    | .checkFunctionIndex =>
      match next (.hasCompleteFunctionIndex complete) with
      | .checkFunctionNamesake => next (.hasFunctionNamesake namesake)
      | action => action
    | action => action) = .reportOverrideNothing ↔
      sourceBacked = true ∨ (complete = true ∧ namesake = false) := by
  cases sourceBacked <;> cases complete <;> cases namesake <;> decide

theorem reportsOverrideNothingForOtherMember (complete : Bool) :
    next (.hasCompleteOtherMemberIndex complete) = .reportOverrideNothing ↔ complete = true := by
  cases complete <;> decide

theorem selectsResolvedFinalParent (overridable : Option Bool) :
    next (.parentIsOverridable overridable) = .reportFinalParent ↔ overridable = some false := by
  cases overridable with
  | none => decide
  | some value => cases value <;> decide

end ParserProofs.EnumEntryOverride
end

section
namespace ParserProofs.EnumEntryStorageDecision

inductive ExpressionKind where
  | other
  | literal
  | unary
  deriving DecidableEq, Repr

structure Input where
  hasVararg : Bool
  hasMutableStoredProperty : Bool
  hasNonPrimaryConstructorBinding : Bool
  hasClassInitBlock : Bool
  hasEntryInitBlock : Bool
  hasEnumBodyStoredProperty : Bool
  hasEntryBodyProperty : Bool
  hasEntryBodyGetter : Bool
  expressionShapes : List (List ExpressionKind)
  deriving Repr

def isPureLiteralExpr : List ExpressionKind → Bool
  | [] => false
  | .unary :: rest => isPureLiteralExpr rest
  | [.literal] => true
  | _ => false

def needsStorage (input : Input) : Bool :=
  input.hasVararg
    || input.hasMutableStoredProperty
    || input.hasNonPrimaryConstructorBinding
    || input.hasClassInitBlock
    || input.hasEntryInitBlock
    || input.hasEnumBodyStoredProperty
    || input.hasEntryBodyProperty
    || input.hasEntryBodyGetter
    || input.expressionShapes.any (fun shape => !isPureLiteralExpr shape)

def emptyInput : Input := {
  hasVararg := false
  hasMutableStoredProperty := false
  hasNonPrimaryConstructorBinding := false
  hasClassInitBlock := false
  hasEntryInitBlock := false
  hasEnumBodyStoredProperty := false
  hasEntryBodyProperty := false
  hasEntryBodyGetter := false
  expressionShapes := []
}

theorem literal_shapes_keep_fast_path :
    needsStorage { emptyInput with
      expressionShapes := [[.literal], [.unary, .unary, .literal]]
    } = false := by decide

theorem nonliteral_default_requires_storage :
    needsStorage { emptyInput with expressionShapes := [[.unary, .other]] } = true := by decide

theorem mutable_property_requires_storage :
    needsStorage { emptyInput with hasMutableStoredProperty := true } = true := by decide

theorem vararg_requires_storage :
    needsStorage { emptyInput with hasVararg := true } = true := by decide

theorem all_storage_reasons_are_preserved (input : Input) :
    needsStorage input =
      (input.hasVararg
        || input.hasMutableStoredProperty
        || input.hasNonPrimaryConstructorBinding
        || input.hasClassInitBlock
        || input.hasEntryInitBlock
        || input.hasEnumBodyStoredProperty
        || input.hasEntryBodyProperty
        || input.hasEntryBodyGetter
        || input.expressionShapes.any (fun shape => !isPureLiteralExpr shape)) := by
  rfl

end ParserProofs.EnumEntryStorageDecision
end

section
set_option warningAsError true

namespace ParserProofs.ImportedEnumEnsureInitPlan

inductive Choice where
  | importedEnsureInit (symbol : UInt32)
  | legacyCompanionInit (symbol : UInt32)
  | none
  deriving DecidableEq

def resolve (enumEnsureInit companionLazyInit : Option UInt32) : Choice :=
  match enumEnsureInit with
  | some symbol => .importedEnsureInit symbol
  | none =>
    match companionLazyInit with
    | some symbol => .legacyCompanionInit symbol
    | none => .none

theorem imported_enum_ensure_init_precedes_companion
    (enumInit companionInit : UInt32) :
    resolve (some enumInit) (some companionInit) = .importedEnsureInit enumInit := by
  rfl

theorem missing_enum_ensure_init_uses_legacy_companion
    (companionInit : UInt32) :
    resolve none (some companionInit) = .legacyCompanionInit companionInit := by
  rfl

theorem missing_initializers_keep_existing_path :
    resolve none none = .none := by
  rfl

end ParserProofs.ImportedEnumEnsureInitPlan
end

end
