import Base
import ./Policy.bend as P
law no_missing_model:
  for front: Bool
  for back: Bool
  {P.publish(False{}, front, back) == False{} : Bool}
law no_missing_front:
  for model: Bool
  for back: Bool
  {P.publish(model, False{}, back) == False{} : Bool}
law no_missing_back:
  for model: Bool
  for front: Bool
  {P.publish(model, front, False{}) == False{} : Bool}
law valid_publish:
  {P.publish(True{}, True{}, True{}) == True{} : Bool}
