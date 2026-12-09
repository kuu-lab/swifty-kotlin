import ParserProofs.IndexedOperatorExtension

namespace ParserProofs.Runtime.IndexedOperatorExtensionFFI

open ParserProofs.IndexedOperatorExtension

@[extern "kswiftk_lean_indexed_operator_extension_query"]
opaque query (context : USize) (index : USize) : UInt8

def tierIndex : Tier → USize
  | .local => 0 | .member => 1 | .scoped => 2 | .synthetic => 3 | .bundled => 4

def factIndex : CandidateFact → USize
  | .isOperatorFunction => 0 | .hasMemberOwner => 1 | .isSynthetic => 2
  | .isImported => 3 | .hasPropertyParent => 4 | .declaresReceiver => 5
  | .isHidden => 6 | .isAccessible => 7 | .isReplacedExpect => 8
  | .receiverMatches => 9 | .isDslBlocked => 10 | .isViable => 11

@[export kswiftk_lean_indexed_operator_extension_compute]
def compute (mode : UInt8) (argument context : USize) : UInt8 :=
  let lookup := fun index => query context index != 0
  let fact := fun key => lookup (factIndex key)
  let result := match mode with
    | 0 => (firstTier fun tier => lookup (tierIndex tier)).isSome
    | 1 => (firstMemberGroup (fun index => lookup (USize.ofNat index)) 0 argument.toNat).isSome
    | 2 => eligible .ordinary (argument != 0) fact
    | 3 => eligible .member false fact
    | 4 => eligible .synthetic (argument != 0) fact
    | _ => false
  if result then 1 else 0

end ParserProofs.Runtime.IndexedOperatorExtensionFFI
