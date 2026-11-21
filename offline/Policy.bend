import Base

def publish(model: Bool, front: Bool, back: Bool) -> Bool:
  model && (front && back)
