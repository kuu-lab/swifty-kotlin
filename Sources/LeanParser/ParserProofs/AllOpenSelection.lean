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

theorem annotated_class_and_direct_members_selected_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindFunction 1 false 0 [],
      entity kindProperty 1 false 0 [],
      entity kindClass 1 false 0 []
    ] = [0, 1, 2, 3] := by native_decide

theorem unannotated_private_final_imported_and_synthetic_excluded_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindClass 0 false 0 [],
      entity kindFunction 2 false 0 [],
      entity kindFunction 1 true 0 [],
      entity kindFunction 1 false flagFinal [],
      entity kindFunction 1 false flagSynthetic [],
      entity kindFunction 1 false flagImported []
    ] = [0] := by native_decide

theorem precomputed_class_excluded_and_member_precomputed_preserved_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false flagPrecomputed ["com.example.Entity"],
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindFunction 2 false flagPrecomputed []
    ] = [1, 2] := by native_decide

theorem nested_member_order_instance :
    selectOpen ["com.example.Entity"] [
      entity kindClass 0 false 0 ["com.example.Entity"],
      entity kindClass 1 false 0 [],
      entity kindFunction 2 false 0 []
    ] = [0, 1] := by native_decide

end ParserProofs.AllOpenSelection
