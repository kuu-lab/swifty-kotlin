import Std.Data.HashMap
import Std.Data.HashSet

set_option warningAsError true

namespace ParserProofs.ProtectedAccess

structure Facts where
  chainOffset : Nat
  chainCount : Nat
  edgeOffset : Nat
  edgeCount : Nat

def wordAt (words : Array UInt64) (index : Nat) : UInt64 :=
  words[index]?.getD 0

def decodeFacts (words : Array UInt64) : Option Facts :=
  if words.size < 2 then none
  else
    let chainCount := (wordAt words 0).toNat
    let edgeCount := (wordAt words 1).toNat
    let edgeOffset := 2 + chainCount
    if words.size != edgeOffset + 2 * edgeCount then none
    else some {
      chainOffset := 2
      chainCount
      edgeOffset
      edgeCount
    }

def edgeParents (words : Array UInt64) (facts : Facts) (child : UInt64) : List UInt64 := Id.run do
  let mut parents : Array UInt64 := #[]
  for index in [0:facts.edgeCount] do
    if wordAt words (facts.edgeOffset + 2 * index) == child then
      parents := parents.push (wordAt words (facts.edgeOffset + 2 * index + 1))
  return parents.toList

private def buildAdjacency (words : Array UInt64) (facts : Facts) :
    Std.HashMap UInt64 (Array UInt64) := Id.run do
  let mut adj : Std.HashMap UInt64 (Array UInt64) := {}
  for index in [0:facts.edgeCount] do
    let child := wordAt words (facts.edgeOffset + 2 * index)
    let parent := wordAt words (facts.edgeOffset + 2 * index + 1)
    adj := adj.alter child fun
      | none => some #[parent]
      | some parents => some (parents.push parent)
  return adj

private def inheritsFromLoop (adj : Std.HashMap UInt64 (Array UInt64))
    (ancestor : UInt64) (queue : Array UInt64) (cursor : Nat) (visited : Std.HashSet UInt64) :
    Nat → Bool
  | 0 => false
  | remaining + 1 =>
    if h : cursor < queue.size then
      let current := queue[cursor]
      if current == ancestor then true
      else
        let (nextQueue, nextVisited) := match adj[current]? with
          | none => (queue, visited)
          | some parents =>
            parents.foldl (fun (q, v) parent =>
              if v.contains parent then (q, v)
              else (q.push parent, v.insert parent)) (queue, visited)
        inheritsFromLoop adj ancestor nextQueue (cursor + 1) nextVisited remaining
    else false

def inheritsFrom (fuel : Nat) (words : Array UInt64) (facts : Facts)
    (ancestor : UInt64) (pending visited : List UInt64) : Bool :=
  match fuel, pending with
  | 0, _ | _, [] => false
  | _, _ =>
    let adj := buildAdjacency words facts
    inheritsFromLoop adj ancestor pending.toArray 0 (Std.HashSet.ofList visited) fuel

def allowsSubclass (ownerIsCompanion jvmStatic : Bool) : Bool :=
  !ownerIsCompanion || jvmStatic

def candidateMatches (candidate scopeOwner : UInt64) (ownerIsCompanion jvmStatic : Bool)
    (words : Array UInt64) (facts : Facts) : Bool :=
  candidate == scopeOwner ||
    (allowsSubclass ownerIsCompanion jvmStatic &&
      inheritsFrom (facts.edgeCount + 2) words facts scopeOwner [candidate] [candidate])

def selectFirstProtectedOwner (candidates : List UInt64) (scopeOwner : UInt64)
    (ownerIsCompanion jvmStatic : Bool) (words : Array UInt64) (facts : Facts) : Option UInt64 :=
  match candidates with
  | [] => none
  | candidate :: rest =>
    if candidateMatches candidate scopeOwner ownerIsCompanion jvmStatic words facts then
      some candidate
    else
      selectFirstProtectedOwner rest scopeOwner ownerIsCompanion jvmStatic words facts

def selectProtectedOwner (words : Array UInt64) (facts : Facts) (scopeOwner : UInt64)
    (ownerIsCompanion jvmStatic : Bool) : Option UInt64 :=
  let candidates := (List.range facts.chainCount).map fun index =>
    wordAt words (facts.chainOffset + index)
  selectFirstProtectedOwner candidates scopeOwner ownerIsCompanion jvmStatic words facts

def receiverAllowed (words : Array UInt64) (facts : Facts) (enclosingClass receiverClass : UInt64) : Bool :=
  receiverClass == enclosingClass ||
    inheritsFrom (facts.edgeCount + 2) words facts enclosingClass [receiverClass] [receiverClass]

def classpathReceiverAllowed (isClasspathStub receiverIsExplicit hasReceiverClass receiverMatches : Bool) : Bool :=
  !(isClasspathStub && receiverIsExplicit) || (hasReceiverClass && receiverMatches)

def protectedAccess (words : Array UInt64) (declaringOwner companionContainer : UInt64)
    (ownerIsCompanion jvmStatic isClasspathStub receiverIsExplicit hasReceiverClass : Bool)
    (enclosingClass receiverClass : UInt64) : Bool :=
  match decodeFacts words with
  | none => false
  | some facts =>
    let scopeOwner := if ownerIsCompanion then companionContainer else declaringOwner
    let ownerSelected := (selectProtectedOwner words facts scopeOwner ownerIsCompanion jvmStatic).isSome
    let receiverMatches := receiverAllowed words facts enclosingClass receiverClass
    ownerSelected && classpathReceiverAllowed isClasspathStub receiverIsExplicit hasReceiverClass receiverMatches

theorem companion_access_requires_lexical_owner (candidate scopeOwner : UInt64)
    (words : Array UInt64) (facts : Facts) :
    candidateMatches candidate scopeOwner true false words facts = (candidate == scopeOwner) := by
  simp [candidateMatches, allowsSubclass]

theorem jvm_static_companion_allows_subclass (candidate scopeOwner : UInt64)
    (words : Array UInt64) (facts : Facts) :
    candidateMatches candidate scopeOwner true true words facts =
      (candidate == scopeOwner || inheritsFrom (facts.edgeCount + 2) words facts scopeOwner [candidate] [candidate]) := by
  simp [candidateMatches, allowsSubclass]

theorem ordinary_protected_access_allows_subclass (candidate scopeOwner : UInt64)
    (words : Array UInt64) (facts : Facts) :
    candidateMatches candidate scopeOwner false false words facts =
      (candidate == scopeOwner || inheritsFrom (facts.edgeCount + 2) words facts scopeOwner [candidate] [candidate]) := by
  simp [candidateMatches, allowsSubclass]

theorem first_matching_parent_is_selected (candidate scopeOwner : UInt64)
    (rest : List UInt64) (words : Array UInt64) (facts : Facts)
    (ownerIsCompanion jvmStatic : Bool)
    (matchProof : candidateMatches candidate scopeOwner ownerIsCompanion jvmStatic words facts = true) :
    selectFirstProtectedOwner (candidate :: rest) scopeOwner ownerIsCompanion jvmStatic words facts =
      some candidate := by
  simp [selectFirstProtectedOwner, matchProof]

theorem explicit_classpath_receiver_is_required (hasReceiverClass receiverMatches : Bool) :
    classpathReceiverAllowed true true hasReceiverClass receiverMatches =
      (hasReceiverClass && receiverMatches) := by
  cases hasReceiverClass <;> cases receiverMatches <;> rfl

theorem source_receiver_is_unconstrained (hasReceiverClass receiverMatches : Bool) :
    classpathReceiverAllowed false true hasReceiverClass receiverMatches = true := by
  cases hasReceiverClass <;> cases receiverMatches <;> rfl

theorem implicit_classpath_receiver_is_unconstrained (hasReceiverClass receiverMatches : Bool) :
    classpathReceiverAllowed true false hasReceiverClass receiverMatches = true := by
  cases hasReceiverClass <;> cases receiverMatches <;> rfl

end ParserProofs.ProtectedAccess
