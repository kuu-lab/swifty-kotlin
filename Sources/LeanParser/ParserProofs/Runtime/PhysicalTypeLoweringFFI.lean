import ParserProofs.PhysicalTypeLowering

set_option warningAsError true

namespace ParserProofs.Runtime.PhysicalTypeLoweringFFI

@[export kswiftk_lean_parser_physical_repr]
def reprFrom (isStringStruct : UInt64) : UInt64 :=
  encodeRepr (physicalRepr (isStringStruct != 0))

@[export kswiftk_lean_parser_physical_field_index]
def fieldIndexFrom (field : UInt64) : UInt64 :=
  let decoded :=
    if field = 0 then StringField.data
    else if field = 1 then StringField.length
    else if field = 2 then StringField.byteCount
    else StringField.hash
  UInt64.ofNat (fieldIndex decoded)

end ParserProofs.Runtime.PhysicalTypeLoweringFFI
