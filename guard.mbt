///|
fn deny(code : String) -> Json {
  { "allowed": false, "code": code }
}

///|
fn check_move(scene : Scene, request : Move) -> Json {
  guard scene.items.iter().find_first(fn(item) { item.id == request.id })
    is Some(target) else {
    return deny("OBJECT_NOT_FOUND")
  }
  if target.locked {
    return deny("LOCKED")
  }
  let dest : Box = { min: request.to, size: target.bounds.size, }
  if !scene.room.contains(dest) {
    return deny("OUT_OF_BOUNDS")
  }
  let mut hit : (Time, String)? = None
  for item in scene.items {
    if item.id == request.id {
      continue
    }
    guard first_contact(target.bounds, dest, item.bounds) is Some(t) else {
      continue
    }
    if hit is Some((earliest, _)) && !t.before(earliest) {
      continue
    }
    hit = Some((t, item.id))
  }
  match hit {
    Some((t, id)) =>
      {
        "allowed": false,
        "code": "COLLISION",
        "blocker": id,
        "contact": { "num": t.num, "den": t.den },
      }
    None =>
      {
        "allowed": true,
        "code": "OK",
        "move": { "id": target.id, "to": request.to },
      }
  }
}

///|
/// Check one agent request against a separate, host-supplied snapshot.
/// Only a successful decision contains a normalized request. No writes occur.
#export_name("validate")
pub fn validate(scene_json : String, call_json : String) -> String {
  if read_json(call_json) is Some({ "name": "move_objects", .. }) {
    return validate_moves(scene_json, call_json).stringify()
  }
  guard read_move(call_json) is Some(request) else {
    return deny("INVALID_CALL").stringify()
  }
  guard read_scene(scene_json) is Some(scene) else {
    return deny("INVALID_SCENE").stringify()
  }
  check_move(scene, request).stringify()
}

///|
fn indexed(decision : Json, index : Int32) -> Json {
  match decision {
    { "code": code, "blocker": blocker, "contact": contact, .. } =>
      {
        "allowed": false,
        "code": code,
        "blocker": blocker,
        "contact": contact,
        "index": index,
      }
    { "code": code, .. } => { "allowed": false, "code": code, "index": index }
    _ => decision
  }
}

///|
fn validate_moves(scene_json : String, call_json : String) -> Json {
  let requests = match read_moves(call_json) {
    Ok(moves) => moves
    Err(0) => return deny("INVALID_CALL")
    Err(index) => return indexed(deny("INVALID_CALL"), index)
  }
  guard read_scene(scene_json) is Some(scene) else {
    return deny("INVALID_SCENE")
  }
  let moving : Map[String, Move] = Map([])
  for request in requests {
    moving[request.id] = request
  }
  let moves : Array[Json] = []
  for i in 0..<requests.length() {
    let request = requests[i]
    guard scene.items.iter().find_first(fn(item) { item.id == request.id })
      is Some(target) else {
      return indexed(deny("OBJECT_NOT_FOUND"), i + 1)
    }
    if target.locked {
      return indexed(deny("LOCKED"), i + 1)
    }
    let dest : Box = { min: request.to, size: target.bounds.size, }
    if !scene.room.contains(dest) {
      return indexed(deny("OUT_OF_BOUNDS"), i + 1)
    }
    let mut hit : (Time, String)? = None
    for item in scene.items {
      if item.id == request.id {
        continue
      }
      // Moving peers are checked at their final positions, never their old ones.
      let contact = match moving.get(item.id) {
        Some(peer) => {
          let final_box : Box = { min: peer.to, size: item.bounds.size, }
          match first_contact(dest, dest, final_box) {
            Some(_) => Some(Time::{ num: 1, den: 1, })
            None => None
          }
        }
        None => first_contact(target.bounds, dest, item.bounds)
      }
      guard contact is Some(t) else { continue }
      if hit is Some((earliest, _)) && !t.before(earliest) {
        continue
      }
      hit = Some((t, item.id))
    }
    if hit is Some((t, id)) {
      return indexed(
        {
          "allowed": false,
          "code": "COLLISION",
          "blocker": id,
          "contact": { "num": t.num, "den": t.den },
        },
        i + 1,
      )
    }
    moves.push({ "id": request.id, "to": request.to })
  }
  { "allowed": true, "code": "OK", "moves": moves }
}
