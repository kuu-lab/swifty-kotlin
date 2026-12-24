interface Prior { fun unequal(): Int = 1 }
interface Through : Prior
interface Other { fun unequal(): Int = 2 }
class BadDepth : Through, Other
