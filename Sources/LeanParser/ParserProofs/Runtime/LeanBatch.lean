set_option warningAsError true

namespace ParserProofs.Runtime.LeanBatch

@[extern "kswiftk_lean_batch_read"]
opaque read (context index : USize) : IO UInt64

@[extern "kswiftk_lean_batch_append"]
opaque append (context : USize) (value : UInt64) : IO Unit

end ParserProofs.Runtime.LeanBatch
