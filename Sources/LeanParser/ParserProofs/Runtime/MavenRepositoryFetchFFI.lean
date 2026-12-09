import ParserProofs.MavenRepositoryFetch

namespace ParserProofs.Runtime.MavenRepositoryFetchFFI

open ParserProofs.MavenRepositoryFetch

@[export kswiftk_lean_maven_repository_cache_decision]
def cacheDecision (hasArtifact hasMarker offline : Bool) : IO UInt64 :=
  pure <| match decideCache hasArtifact hasMarker offline with
  | .returnCached => 0
  | .returnMissing => 1
  | .rejectOffline => 2
  | .searchRepositories => 3

@[export kswiftk_lean_maven_repository_search_decision]
def searchDecision (found hasNext : Bool) (suffix : String) : IO UInt64 :=
  pure <| match decideSearch found hasNext suffix with
  | .tryRepository => 0
  | .storeArtifact => 1
  | .markMissing => 2
  | .returnMissing => 3

end ParserProofs.Runtime.MavenRepositoryFetchFFI
