import Base
import ./Policy.bend as P
law no_unavailable_transport:
  for selected: Bool
  {P.begin(False{}, selected) == False{} : Bool}
law no_unselected_peer:
  for ready: Bool
  {P.begin(ready, False{}) == False{} : Bool}
law no_inactive_chunk:
  for expected: Bool
  for bounded: Bool
  {P.chunk(False{}, expected, bounded) == False{} : Bool}
law no_wrong_offset:
  for active: Bool
  for bounded: Bool
  {P.chunk(active, False{}, bounded) == False{} : Bool}
law no_oversize_chunk:
  for active: Bool
  for expected: Bool
  {P.chunk(active, expected, False{}) == False{} : Bool}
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
law valid_chunk:
  {P.chunk(True{}, True{}, True{}) == True{} : Bool}
law valid_publish:
  {P.publish(True{}, True{}, True{}) == True{} : Bool}
