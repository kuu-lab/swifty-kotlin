import ParserProofs.InlineSnapshotScheduling

namespace ParserProofs.InlineSnapshotScheduling

private def traceSchedule (roots : Array Symbol) (graph : Symbol → Array Dependency) :
    Array Symbol × Array Symbol :=
  (schedule (m := StateM (Array Symbol)) roots fun symbol => do
    modify (·.push symbol)
    return graph symbol).run #[]

private def diamond : Symbol → Array Dependency
  | 0 => #[(3, false), (1, false)]
  | 1 | 3 => #[(2, true)]
  | _ => #[]

theorem visitsDependenciesBeforeOtherRoots :
    traceSchedule #[0, 1, 3, 4] diamond = (#[3, 1, 0], #[0, 3, 2, 1, 4]) := by
  native_decide

private def cycles : Symbol → Array Dependency
  | 0 => #[(1, false)]
  | 1 => #[(0, false), (2, true), (2, false)]
  | 3 => #[(3, true)]
  | 4 => #[(5, false)]
  | 5 => #[(4, false)]
  | _ => #[]

theorem finishesCyclesAndPropagatesOnlyBodylessCalls :
    traceSchedule #[1, 0, 3, 4, 5] cycles = (#[0, 1, 3], #[1, 0, 2, 3, 4, 5]) := by
  native_decide

theorem emptyRootsDoNotReadDependencies :
    traceSchedule #[] cycles = (#[], #[]) := by
  native_decide

end ParserProofs.InlineSnapshotScheduling
