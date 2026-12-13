import ParserProofs.NearestOverrideCandidates

namespace ParserProofs.Runtime.NearestOverrideCandidatesFFI

@[extern "kswiftk_lean_nearest_override_read_members"]
opaque readMembers (context : USize) (owner : UInt32) (wantMatches : Bool) : IO (Array UInt32)

@[export kswiftk_lean_nearest_override_compute]
def compute (context : USize) (owner : UInt32) : IO (Array UInt32) :=
  NearestOverrideCandidates.collectWith
    (fun node => readMembers context node false)
    (fun node => readMembers context node true)
    owner

end ParserProofs.Runtime.NearestOverrideCandidatesFFI
