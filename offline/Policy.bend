import Base

def begin(ready: Bool, selected: Bool) -> Bool:
  ready && selected

def chunk(active: Bool, expected: Bool, bounded: Bool) -> Bool:
  active && (expected && bounded)

def publish(model: Bool, front: Bool, back: Bool) -> Bool:
  model && (front && back)
