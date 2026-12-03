import ParserProofs.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.Runtime.ExternalCalleeNamesFFI

open ParserProofs.ExternalCalleeNames

@[export kswiftk_lean_parser_callee_entry_key]
def entryKeyFrom (rawKey canonicalStringLengthKey kind argumentCount : UInt64) : UInt64 :=
  UInt64.ofNat (effectiveEntryKey rawKey.toNat canonicalStringLengthKey.toNat
    (decodeCalleeKind kind) argumentCount.toNat)


end ParserProofs.Runtime.ExternalCalleeNamesFFI
