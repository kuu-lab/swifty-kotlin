import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.MetroEntrySelection

structure MethodInput where
  id : Nat
  key : String
  isAbstract : Bool
  isSuspend : Bool
  parameterCount : Nat
  isUnit : Bool
  deriving Repr, BEq, DecidableEq

structure OwnerInput where
  interfaces : List Nat
  methods : List MethodInput
  deriving Repr, BEq, DecidableEq

structure Entry where
  key : String
  method : MethodInput
  deriving Repr, BEq, DecidableEq

def totalEdges (owners : List OwnerInput) : Nat :=
  owners.foldl (fun acc owner => acc + owner.interfaces.length) 0

def addEntry (entries : List Entry) (method : MethodInput) : List Entry :=
  if entries.any (fun entry => entry.key == method.key) then entries else entries ++ [⟨method.key, method⟩]

def visitMethods (entries : List Entry) (methods : List MethodInput) : List Entry :=
  methods.foldl addEntry entries

private structure SearchState where
  visited : Std.HashSet Nat
  entryKeys : Std.HashSet String
  entries : Array Entry

private def visitMethodsFast (state : SearchState) (methods : List MethodInput) : SearchState := Id.run do
  let mut result := state
  for methodInput in methods do
    if !result.entryKeys.contains methodInput.key then
      result := {
        visited := result.visited
        entryKeys := result.entryKeys.insert methodInput.key
        entries := result.entries.push ⟨methodInput.key, methodInput⟩
      }
  return result

private def searchLoopFast (owners : Array OwnerInput) (pending : List Nat) (state : SearchState) :
    Nat → SearchState
  | 0 => state
  | fuel + 1 =>
    match pending with
    | [] => state
    | ownerIndex :: rest =>
      if state.visited.contains ownerIndex then
        searchLoopFast owners rest state fuel
      else
        let visitedState := { state with visited := state.visited.insert ownerIndex }
        match owners[ownerIndex]? with
        | none => searchLoopFast owners rest visitedState fuel
        | some owner =>
          searchLoopFast owners (owner.interfaces ++ rest) (visitMethodsFast visitedState owner.methods) fuel

def searchEntries (owners : List OwnerInput) : List Entry :=
  let state : SearchState := ⟨{}, {}, #[]⟩
  (searchLoopFast owners.toArray [0] state (owners.length + totalEdges owners + 1)).entries.toList

def sortedAbstractEntries (owners : List OwnerInput) : List Entry :=
  (searchEntries owners).filter (fun entry => entry.method.isAbstract)
    |>.mergeSort (fun left right => left.key <= right.key)

def invalidEntry (entry : Entry) : Bool :=
  entry.method.isSuspend || entry.method.parameterCount != 0 || entry.method.isUnit

def firstInvalid (owners : List OwnerInput) : Option MethodInput :=
  (sortedAbstractEntries owners).find? invalidEntry |>.map Entry.method

def selectEntries (owners : List OwnerInput) : List MethodInput :=
  if firstInvalid owners |>.isSome then [] else (sortedAbstractEntries owners).map Entry.method

def method (id : Nat) (key : String) (isAbstract isSuspend : Bool) (parameterCount : Nat) (isUnit : Bool) : MethodInput :=
  ⟨id, key, isAbstract, isSuspend, parameterCount, isUnit⟩

def owner (interfaces : List Nat) (methods : List MethodInput) : OwnerInput :=
  ⟨interfaces, methods⟩

theorem depth_first_first_declaration_wins_instance :
    (selectEntries [
      owner [1, 2] [],
      owner [] [method 10 "entry()Ljava/lang/String;" true false 0 false],
      owner [] [method 11 "entry()Ljava/lang/String;" true false 0 false]
    ]).map MethodInput.id = [10] := by native_decide

theorem concrete_declaration_hides_inherited_abstract_instance :
    (selectEntries [
      owner [1] [],
      owner [2] [method 10 "entry()Ljava/lang/String;" false false 0 false],
      owner [] [method 11 "entry()Ljava/lang/String;" true false 0 false]
    ]) = [] := by native_decide

theorem entries_are_key_sorted_instance :
    (selectEntries [
      owner [] [
        method 10 "z()Ljava/lang/String;" true false 0 false,
        method 11 "a()Ljava/lang/String;" true false 0 false
      ]
    ]).map MethodInput.id = [11, 10] := by native_decide

theorem invalid_entries_use_sorted_key_order_instance :
    (firstInvalid [
      owner [] [
        method 10 "z()V" true false 0 true,
        method 11 "a()Ljava/lang/String;" true true 0 false,
        method 12 "m(I)Ljava/lang/String;" true false 1 false
      ]
    ]).map MethodInput.id = some 11 := by native_decide

theorem diamond_visits_each_owner_once_instance :
    (selectEntries [
      owner [1, 2] [],
      owner [3] [method 10 "value()I" true false 0 false],
      owner [3] [method 11 "other()I" true false 0 false],
      owner [] [method 12 "value()I" true false 0 false]
    ]).map MethodInput.id = [11, 10] := by native_decide

end ParserProofs.MetroEntrySelection
