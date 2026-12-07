set_option warningAsError true

namespace ParserProofs.ParcelMethodSelection

def writeString := 1
def writeInt := 2
def writeLong := 3
def writeFloat := 4
def writeDouble := 5
def writeParcelable := 6
def writeValue := 7
def readString := 8
def readInt := 9
def readLong := 10
def readFloat := 11
def readDouble := 12
def readParcelable := 13

def typeString := 1
def typeInt := 2
def typeChar := 3
def typeShort := 4
def typeBoolean := 5
def typeLong := 6
def typeFloat := 7
def typeDouble := 8
def typeOther := 9

def available (bits method : Nat) : Bool := (bits / (2 ^ method)) % 2 == 1

def chooseWrite (typeTag bits : Nat) : Nat :=
  let preferred :=
    if typeTag == typeString then writeString
    else if typeTag == typeInt || typeTag == typeChar || typeTag == typeShort || typeTag == typeBoolean then writeInt
    else if typeTag == typeLong then writeLong
    else if typeTag == typeFloat then writeFloat
    else if typeTag == typeDouble then writeDouble
    else 0
  if preferred != 0 then
    if available bits preferred then preferred else 0
  else if available bits writeParcelable then writeParcelable
  else if available bits writeValue then writeValue
  else 0

def chooseRead (typeTag bits : Nat) : Nat :=
  let preferred :=
    if typeTag == typeString then readString
    else if typeTag == typeInt || typeTag == typeChar || typeTag == typeShort || typeTag == typeBoolean then readInt
    else if typeTag == typeLong then readLong
    else if typeTag == typeFloat then readFloat
    else if typeTag == typeDouble then readDouble
    else 0
  if preferred != 0 then
    if available bits preferred then preferred else 0
  else if available bits readParcelable then readParcelable
  else 0

def choose (typeTag isRead bits : Nat) : Nat :=
  if isRead == 1 then chooseRead typeTag bits else chooseWrite typeTag bits

theorem primitive_and_string_routes_instance :
    choose typeInt 0 (2^writeInt) = writeInt ∧
    choose typeChar 0 (2^writeInt) = writeInt ∧
    choose typeShort 0 (2^writeInt) = writeInt ∧
    choose typeBoolean 0 (2^writeInt) = writeInt ∧
    choose typeString 0 (2^writeString) = writeString ∧
    choose typeLong 0 (2^writeLong) = writeLong ∧
    choose typeFloat 0 (2^writeFloat) = writeFloat ∧
    choose typeDouble 0 (2^writeDouble) = writeDouble := by native_decide

theorem parcelable_priority_and_missing_candidates_instance :
    choose typeOther 0 (2^writeParcelable + 2^writeValue) = writeParcelable ∧
    choose typeOther 0 (2^writeValue) = writeValue ∧
    choose typeOther 0 0 = 0 ∧
    choose typeInt 0 0 = 0 := by native_decide

theorem read_routes_instance :
    choose typeBoolean 1 (2^readInt) = readInt ∧
    choose typeString 1 (2^readString) = readString ∧
    choose typeOther 1 (2^readParcelable) = readParcelable ∧
    choose typeOther 1 0 = 0 := by native_decide

end ParserProofs.ParcelMethodSelection
