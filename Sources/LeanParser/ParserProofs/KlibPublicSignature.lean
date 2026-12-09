namespace ParserProofs.KlibPublicSignature

inductive Signature where
  | common
  | accessor (property : UInt64)
  | composite (container inner : UInt64)
  | fileLocal
  | scopedLocal
  | local
  | file

inductive Failure where
  | depthLimit
  | decoding

def resolve [Monad m]
    (read : Nat → UInt64 → ExceptT Failure m Signature)
    (assemble : Nat → ExceptT Failure m Unit) :
    Nat → UInt64 → ExceptT Failure m Bool
  | 0, _ => throw .depthLimit
  | fuel + 1, index => do
    match ← read fuel index with
    | .fileLocal | .scopedLocal | .local | .file => return false
    | .common => pure ()
    | .accessor property =>
      unless ← resolve read assemble fuel property do return false
    | .composite container inner =>
      unless ← resolve read assemble fuel container do return false
      unless ← resolve read assemble fuel inner do return false
    assemble fuel
    return true

theorem depthLimitBeforeRead [Monad m]
    (read : Nat → UInt64 → ExceptT Failure m Signature)
    (assemble : Nat → ExceptT Failure m Unit) (index : UInt64) :
    resolve read assemble 0 index = throw .depthLimit :=
  rfl

theorem privateContainerSkipsInnerAndAssembly :
    (resolve (m := Id)
      (fun _ index => match index with
        | 0 => pure (.composite 1 2)
        | 1 => pure .fileLocal
        | _ => throw .decoding)
      (fun _ => throw .decoding) 2 0).run = .ok false :=
  rfl

theorem privatePropertySkipsAccessorAssembly :
    (resolve (m := Id)
      (fun _ index => match index with
        | 0 => pure (.accessor 1)
        | _ => pure .local)
      (fun _ => throw .decoding) 2 0).run = .ok false :=
  rfl

end ParserProofs.KlibPublicSignature
