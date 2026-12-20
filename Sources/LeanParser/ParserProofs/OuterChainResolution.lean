import Std.Data.HashSet.Lemmas

namespace ParserProofs.OuterChainResolution

inductive ReceiverMatch where
  | unrelated
  | exact
  | subtype
  deriving DecidableEq

structure Capture where
  load : Nat
  kind : ReceiverMatch

structure Node where
  receiverType : Nat
  kind : ReceiverMatch
  directCapture : Option Nat
  outerLink : Option Nat
  receiverCaptures : List Capture

def selectCapture (captures : List Capture) (allowSubtype : Bool) : Option Nat :=
  let first (kind : ReceiverMatch) :=
    captures.findSome? fun capture => if capture.kind = kind then some capture.load else none
  (first .exact).orElse fun () => if allowSubtype then first .subtype else none

def resolve (allowSubtype : Bool) (visited : List Nat) : List Node → Option (List Nat)
  | [] => none
  | node :: rest =>
    if visited.contains node.receiverType then none
    else if node.kind == .exact || (allowSubtype && node.kind == .subtype) then some []
    else if let some load := node.directCapture then some [load]
    else if let some load := node.outerLink then
      (resolve allowSubtype (node.receiverType :: visited) rest).map (load :: ·)
    else (selectCapture node.receiverCaptures allowSubtype).map (· :: [])

private def resolveFastGo (allowSubtype : Bool) (visited : Std.HashSet Nat)
    (acc : List Nat) : List Node → Option (List Nat)
  | [] => none
  | node :: rest =>
    if visited.contains node.receiverType then none
    else if node.kind == .exact || (allowSubtype && node.kind == .subtype) then some acc.reverse
    else if let some load := node.directCapture then some (load :: acc).reverse
    else if let some load := node.outerLink then
      resolveFastGo allowSubtype (visited.insert node.receiverType) (load :: acc) rest
    else (selectCapture node.receiverCaptures allowSubtype).map (fun load => (load :: acc).reverse)

private def resolveFast (allowSubtype : Bool) (visited : List Nat) (nodes : List Node) :
    Option (List Nat) :=
  resolveFastGo allowSubtype (Std.HashSet.ofList visited) [] nodes

private theorem resolveFastGo_eq (allowSubtype : Bool) (visited : List Nat)
    (set : Std.HashSet Nat) (acc : List Nat) (nodes : List Node)
    (hset : ∀ k, set.contains k = visited.contains k) :
    resolveFastGo allowSubtype set acc nodes =
      (resolve allowSubtype visited nodes).map (acc.reverse ++ ·) := by
  induction nodes generalizing visited set acc with
  | nil => simp [resolveFastGo, resolve]
  | cons node rest ih =>
    rw [resolveFastGo, resolve, hset node.receiverType]
    by_cases hvis : visited.contains node.receiverType = true
    · simp [List.contains_iff_mem.mp hvis]
    · simp only [hvis, Bool.false_eq_true, ↓reduceIte]
      by_cases hmatch : (node.kind == .exact || (allowSubtype && node.kind == .subtype)) = true
      · simp [hmatch]
      · simp only [hmatch, Bool.false_eq_true, ↓reduceIte]
        cases hdir : node.directCapture with
        | some load => simp
        | none =>
          cases houter : node.outerLink with
          | some load =>
            dsimp only
            have hset' : ∀ k, (set.insert node.receiverType).contains k =
                (node.receiverType :: visited).contains k := by
              intro k
              by_cases hk : k = node.receiverType <;> simp [hk, Ne.symm, hset k]
            have h := ih (node.receiverType :: visited) (set.insert node.receiverType) (load :: acc) hset'
            rw [h]
            cases resolve allowSubtype (node.receiverType :: visited) rest <;>
              simp [List.append_assoc]
          | none =>
            cases selectCapture node.receiverCaptures allowSubtype <;> simp

@[csimp] private theorem resolve_eq_fast : @resolve = @resolveFast := by
  funext allowSubtype visited nodes
  symm
  have h := resolveFastGo_eq allowSubtype visited (Std.HashSet.ofList visited) [] nodes (by simp)
  simpa [resolveFast] using h

theorem revisit_rejected (allowSubtype : Bool) (node : Node) (rest : List Node)
    (visited : List Nat) :
    resolve allowSubtype (node.receiverType :: visited) (node :: rest) = none := by
  simp [resolve]

theorem exact_capture_preferred (allowSubtype : Bool) (subtypeLoad exactLoad : Nat)
    (rest : List Capture) :
    selectCapture (⟨subtypeLoad, .subtype⟩ :: ⟨exactLoad, .exact⟩ :: rest) allowSubtype =
      some exactLoad := by
  simp [selectCapture, List.findSome?, Option.orElse]

theorem missing_outer_path_has_no_loads (allowSubtype : Bool) (receiver load : Nat)
    (captures : List Capture) :
    resolve allowSubtype [] [⟨receiver, .unrelated, none, some load, captures⟩] = none := by
  cases allowSubtype <;> rfl

end ParserProofs.OuterChainResolution
