import ParserProofs.CoroutineReachability

namespace ParserProofs.JVMDataObjectSynthesis

structure Nominal where
  methods : List (Nat × Bool)
  parents : List Nat

def declaration (method : Nat) (nominal : Nominal) : Option Bool :=
  (nominal.methods.find? fun decl => decl.1 == method).map Prod.snd

def searchGraph (method : Nat) (nominals : Array Nominal) : CoroutineReachability.Graph :=
  nominals.map fun nominal =>
    match declaration method nominal with
    | some _ => []
    | none => nominal.parents

def shouldSynthesize (method : Nat) (nominals : Array Nominal) : Bool :=
  !(CoroutineReachability.blockOrder (searchGraph method nominals)).any fun index =>
    (nominals[index]?.bind (declaration method)) == some true

theorem search_stops_at_declaration (method : Nat) (nominals : Array Nominal)
    (index : Nat) (bound : index < nominals.size) (isFinal : Bool)
    (found : declaration method nominals[index] = some isFinal) :
    (searchGraph method nominals)[index]? = some [] := by
  simp [searchGraph, bound, found]

theorem no_synthesis_iff_reachable_final (method : Nat) (nominals : Array Nominal) :
    shouldSynthesize method nominals = false ↔ ∃ index,
      CoroutineReachability.Reachable (searchGraph method nominals) index ∧
      nominals[index]?.bind (declaration method) = some true := by
  simp [shouldSynthesize, List.any_eq_true, CoroutineReachability.mem_blockOrder]

end ParserProofs.JVMDataObjectSynthesis
