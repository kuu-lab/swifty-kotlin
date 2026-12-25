import ParserProofs.JVMNominalTypeValidationPlans
import Batteries.Data.List.Basic

/-
Whole-table export of the Java-to-Kotlin class map for the generated scan binding.
Output words: byte count, then little-endian packed bytes of
  u64 rowCount, rows*
  row := u64 kind, frame name, u64 tags, u64 columnCount, (u64 column, frame text)*
  frame := u64 byteCount, UTF-8 bytes
kind: 0 class binary name, 1 descriptor.
tags: 1 mapped, 2 java.lang exception, 4 supertype blocked, 8 supertype requires covered, 16 void.
column: 0 mappedType, 1 reference, 2 supertype, 3 signatureBase, 4 annotation, 5 primitive, 6 primitiveArray.
-/

namespace ParserProofs.Runtime.JVMJavaToKotlinClassMap

open ParserProofs.JVMJavaToKotlinClassMap

structure ScanInput where
  bytes : ByteArray

structure ScanResult where
  words : Array UInt64

def kindClass : Nat := 0
def kindDescriptor : Nat := 1

def tagMapped : Nat := 1
def tagJavaLangException : Nat := 2
def tagSupertypeBlocked : Nat := 4
def tagSupertypeRequiresCovered : Nat := 8
def tagVoid : Nat := 16

def columnMappedType : Nat := 0
def columnReference : Nat := 1
def columnSupertype : Nat := 2
def columnSignatureBase : Nat := 3
def columnAnnotation : Nat := 4
def columnPrimitive : Nat := 5
def columnPrimitiveArray : Nat := 6

structure Row where
  kind : Nat
  name : String
  tags : Nat
  columns : List (Nat × String)

def column (id : Nat) (text : Option String) : List (Nat × String) :=
  text.toList.map (id, ·)

def flag (bit : Nat) (on : Bool) : Nat := if on then bit else 0

def classRow (name : String) : Row :=
  let rule := supertypeRule name
  let supertype := match rule with
    | .fixed kotlin | .whenCovered kotlin => some kotlin
    | _ => none
  { kind := kindClass, name,
    tags := flag tagMapped (mappedType name).isSome ||| flag tagJavaLangException (isJavaLangException name) |||
      flag tagSupertypeBlocked (rule == .blocked) ||| flag tagSupertypeRequiresCovered (rule matches .whenCovered _),
    columns := column columnMappedType (mappedType name) ++ column columnReference (referenceType name) ++
      column columnSupertype supertype ++ column columnSignatureBase (signatureBase name) ++
      column columnAnnotation (annotationType name) }

def descriptorRow (primitive : PrimitiveDescriptor) : Row :=
  { kind := kindDescriptor, name := primitive.descriptor, tags := flag tagVoid primitive.array.isNone,
    columns := column columnPrimitive (some primitive.kotlin) ++ column columnPrimitiveArray primitive.array }

def rows : List Row := classNames.map classRow ++ primitiveDescriptors.map descriptorRow

def packChunk (chunk : List UInt8) : UInt64 :=
  UInt64.ofNat (chunk.zipIdx.foldl (fun acc pair => acc + pair.1.toNat * 256 ^ pair.2) 0)

def packOutput (bytes : List UInt8) : Array UInt64 :=
  #[UInt64.ofNat bytes.length] ++ ((bytes.toChunks 8).map packChunk).toArray

def u64Bytes (value : Nat) : List UInt8 :=
  List.ofFn fun index : Fin 8 => UInt8.ofNat ((value / 256 ^ index.val) % 256)

def stringFrame (text : String) : List UInt8 :=
  let bytes := text.toUTF8.toList
  u64Bytes bytes.length ++ bytes

def encodeRow (row : Row) : List UInt8 :=
  u64Bytes row.kind ++ stringFrame row.name ++ u64Bytes row.tags ++ u64Bytes row.columns.length ++
    row.columns.flatMap fun (id, text) => u64Bytes id ++ stringFrame text

def encode : List UInt8 := u64Bytes rows.length ++ rows.flatMap encodeRow

-- @describe word
def run (_ : ScanInput) : ScanResult := ⟨packOutput encode⟩

end ParserProofs.Runtime.JVMJavaToKotlinClassMap
