import Base
import ./LAWS.bend as L

def L.no_unavailable_transport(selected): {==}
def L.no_unselected_peer(ready):
  match ready:
    case False{}: {==}
    case True{}: {==}
def L.no_inactive_chunk(expected, bounded): {==}
def L.no_wrong_offset(active, bounded):
  match active:
    case False{}: {==}
    case True{}: {==}
def L.no_oversize_chunk(active, expected):
  match active:
    case False{}: {==}
    case True{}:
      match expected:
        case False{}: {==}
        case True{}: {==}
def L.no_missing_model(front, back): {==}
def L.no_missing_front(model, back):
  match model:
    case False{}: {==}
    case True{}: {==}
def L.no_missing_back(model, front):
  match model:
    case False{}: {==}
    case True{}:
      match front:
        case False{}: {==}
        case True{}: {==}
def L.valid_chunk(): {==}
def L.valid_publish(): {==}
