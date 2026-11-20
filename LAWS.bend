import Base
import ./Policy.bend as P

law no_unknown_file:
  for verified: Bool
  for absent: Bool
  {P.write(False{}, verified, absent) == False{} : Bool}
law no_unverified_file:
  for known: Bool
  for absent: Bool
  {P.write(known, False{}, absent) == False{} : Bool}
law no_overwrite:
  for known: Bool
  for verified: Bool
  {P.write(known, verified, False{}) == False{} : Bool}
law install_verified_new_file:
  {P.write(True{}, True{}, True{}) == True{} : Bool}
