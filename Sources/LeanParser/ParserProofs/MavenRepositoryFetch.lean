set_option warningAsError true

namespace ParserProofs.MavenRepositoryFetch

inductive CacheDecision where
  | returnCached
  | returnMissing
  | rejectOffline
  | searchRepositories
  deriving DecidableEq

def decideCache (hasArtifact hasMarker offline : Bool) : CacheDecision :=
  if hasArtifact then .returnCached
  else if hasMarker then .returnMissing
  else if offline then .rejectOffline
  else .searchRepositories

theorem cache_priority (hasMarker offline : Bool) :
    decideCache true hasMarker offline = .returnCached ∧
    decideCache false true offline = .returnMissing ∧
    decideCache false false true = .rejectOffline ∧
    decideCache false false false = .searchRepositories := by
  simp [decideCache]

inductive SearchDecision where
  | tryRepository
  | storeArtifact
  | markMissing
  | returnMissing
  deriving DecidableEq

def decideSearch (found hasNext : Bool) (suffix : String) : SearchDecision :=
  if found then .storeArtifact
  else if hasNext then .tryRepository
  else if suffix == ".module" then .markMissing
  else .returnMissing

theorem download_ends_search (hasNext : Bool) (suffix : String) :
    decideSearch true hasNext suffix = .storeArtifact := by
  simp [decideSearch]

theorem absent_with_repositories_advances (suffix : String) :
    decideSearch false true suffix = .tryRepository := by
  simp [decideSearch]

theorem mark_missing_iff (found hasNext : Bool) (suffix : String) :
    decideSearch found hasNext suffix = .markMissing ↔
      found = false ∧ hasNext = false ∧ suffix = ".module" := by
  cases found <;> cases hasNext <;> simp [decideSearch] <;>
    by_cases h : suffix = ".module" <;> simp [h]

end ParserProofs.MavenRepositoryFetch
