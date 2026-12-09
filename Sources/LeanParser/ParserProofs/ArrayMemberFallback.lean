namespace ParserProofs

structure ArrayMemberFallbackDecision where
  supported : UInt8
  arityValid : UInt8
  returnsCollection : UInt8
  resultKind : UInt8
  deriving DecidableEq, Repr

def isKnownArrayMemberTag (tag : UInt8) : Bool :=
  match tag with
  | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | 11 => true
  | _ => false

def arrayMemberArityIsValid (tag argumentCount : UInt8) : Bool :=
  match tag with
  | 1 | 2 | 7 | 10 | 11 => argumentCount == 0
  | 3 => argumentCount == 0 || argumentCount == 1 || argumentCount == 2
  | 4 => argumentCount == 2
  | 5 => argumentCount == 1 || argumentCount == 2 || argumentCount == 3 || argumentCount == 4
  | 6 | 8 | 9 => argumentCount == 1
  | _ => false

def arrayMemberReturnsCollection (tag : UInt8) : Bool :=
  match tag with
  | 1 | 2 | 3 | 4 => true
  | _ => false

def arrayMemberResultKind (tag : UInt8) : UInt8 :=
  match tag with
  | 1 => 7
  | 2 => 8
  | 3 | 4 => 6
  | 6 => 3
  | 7 => 1
  | 8 => 5
  | 9 | 10 => 2
  | 11 => 4
  | _ => 0

def arrayMemberFallbackDecision (tag argumentCount : UInt8) : ArrayMemberFallbackDecision :=
  let supported := isKnownArrayMemberTag tag
  {
    supported := if supported then 1 else 0
    arityValid := if supported && arrayMemberArityIsValid tag argumentCount then 1 else 0
    returnsCollection := if supported && arrayMemberReturnsCollection tag then 1 else 0
    resultKind := arrayMemberResultKind tag
  }

end ParserProofs
