import ParserProofs.CoroutineReachability

namespace ParserProofs.DependencyRecompilation

open ParserProofs.CoroutineReachability (Graph Reachable blockOrder mem_blockOrder)

structure DGFile where
  provided : List Nat
  depended : List Nat
  package : Option Nat
  wildcards : List Nat

def dgFileNode (file : Nat) : Nat := file + 1

def dgSymbolNode (fileCount symbol : Nat) : Nat := 1 + fileCount + symbol

def dgPackageNode (fileCount symbolCount package : Nat) : Nat :=
  1 + fileCount + symbolCount + package

def dgNodeCount (fileCount symbolCount packageCount : Nat) : Nat :=
  1 + fileCount + symbolCount + packageCount

private def dgFilesUsingWildcard (files : Array DGFile) (allFiles : Array Nat) (package : Nat) : List Nat :=
  allFiles.toList.filterMap fun file =>
    if package ∈ (files[file]?.map DGFile.wildcards).getD [] then
      some (dgFileNode file)
    else
      none

private def dgFilesDependingOnSymbol (files : Array DGFile) (allFiles : Array Nat) (symbol : Nat) : List Nat :=
  allFiles.toList.filterMap fun file =>
    if symbol ∈ (files[file]?.map DGFile.depended).getD [] then
      some (dgFileNode file)
    else
      none

private def dgFileEdges (files : Array DGFile) (symbolCount file : Nat) : List Nat :=
  match files[file]? with
  | none => []
  | some record =>
    record.provided.map (dgSymbolNode files.size) ++
      (match record.package with
       | some package => [dgPackageNode files.size symbolCount package]
       | none => [])

private def dgRow (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) (node : Nat) : List Nat :=
  let fileCount := files.size
  if node == 0 then
    changed.map dgFileNode ++ dgFilesUsingWildcard files allFiles 0
  else if node <= fileCount then
    dgFileEdges files symbolCount (node - 1)
  else if node < 1 + fileCount + symbolCount then
    dgFilesDependingOnSymbol files allFiles (node - (1 + fileCount))
  else if node < dgNodeCount fileCount symbolCount packageCount then
    dgFilesUsingWildcard files allFiles (node - (1 + fileCount + symbolCount))
  else
    []

/-- Dependency graph used for recompilation closure. Node 0 is the artificial
root; file, symbol and package nodes follow in that order. Empty-package
wildcard users are root successors, matching the legacy Swift seeding rule. -/
def dgGraph (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) : Graph :=
  let nodeCount := dgNodeCount files.size symbolCount packageCount
  ((List.range nodeCount).map fun node =>
    dgRow files symbolCount packageCount changed allFiles node).toArray

/-- Returns positions in `allFiles`, preserving its order. `allFiles` contains
file-node indices in the union file table; changed files missing from it still
seed the graph through the root but cannot appear in the result. -/
def dgAffectedPositions (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) : List Nat :=
  match changed with
  | [] => []
  | _ =>
    let graph := dgGraph files symbolCount packageCount changed allFiles
    let reachable := blockOrder graph
    (List.range allFiles.size).filter fun position =>
      dgFileNode ((allFiles[position]?).getD 0) ∈ reachable

theorem dgAffectedPositions_empty (files : Array DGFile) (symbolCount packageCount : Nat)
    (allFiles : Array Nat) :
    dgAffectedPositions files symbolCount packageCount [] allFiles = [] := rfl

theorem mem_dgAffectedPositions {files : Array DGFile} {symbolCount packageCount : Nat}
    {changed : List Nat} {allFiles : Array Nat} {position : Nat} (nonempty : changed ≠ []) :
    position ∈ dgAffectedPositions files symbolCount packageCount changed allFiles ↔
      position < allFiles.size ∧
        Reachable (dgGraph files symbolCount packageCount changed allFiles)
          (dgFileNode ((allFiles[position]?).getD 0)) := by
  cases changed with
  | nil => contradiction
  | cons head tail =>
    simp [dgAffectedPositions, mem_blockOrder]

theorem dgAffectedPositions_sorted (files : Array DGFile) (symbolCount packageCount : Nat)
    (changed : List Nat) (allFiles : Array Nat) :
    (dgAffectedPositions files symbolCount packageCount changed allFiles).Pairwise (· < ·) := by
  simp only [dgAffectedPositions]
  split
  · simp
  · exact List.Pairwise.sublist List.filter_sublist List.pairwise_lt_range

end ParserProofs.DependencyRecompilation
