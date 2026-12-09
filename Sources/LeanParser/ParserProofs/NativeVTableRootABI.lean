set_option warningAsError true

namespace ParserProofs.NativeVTableRootABI

structure Candidate where
  vtableSlot : Nat
  nominalDistance : Option Nat
  symbolID : Nat
  hasRecoverableABI : Bool
  deriving BEq, Repr

def eligible (slot : Nat) (candidate : Candidate) : Bool :=
  candidate.vtableSlot == slot && candidate.nominalDistance.isSome && candidate.hasRecoverableABI

def outranks (candidate incumbent : Candidate) : Bool :=
  match candidate.nominalDistance, incumbent.nominalDistance with
  | some candidateDistance, some incumbentDistance =>
      candidateDistance > incumbentDistance ||
        (candidateDistance == incumbentDistance && candidate.symbolID > incumbent.symbolID)
  | some _, none => true
  | _, _ => false

private def consider (slot : Nat) (best : Option (Candidate × Nat))
    (entry : Candidate × Nat) : Option (Candidate × Nat) :=
  let (candidate, _) := entry
  if !eligible slot candidate then
    best
  else
    match best with
    | none => some entry
    | some (incumbent, _) => if outranks candidate incumbent then some entry else best

def selectRootCandidateIndex (slot : Nat) (candidates : List Candidate) : Option Nat :=
  (candidates.zipIdx.foldl (consider slot) none).map Prod.snd

end ParserProofs.NativeVTableRootABI
