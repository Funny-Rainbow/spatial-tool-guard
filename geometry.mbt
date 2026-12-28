///|
priv struct Box {
  min : Array[Int32]
  size : Array[Int32]
}

///|
fn Box::contains(self : Box, other : Box) -> Bool {
  for axis in 0..<3 {
    if other.min[axis] < self.min[axis] ||
      other.min[axis] + other.size[axis] > self.min[axis] + self.size[axis] {
      return false
    }
  }
  true
}

///|
/// A time along the proposed segment. The denominator is always positive.
priv struct Time {
  num : Int32
  den : Int32
}

///|
/// Coordinates and sizes are bounded at input. Products fit in Int64.
fn Time::before(self : Time, other : Time) -> Bool {
  self.num.to_int64() * other.den.to_int64() <
  other.num.to_int64() * self.den.to_int64()
}

///|
/// Intersect the open intervals of interior overlap on each axis with
/// [0, 1]. A single instant of face, edge or corner contact is allowed.
fn first_contact(start : Box, dest : Box, obstacle : Box) -> Time? {
  let mut enter : Time = { num: 0, den: 1, }
  let mut leave : Time = { num: 1, den: 1, }
  for axis in 0..<3 {
    let offset = start.min[axis] - obstacle.min[axis]
    let delta = dest.min[axis] - start.min[axis]
    let low = -start.size[axis] - offset
    let high = obstacle.size[axis] - offset
    if delta == 0 {
      if low >= 0 || high <= 0 {
        return None
      }
      continue
    }
    let (a, b) = if delta > 0 {
      (Time::{ num: low, den: delta, }, Time::{ num: high, den: delta, })
    } else {
      (Time::{ num: -high, den: -delta, }, Time::{ num: -low, den: -delta, })
    }
    if enter.before(a) {
      enter = a
    }
    if b.before(leave) {
      leave = b
    }
    if !enter.before(leave) {
      return None
    }
  }
  Some(enter)
}
