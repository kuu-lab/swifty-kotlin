import ParserProofs.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.ExternalCalleeNames.Tests

#guard effectiveEntryKey 42 99 .stringLength 1 == 99
#guard effectiveEntryKey 42 99 .stringLength 2 == 42
#guard effectiveEntryKey 42 99 .ordinary 1 == 42
#guard primitiveAlias .bitwiseAnd true == .none
#guard primitiveAlias .bitwiseAnd false == .bitwiseAnd
#guard primitiveAlias .doubleRoundToInt true == .doubleRoundToInt
#guard primitiveAlias .ordinary false == .none
#guard encodePrimitiveAlias (primitiveAlias .assertLazy false) == 9

end ParserProofs.ExternalCalleeNames.Tests
