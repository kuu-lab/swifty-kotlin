import ParserProofs.TypeAliasToDisplay

set_option warningAsError true

namespace ParserProofs.Tests.TypeAliasCycles

open ParserProofs.TypeAliasCycles

private def chain (size : Nat) : Graph :=
  (List.range size).toArray.map fun node => if node + 1 < size then [node + 1] else []

#guard detectWithWorklist (chain 8192) == some []
#guard detectWithWorklist #[[1, 2], [3], [3], []] == some []
#guard detectWithWorklist #[[1], [0], [1], [4], []] == some [0, 1, 2]

end ParserProofs.Tests.TypeAliasCycles
