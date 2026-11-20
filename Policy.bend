import Base

def write(known: Bool, verified: Bool, absent: Bool) -> Bool:
  known && (verified && absent)
