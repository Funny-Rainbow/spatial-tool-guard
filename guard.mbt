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
  guard read_move(call_json) is Some(request) else {
    return deny("INVALID_CALL").stringify()
  }
  guard read_scene(scene_json) is Some(scene) else {
    return deny("INVALID_SCENE").stringify()
  }
  check_move(scene, request).stringify()
}
