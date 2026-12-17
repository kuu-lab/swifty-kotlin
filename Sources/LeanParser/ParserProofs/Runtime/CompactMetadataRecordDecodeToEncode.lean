import ParserProofs.CompactMetadataRecord

set_option warningAsError true

-- Each source is wrapped in `section` so a top-level `open` stays inside that source.

section
namespace ParserProofs.Runtime.CompactMetadataRecordDecode

open ParserProofs.CompactMetadataRecord

structure Input where
  word0 : UInt64
  word1 : UInt64
  word2 : UInt64
  word3 : UInt64
  word4 : UInt64
  word5 : UInt64
  word6 : UInt64
  word7 : UInt64
  word8 : UInt64
  word9 : UInt64
  bodySize : UInt64
  stringCount : UInt32

structure Result where
  valid : Bool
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
  deriving Inhabited

def decode (input : Input) : Option Result := do
  let wireKind := low32 input.word3
  let kind ← kindFromWire wireKind
  let visibility ← visibilityFromWire (high32 input.word3)
  let flags := high32 input.word2
  let setter ← setterFromFlags flags
  if flags >>> 22 != 0 || ((flags >>> 16) &&& 3) == 3 ||
      (((flags >>> 21) &&& 1) != 0 && wireKind != 8) ||
      !bodyRangeValid input.word0 input.word1 input.bodySize then
    none
  else
    let fqName := low32 input.word4
    let mangledName := high32 input.word4
    let receiverOwner := low32 input.word5
    let defaultStub := high32 input.word5
    let externalName := low32 input.word6
    let receiverType := high32 input.word6
    let getter := low32 input.word7
    let typeParameters := high32 input.word7
    let companion := low32 input.word8
    let objectInit := high32 input.word8
    let companionInit := low32 input.word9
    let enumInit := high32 input.word9
    if fqName == 0 ||
        [fqName, mangledName, receiverOwner, defaultStub, externalName, receiverType,
          getter, typeParameters, companion, objectInit, companionInit, enumInit].any
            (· >= input.stringCount) then
      none
    else
      some {
        valid := true
        offset := input.word0
        length := input.word1
        arity := low32 input.word2
        flags := flags
        kind := kind.toUInt32
        visibility := visibility.toUInt32
        setterVisibility := setter
        fqName := fqName
        mangledName := mangledName
        receiverOwner := optionalFromWire receiverOwner
        defaultStub := optionalFromWire defaultStub
        externalName := optionalFromWire externalName
        receiverType := optionalFromWire receiverType
        getter := optionalFromWire getter
        typeParameters := optionalFromWire typeParameters
        companion := optionalFromWire companion
        objectInit := optionalFromWire objectInit
        companionInit := optionalFromWire companionInit
        enumInit := optionalFromWire enumInit
      }

-- @describe word ParserProofs.Runtime.CompactMetadataRecordDecode.run
def run (input : Input) : Result := (decode input).getD default

end ParserProofs.Runtime.CompactMetadataRecordDecode
end

section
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

-- @describe word ParserProofs.Runtime.CompactMetadataRecordEncode.run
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
end
