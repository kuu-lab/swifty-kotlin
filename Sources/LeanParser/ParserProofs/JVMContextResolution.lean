namespace ParserProofs.JVMContextResolution

inductive Query where
  | boundReceiver
  | local (scope : Nat)
  | implicit (index : Nat)
  deriving DecidableEq

private def matchLast [Monad m] (probe : Nat → m Bool) : Nat → m Bool
  | 0 => pure false
  | index + 1 => do
    if ← probe index then return true
    matchLast probe index

def resolve [Monad m] (probe : Query → m Bool) (hasBoundSymbol : Bool)
    (scopeCount implicitCount : Nat) : m Bool := do
  if hasBoundSymbol then
    if ← probe .boundReceiver then return true
    if ← matchLast (probe ∘ .local) scopeCount then return true
  matchLast (probe ∘ .implicit) implicitCount

theorem boundReceiverWins (probe : Query → Bool) (scopeCount implicitCount : Nat)
    (available : probe .boundReceiver = true) :
    resolve (m := Id) probe true scopeCount implicitCount = true := by
  simp [resolve, available, bind, pure]

theorem absentSymbolSkipsBoundLookup (probe : Query → Bool) (scopeCount implicitCount : Nat) :
    resolve (m := Id) probe false scopeCount implicitCount =
      matchLast (m := Id) (probe ∘ .implicit) implicitCount := rfl

end ParserProofs.JVMContextResolution
