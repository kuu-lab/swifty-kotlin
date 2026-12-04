import ParserProofs.TypeAliasCycles

/-!
Inline-call graph recursion reachability.

The production input is a finite directed graph whose nodes are inline-function
table positions and whose edges are resolved direct calls.  In such a finite
graph, `¬ Acc edge node` means precisely that some forward path from `node` is
infinite; equivalently, the node can reach a closed path of length at least one.
The computation reuses the proved worklist/peeling detector from
`TypeAliasCycles`, whose orientation is already outgoing-call reachability.
-/

namespace ParserProofs.InlineRecursiveCallees

abbrev IRCGraph := ParserProofs.TypeAliasCycles.Graph

/-- Semantic property required of a node in the result: a finite-graph search
from it cannot terminate because it reaches a positive-length cycle. -/
def ircReachesPositiveCycle (graph : IRCGraph) (node : Nat) : Prop :=
  ¬ Acc (ParserProofs.TypeAliasCycles.edge graph) node

/-- Positions of all functions that reach recursion in the direct-call graph. -/
def ircRecursiveCallees (graph : IRCGraph) : List Nat :=
  ParserProofs.TypeAliasCycles.detect graph

theorem mem_ircRecursiveCallees {graph : IRCGraph} {node : Nat}
    (valid : node < graph.size) :
    node ∈ ircRecursiveCallees graph ↔ ircReachesPositiveCycle graph node := by
  exact ParserProofs.TypeAliasCycles.detect_iff_not_accessible graph node valid

theorem ircRecursiveCallees_empty :
    ircRecursiveCallees #[] = [] := by
  native_decide

end ParserProofs.InlineRecursiveCallees
