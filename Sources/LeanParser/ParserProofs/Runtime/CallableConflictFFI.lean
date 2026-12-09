import ParserProofs.CallableConflict

namespace ParserProofs.Runtime.CallableConflictFFI

open ParserProofs.CallableConflict

def decodeDeclaration (flags : UInt8) : Declaration where
  isExpect := flags &&& 1 != 0
  isActual := flags &&& 2 != 0
  isSynthetic := flags &&& 4 != 0
  isPrivate := flags &&& 8 != 0
  isTopLevel := flags &&& 16 != 0
  isImported := flags &&& 32 != 0
  isBundledStdlib := flags &&& 64 != 0

@[export kswiftk_lean_callable_conflict_comparison]
def compare (incoming existing context : UInt8) : UInt8 :=
  match comparison (decodeDeclaration incoming) (decodeDeclaration existing)
      (context &&& 1 != 0) (context &&& 2 != 0) (context &&& 4 != 0) with
  | .skip => 0
  | .source => 1
  | .jvmErased => 2

end ParserProofs.Runtime.CallableConflictFFI
