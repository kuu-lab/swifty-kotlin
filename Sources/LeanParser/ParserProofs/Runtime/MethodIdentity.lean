import ParserProofs.MethodIdentity

namespace ParserProofs.Runtime.MethodIdentity
open ParserProofs.MethodIdentity

@[extern "kswiftk_lean_method_identity_read"]
opaque readField (context : USize) (field : UInt8) (id peer : UInt32) (index : USize) : UInt64

def shape (ctx : USize) (id : UInt32) : Shape := readField ctx 0 id 0 0
def sameIdentity (ctx : USize) (lhs rhs : UInt32) : Bool := readField ctx 1 lhs rhs 0 == 1
def functionCount (ctx : USize) (id group : UInt32) : USize := (readField ctx 2 id group 0).toUSize
def functionChild (ctx : USize) (id group : UInt32) (index : USize := 0) : UInt32 :=
  (readField ctx 3 id group index).toUInt32
def nominalCount (ctx : USize) (id : UInt32) : USize := (readField ctx 4 id 0 0).toUSize
def projection (ctx : USize) (id candidate : UInt32) (index : USize) : UInt64 :=
  readField ctx 5 id candidate index
def kClassChild (ctx : USize) (id : UInt32) : UInt32 := (readField ctx 6 id 0 0).toUInt32

mutual
partial def typesMatch (ctx : USize) (wildcards : Bool) (lhs rhs : UInt32) : Bool :=
  if lhs == rhs then true
  else
    let right := shape ctx rhs
    if interfaceWildcard wildcards right then true
    else
      let left := shape ctx lhs
      if tag left != tag right then false
      else
        match tag left with
        | 1 => unitMatch left right
        | 2 | 6 => sameIdentity ctx lhs rhs && nullableMatch left right
        | 3 | 4 | 5 => nullableMatch left right
        | 7 =>
          -- The upper shape bits encode suspend and receiver presence.
          (left >>> 10) == (right >>> 10) && nullableMatch left right &&
            functionGroupMatch ctx wildcards lhs rhs 0 &&
            ((left &&& 2048) == 0 || typesMatch ctx wildcards (functionChild ctx lhs 1) (functionChild ctx rhs 1)) &&
            functionGroupMatch ctx wildcards lhs rhs 2 &&
            typesMatch ctx wildcards (functionChild ctx lhs 3) (functionChild ctx rhs 3) &&
            functionGroupMatch ctx wildcards lhs rhs 4
        | 8 =>
          sameIdentity ctx lhs rhs && nullableMatch left right &&
            (let count := nominalCount ctx lhs
             count == nominalCount ctx rhs && nominalArgsMatch ctx wildcards lhs rhs 0 count)
        | 9 => nullableMatch left right &&
            typesMatch ctx wildcards (kClassChild ctx lhs) (kClassChild ctx rhs)
        | _ => false

partial def functionGroupMatch (ctx : USize) (wildcards : Bool) (lhs rhs group : UInt32) : Bool :=
  let count := functionCount ctx lhs group
  count == functionCount ctx rhs group && functionListMatch ctx wildcards lhs rhs group 0 count

partial def functionListMatch (ctx : USize) (wildcards : Bool)
    (lhs rhs group : UInt32) (index count : USize) : Bool :=
  index == count ||
    (typesMatch ctx wildcards (functionChild ctx lhs group index) (functionChild ctx rhs group index) &&
     functionListMatch ctx wildcards lhs rhs group (index + 1) count)

partial def nominalArgsMatch (ctx : USize) (wildcards : Bool)
    (lhs rhs : UInt32) (index count : USize) : Bool :=
  if index == count then true
  else
    let lhsArg := projection ctx lhs lhs index
    let rhsArg := projection ctx rhs lhs index
    projectionsMatch lhsArg rhsArg &&
      (projectionTag lhsArg == 3 || typesMatch ctx wildcards lhsArg.toUInt32 rhsArg.toUInt32) &&
      nominalArgsMatch ctx wildcards lhs rhs (index + 1) count
end

@[export kswiftk_lean_method_identity_compute]
def compute (context : USize) (wildcards : Bool) (lhs rhs : UInt32) : Bool :=
  typesMatch context wildcards lhs rhs

end ParserProofs.Runtime.MethodIdentity
