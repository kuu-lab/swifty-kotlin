import ParserProofs.NominalLayoutOrder

namespace ParserProofs.KlibDependencyOrder

structure Module where
  name : Nat
  dependencies : Array Nat
  deriving Inhabited

def plan (modules : Array Module) (emptyName : Nat) (implicitStdlib : Option Nat) : List Nat := Id.run do
  let mut firstByName : Std.HashMap Nat Nat := {}
  let mut roots := #[]
  for i in [:modules.size] do
    let name := modules[i]!.name
    if !firstByName.contains name then
      firstByName := firstByName.insert name i
      roots := roots.push i

  let mut graph : Array (List Nat) := #[]
  let mut edge := modules.size
  for module in modules do
    let mut children := []
    for dependency in module.dependencies do
      if dependency != emptyName then
        match firstByName[dependency]? with
        | some target => children := target :: children
        | none =>
          -- Each missing edge has its own leaf so postorder preserves warning order and repeats.
          if some dependency != implicitStdlib then
            children := edge :: children
      edge := edge + 1
    graph := graph.push children.reverse

  return (NominalLayoutOrder.plan (fun node => graph[node]?.getD []) roots.toList edge edge).order

end ParserProofs.KlibDependencyOrder
