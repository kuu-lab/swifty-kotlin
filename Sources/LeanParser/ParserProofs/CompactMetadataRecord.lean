import Init.Data.List.Find
import Init.Data.UInt.Lemmas

namespace ParserProofs.CompactMetadataRecord

abbrev wordCount : Nat := 10
def entrySize : Nat := wordCount * 8

structure WireRecord where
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

def WireRecord.words (wire : WireRecord) : List UInt64 :=
  [wire.word0, wire.word1, wire.word2, wire.word3, wire.word4,
    wire.word5, wire.word6, wire.word7,
    wire.word8, wire.word9]

def pack (low high : UInt32) : UInt64 :=
  low.toUInt64 ||| (high.toUInt64 <<< 32)

def low32 (word : UInt64) : UInt32 := word.toUInt32
def high32 (word : UInt64) : UInt32 := (word >>> 32).toUInt32

-- ABI tags use Swift-side alphabetical order. The values below are v3 wire IDs.
def kindCodes : List UInt32 := [5, 11, 1, 8, 4, 10, 7, 2, 15, 14, 3, 0, 9, 6, 12, 13]
def visibilityCodes : List UInt32 := [2, 1, 3, 0]

def kindToWire (tag : UInt32) : UInt32 := kindCodes[tag.toNat]?.getD 0
def visibilityToWire (tag : UInt32) : UInt32 := visibilityCodes[tag.toNat]?.getD 0

def kindFromWire (id : UInt32) : Option Nat := kindCodes.idxOf? id
def visibilityFromWire (id : UInt32) : Option Nat := visibilityCodes.idxOf? id

abbrev absent : UInt64 := 0xffffffffffffffff

def optionalToWire (id : UInt64) : UInt32 :=
  if id == absent then 0 else id.toUInt32

def optionalFromWire (id : UInt32) : UInt64 :=
  if id == 0 then absent else id.toUInt64

def setterBits (tag : UInt64) : UInt32 :=
  if tag == absent then 0 else (visibilityToWire tag.toUInt32 + 1) <<< 18

def setterFromFlags (flags : UInt32) : Option UInt64 :=
  let id := (flags >>> 18) &&& 7
  if id == 0 then some absent else (visibilityFromWire (id - 1)).map Nat.toUInt64

def endOffset (offset length : UInt64) : Nat := offset.toNat + length.toNat

def bodyRangeValid (offset length bodySize : UInt64) : Bool :=
  length != 0 && endOffset offset length ≤ bodySize.toNat

end ParserProofs.CompactMetadataRecord
