import ParserProofs.CompactMetadataRecord

namespace ParserProofs.Runtime.CompactMetadataRecordEncode

open ParserProofs.CompactMetadataRecord

structure Input where
  offset : UInt64
  length : UInt64
  arity : UInt32
  flags : UInt32
  kind : UInt32
  visibility : UInt32
  setterVisibility : UInt64
  fqName : UInt32
  mangledName : UInt32
  receiverOwner : UInt64
  defaultStub : UInt64
  externalName : UInt64
  receiverType : UInt64
  getter : UInt64
  typeParameters : UInt64
  companion : UInt64
  objectInit : UInt64
  companionInit : UInt64
  enumInit : UInt64

-- @describe word
def run (input : Input) : WireRecord where
  word0 := input.offset
  word1 := input.length
  word2 := pack input.arity (input.flags ||| setterBits input.setterVisibility)
  word3 := pack (kindToWire input.kind) (visibilityToWire input.visibility)
  word4 := pack input.fqName input.mangledName
  word5 := pack (optionalToWire input.receiverOwner) (optionalToWire input.defaultStub)
  word6 := pack (optionalToWire input.externalName) (optionalToWire input.receiverType)
  word7 := pack (optionalToWire input.getter) (optionalToWire input.typeParameters)
  word8 := pack (optionalToWire input.companion) (optionalToWire input.objectInit)
  word9 := pack (optionalToWire input.companionInit) (optionalToWire input.enumInit)

end ParserProofs.Runtime.CompactMetadataRecordEncode
