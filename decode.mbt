///|
priv struct Item {
  id : String
  bounds : Box
  locked : Bool
}

///|
priv struct Scene {
  room : Box
  items : Array[Item]
}

///|
priv struct Move {
  id : String
  to : Array[Int32]
}

///|
/// Preserve spelling so values like 1e-999 and 0.9999999999999999999
/// cannot round to allowed integer coordinates during JSON decoding.
fn vector(value : Json, positive~ : Bool = false) -> Array[Int32]? {
  guard value is Array(values) && values.length() == 3 else { return None }
  let coordinates = []
  for v in values {
    guard v is Number(x, repr=Some(repr)) &&
      !repr.contains_any(chars=".eE") &&
      x >= -1000000.0 &&
      x <= 1000000.0 else {
      return None
    }
    if positive && x <= 0.0 {
      return None
    }
    coordinates.push(x.to_int())
  }
  Some(coordinates)
}

///|
fn read_box(value : Json) -> Box? {
  guard value is { "min": m, "size": s, .. } &&
    vector(m) is Some(min) &&
    vector(s, positive=true) is Some(size) else {
    return None
  }
  Some({ min, size, })
}

///|
fn valid_id(id : String) -> Bool {
  id.length() <= 128 && !id.trim().is_empty()
}

///|
fn read_json(raw : String) -> Json? {
  Some(@json.parse(raw, reject_duplicate_keys=true, preserve_number_repr=true)) catch {
    _ => None
  }
}

///|
fn read_scene(raw : String) -> Scene? {
  guard raw.length() <= 1048576 &&
    read_json(raw) is Some(value) &&
    value is Object(fields) &&
    fields.length() == 2 &&
    value
    is {
      "room": Object(room_fields) as room_json,
      "objects": Array(objects),
      ..
    } &&
    room_fields.length() == 2 &&
    read_box(room_json) is Some(room) &&
    objects.length() <= 4096 else {
    return None
  }
  let ids : Map[String, Bool] = Map([])
  let items = []
  for obj in objects {
    guard obj is Object(props) &&
      props.length() == 4 &&
      obj is { "id": String(id), "locked": lock, .. } &&
      valid_id(id) &&
      !ids.contains(id) &&
      read_box(obj) is Some(bounds) &&
      room.contains(bounds) else {
      return None
    }
    let locked = match lock {
      True => true
      False => false
      _ => return None
    }
    ids[id] = true
    items.push(Item::{ id, bounds, locked, })
  }
  Some({ room, items, })
}

///|
fn read_move(raw : String) -> Move? {
  guard raw.length() <= 4096 &&
    read_json(raw) is Some(value) &&
    value is Object(fields) &&
    fields.length() == 2 &&
    value is { "name": "move_object", "arguments": Object(args) as body, .. } &&
    args.length() == 2 &&
    body is { "id": String(id), "to": coords, .. } &&
    valid_id(id) &&
    vector(coords) is Some(to) else {
    return None
  }
  Some({ id, to, })
}
