import Std.Data.HashSet

namespace ParserProofs.NearestOverrideCandidates

@[specialize] def collectWith [Monad m]
    (parents localMatchesAt : UInt32 → m (Array UInt32)) (owner : UInt32) : m (Array UInt32) := do
  let mut visited : Std.HashSet UInt32 := ({} : Std.HashSet UInt32).insert owner
  let mut pending := (← parents owner).toList
  let mut candidates := #[]
  repeat
    let current :: siblings := pending | break
    pending := siblings
    unless visited.contains current do
      visited := visited.insert current
      let localMatches ← localMatchesAt current
      if localMatches.isEmpty then
        pending := (← parents current).toList ++ siblings
      else
        candidates := candidates ++ localMatches
  return candidates

end ParserProofs.NearestOverrideCandidates
