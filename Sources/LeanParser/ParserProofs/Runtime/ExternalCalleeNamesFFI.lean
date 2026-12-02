import ParserProofs.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.Runtime.ExternalCalleeNamesFFI

open ParserProofs.ExternalCalleeNames

@[export kswiftk_lean_parser_callee_entry_key]
def entryKeyFrom (rawKey canonicalStringLengthKey kind argumentCount : UInt64) : UInt64 :=
  UInt64.ofNat (effectiveEntryKey rawKey.toNat canonicalStringLengthKey.toNat
    (decodeCalleeKind kind) argumentCount.toNat)

@[export kswiftk_lean_parser_callee_primitive_alias]
def primitiveAliasFrom (kind hasValidResolvedSymbol : UInt64) : UInt64 :=
  encodePrimitiveAlias (primitiveAlias (decodeCalleeKind kind) (hasValidResolvedSymbol != 0))

end ParserProofs.Runtime.ExternalCalleeNamesFFI
