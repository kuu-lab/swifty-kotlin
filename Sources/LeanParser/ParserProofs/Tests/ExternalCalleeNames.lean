import ParserProofs.ExternalCalleeNames

set_option warningAsError true

namespace ParserProofs.ExternalCalleeNames.Tests

#eval effectiveEntryKey 42 99 .stringLength 1 == 99
#eval effectiveEntryKey 42 99 .stringLength 2 == 42
#eval effectiveEntryKey 42 99 .ordinary 1 == 42
#eval primitiveAlias .bitwiseAnd true == .none
#eval primitiveAlias .bitwiseAnd false == .bitwiseAnd
#eval primitiveAlias .doubleRoundToInt true == .doubleRoundToInt
#eval primitiveAlias .ordinary false == .none
#eval encodePrimitiveAlias (primitiveAlias .assertLazy false) == 9

end ParserProofs.ExternalCalleeNames.Tests
