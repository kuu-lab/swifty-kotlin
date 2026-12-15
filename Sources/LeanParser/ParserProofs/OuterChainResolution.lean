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
