import Init.Data.Array.Lemmas
import Init.Data.Float.Float32
import Init.Data.UInt.Bitwise
import Std.Data.HashMap.Lemmas

section

/- Original module: ClassInitializationPlans. -/

/-! Source order and companion initialization plans for class construction. -/

section
set_option warningAsError true

namespace ParserProofs.ClassBodyInitOrder

inductive MemberKind where
  | ignored
  | property
  | initBlock
  deriving DecidableEq

inductive Entry where
  | property (index : Nat)
  | initBlock (index : Nat)
  deriving DecidableEq

private def collect : List MemberKind → Nat → Nat → List Entry → List Entry
  | [], _, _, reversed => reversed.reverse
  | .ignored :: rest, propertyIndex, initIndex, reversed =>
    collect rest propertyIndex initIndex reversed
  | .property :: rest, propertyIndex, initIndex, reversed =>
    collect rest (propertyIndex + 1) initIndex (.property propertyIndex :: reversed)
  | .initBlock :: rest, propertyIndex, initIndex, reversed =>
    collect rest propertyIndex (initIndex + 1) (.initBlock initIndex :: reversed)

def plan (members : List MemberKind) (constructorPropertyCount : Nat) : List Entry :=
  collect members constructorPropertyCount 0 []

private theorem collect_prefix (members : List MemberKind) (propertyIndex initIndex : Nat)
    (reversed : List Entry) :
    collect members propertyIndex initIndex reversed =
      reversed.reverse ++ collect members propertyIndex initIndex [] := by
  induction members generalizing propertyIndex initIndex reversed with
  | nil => simp [collect]
  | cons member rest ih =>
    cases member
    · exact ih propertyIndex initIndex reversed
    · simp only [collect]
      rw [ih (propertyIndex + 1) initIndex (.property propertyIndex :: reversed),
        ih (propertyIndex + 1) initIndex [.property propertyIndex]]
      simp [List.append_assoc]
    · simp only [collect]
      rw [ih propertyIndex (initIndex + 1) (.initBlock initIndex :: reversed),
        ih propertyIndex (initIndex + 1) [.initBlock initIndex]]
      simp [List.append_assoc]

private theorem collect_in_source_order (members : List MemberKind) (p i : Nat) :
    collect members p i [] = match members with
      | [] => []
      | .ignored :: rest => collect rest p i []
      | .property :: rest => .property p :: collect rest (p + 1) i []
      | .initBlock :: rest => .initBlock i :: collect rest p (i + 1) [] := by
  cases members with
  | nil => rfl
  | cons member rest =>
    cases member with
    | ignored => rfl
    | property => exact collect_prefix rest (p + 1) i [.property p]
    | initBlock => exact collect_prefix rest p (i + 1) [.initBlock i]

theorem plan_interleaves_members_after_constructor_properties :
    plan [.initBlock, .property, .ignored, .property, .initBlock, .property] 2 =
      [.initBlock 0, .property 2, .property 3, .initBlock 1, .property 4] := by
  decide

end ParserProofs.ClassBodyInitOrder
end

section
namespace ParserProofs.CompanionConstructorInitialization

structure GuardPlan where
  companion : UInt32
  afterArguments : Bool
  deriving DecidableEq, Repr

def plan (explicitCompanion blockCompanion : Option UInt32)
    (inlineArguments : Array UInt64) : Option GuardPlan :=
  (explicitCompanion.or blockCompanion).map fun companion =>
    ⟨companion, inlineArguments.any (· == 1)⟩

theorem explicitCompanionTakesPrecedence (explicit : UInt32) (block : Option UInt32)
    (arguments : Array UInt64) :
    (plan (some explicit) block arguments).map GuardPlan.companion = some explicit := rfl

theorem fallsBackToBlockCompanion (block : UInt32) (arguments : Array UInt64) :
    (plan none (some block) arguments).map GuardPlan.companion = some block := rfl

theorem noGuardWithoutCompanion (arguments : Array UInt64) :
    plan none none arguments = none := rfl

theorem guardFollowsArgumentsIffInline (explicit block : Option UInt32)
    (arguments : Array UInt64) (guardPlan : GuardPlan)
    (h : plan explicit block arguments = some guardPlan) :
    guardPlan.afterArguments = true ↔ (1 : UInt64) ∈ arguments := by
  cases explicit <;> cases block <;> simp [plan] at h
  all_goals
    subst guardPlan
    simp [Array.mem_iff_getElem]

end ParserProofs.CompanionConstructorInitialization
end

section
namespace ParserProofs.SupertypeCompanionInit

inductive Kind where
  | other
  | classLike
  | interface
  deriving BEq, Inhabited

structure Nominal where
  kind : Kind
  hasCompanion : Bool
  abstractMembers : List Bool
  supertypes : List Nat
  deriving Inhabited

abbrev Graph := Array Nominal

private def companionIsDependency (node : Nominal) : Bool :=
  node.hasCompanion && (node.kind == .classLike ||
    (node.kind == .interface && node.abstractMembers.contains false))

private def orderedSupertypes (graph : Graph) (any : Nat) (includeClasses : Bool)
    (supertypes : List Nat) : List Nat :=
  let interfaces := supertypes.filter fun target => (graph[target]?.getD default).kind == .interface
  if includeClasses then
    let classes := supertypes.filter fun target =>
      target != any && (graph[target]?.getD default).kind == .classLike
    classes ++ interfaces
  else
    interfaces

private def successors (graph : Graph) (any node : Nat) : List Nat :=
  let info := graph[node]?.getD default
  if companionIsDependency info then []
  else orderedSupertypes graph any (info.kind == .classLike) info.supertypes

private theorem mark_decreases {visited : Array Bool} {node : Nat}
    (bound : node < visited.size) (unseen : visited[node] = false) :
    (visited.set node true).count false < visited.count false := by
  have positive : 1 ≤ visited.count false := by
    simpa only [unseen, beq_self_eq_true, ite_true] using
      Array.boole_getElem_le_count (a := false) bound
  rw [Array.count_set bound]
  change visited.count false - (if (visited[node] == false) then 1 else 0) + 0 < visited.count false
  simp only [unseen, beq_self_eq_true, ite_true, Nat.add_zero]
  omega

private def visit (graph : Graph) (any : Nat) (pending : List Nat)
    (visited : Array Bool) : List Nat :=
  match pending with
  | [] => []
  | node :: rest =>
    if bound : node < visited.size then
      if unseen : visited[node] = false then
        node :: visit graph any (successors graph any node ++ rest) (visited.set node true)
      else
        visit graph any rest visited
    else
      visit graph any rest visited
termination_by (visited.count false, pending.length)
decreasing_by
  · exact Prod.Lex.left _ _ (mark_decreases bound unseen)
  · exact Prod.Lex.right _ (by simp)
  · exact Prod.Lex.right _ (by simp)

private theorem visit_nodup (graph : Graph) (any : Nat) (pending : List Nat)
    (visited : Array Bool) :
    (visit graph any pending visited).Nodup ∧
      ∀ node ∈ visit graph any pending visited, visited[node]? = some false := by
  fun_induction visit with
  | case1 visited => simp
  | case2 visited node rest bound unseen ih =>
    rw [List.nodup_cons]
    have nodeMarked : (visited.set node true)[node]? = some true := by simp [bound]
    refine ⟨⟨fun h => by simpa [nodeMarked] using ih.2 node h, ih.1⟩, ?_⟩
    intro other membership
    rcases List.mem_cons.mp membership with rfl | inTail
    · simp [bound, unseen]
    · by_cases same : other = node
      · subst other
        simpa [nodeMarked] using ih.2 node inTail
      · simpa [Array.getElem?_set_ne bound (Ne.symm same)] using ih.2 other inTail
  | case3 visited node rest bound seen ih =>
    exact ih
  | case4 visited node rest bound ih =>
    exact ih

def plan (graph : Graph) (any : Nat) : List Nat :=
  let roots := orderedSupertypes graph any true (graph[0]?.getD default).supertypes
  let order := visit graph any roots (Array.replicate graph.size false)
  order.filter fun node => companionIsDependency (graph[node]?.getD default)

theorem plan_nodup (graph : Graph) (any : Nat) : (plan graph any).Nodup := by
  unfold plan
  exact List.Pairwise.sublist List.filter_sublist (visit_nodup ..).1

theorem plan_empty (any : Nat) : plan #[] any = [] := by
  unfold plan
  apply List.eq_nil_iff_forall_not_mem.mpr
  intro node membership
  have marked := (visit_nodup ..).2 node (List.mem_filter.mp membership).1
  simp at marked

end ParserProofs.SupertypeCompanionInit
end

end

section

/- Original module: KIRDefaultFieldInitializer. -/

namespace ParserProofs.KIRDefaultFieldInitializer

inductive FieldKind where
  | other | unit | reference | boolean | char | signedInteger | unsignedInteger | float | double
  deriving DecidableEq

inductive Nullability where
  | nonNull | nullable | platform
  deriving DecidableEq

inductive LiteralKind where
  | other | null | boolean | char | signedInteger | unsignedInteger | float | double
  deriving DecidableEq

def isDefaultValue (field : FieldKind) (nullability : Nullability)
    (literal : LiteralKind) (bits : UInt64) : Bool :=
  match literal with
  | .null => field != .other && (nullability == .nullable || (field == .unit && nullability == .platform))
  | _ =>
    if nullability != .nonNull then false else
      match field, literal with
      | .boolean, .boolean | .char, .char | .signedInteger, .signedInteger
      | .unsignedInteger, .signedInteger | .unsignedInteger, .unsignedInteger
      | .double, .double => bits == 0
      | .float, .float | .float, .double => (Float.ofBits bits).toFloat32.toBits == 0
      | .double, .float => (Float.ofBits bits).toFloat32.toFloat.toBits == 0
      | _, _ => false

theorem platformNullOnlyForUnit (field : FieldKind) (bits : UInt64) :
    isDefaultValue field .platform .null bits = (field == .unit) := by
  cases field <;> rfl

theorem nullableFieldsOnlyOmitNull (field : FieldKind) (literal : LiteralKind) (bits : UInt64) :
    isDefaultValue field .nullable literal bits = (field != .other && literal == .null) := by
  cases field <;> cases literal <;> rfl

theorem nonNullNeverOmitsNull (field : FieldKind) (bits : UInt64) :
    isDefaultValue field .nonNull .null bits = false := by
  cases field <;> rfl

theorem doubleLiteralOmittedForDoubleExactlyWhenPositiveZero (bits : UInt64) :
    isDefaultValue .double .nonNull .double bits = (bits == 0) := rfl

end ParserProofs.KIRDefaultFieldInitializer

end

section

/- Original module: InitializationFlow. -/

namespace ParserProofs.InitializationFlow

open Std

abbrev Fields := HashMap UInt64 UInt64

structure State where
  possible : Fields
  definite : Fields

abbrev Paths := HashMap UInt64 State

private def possibleMask (left right : UInt64) : UInt64 := left ||| right
private def definiteMask (left right : UInt64) : UInt64 := left &&& right

theorem possibleMask_bit (left right : UInt64) (bit : Nat) :
    (possibleMask left right).toBitVec.getLsbD bit =
      (left.toBitVec.getLsbD bit || right.toBitVec.getLsbD bit) := by
  simp [possibleMask]

theorem definiteMask_bit (left right : UInt64) (bit : Nat) :
    (definiteMask left right).toBitVec.getLsbD bit =
      (left.toBitVec.getLsbD bit && right.toBitVec.getLsbD bit) := by
  simp [definiteMask]

def joinPossible (left right : Fields) : Fields :=
  right.fold (init := left) fun fields block mask =>
    fields.insert block (possibleMask (fields.getD block 0) mask)

private def joinDefinite (left right : Fields) : Fields :=
  left.fold (init := ∅) fun fields block mask =>
    let both := definiteMask mask (right.getD block 0)
    if both == 0 then fields else fields.insert block both

def join (left right : State) : State :=
  ⟨joinPossible left.possible right.possible, joinDefinite left.definite right.definite⟩

def joinAt (paths : Paths) (exit : UInt64) (incoming : State) : State :=
  (paths[exit]?).elim incoming (fun existing => join existing incoming)

theorem joinAt_unreachable {paths : Paths} {exit : UInt64} (incoming : State)
    (h : paths[exit]? = none) : joinAt paths exit incoming = incoming := by
  simp [joinAt, h]

theorem joinAt_reachable {paths : Paths} {exit : UInt64} (existing incoming : State)
    (h : paths[exit]? = some existing) : joinAt paths exit incoming = join existing incoming := by
  simp [joinAt, h]

theorem joinAt_other_exit (paths : Paths) (existing incoming : State) {exit other : UInt64}
    (distinct : other ≠ exit) :
    joinAt (paths.insert other existing) exit incoming = joinAt paths exit incoming := by
  simp [joinAt, HashMap.getElem?_insert, distinct]

end ParserProofs.InitializationFlow

end
