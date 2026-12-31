///|
let showroom =
  #|{"room":{"min":[0,0,0],"size":[6000,3000,4000]},"objects":[
  #|  {"id":"cabinet","min":[500,0,400],"size":[600,1800,600],"locked":false},
  #|  {"id":"rack","min":[4500,0,0],"size":[100,1500,2000],"locked":false},
  #|  {"id":"wall","min":[2500,0,0],"size":[100,2400,2000],"locked":true}
  #|]}

///|
fn propose(
  to : Array[Int32],
  id~ : String = "cabinet",
  scene~ : String = showroom,
) -> Json raise {
  let call : Json = {
    "name": "move_object",
    "arguments": { "id": id, "to": to },
  }
  @json.parse(@spatial_tool_guard.validate(scene, call.stringify()))
}

///|
test "clear endpoints can hide a collision, report the first wall even when listed last" {
  let result = propose([5000, 0, 400])
  assert_true(
    result ==
    {
      "allowed": false,
      "code": "COLLISION",
      "blocker": "wall",
      "contact": { "num": 1400, "den": 4500 },
    },
  )
}

///|
test "flush contact is legal, one millimeter of penetration is blocked" {
  assert_true(
    propose([1900, 0, 400]) ==
    {
      "allowed": true,
      "code": "OK",
      "move": { "id": "cabinet", "to": [1900, 0, 400] },
    },
  )
  assert_true(propose([1901, 0, 400]) is { "code": "COLLISION", .. })
}

///|
test "an open aisle admits a diagonal move even when its enclosing box hits the wall" {
  assert_true(propose([2900, 0, 3400]) is { "allowed": true, .. })
  assert_true(propose([2900, 0, 2700]) is { "code": "COLLISION", .. })
}

///|
test "backward motion hits the wall from the other side" {
  assert_true(
    propose([1200, 0, 0], id="rack")
    is { "blocker": "wall", "contact": { "num": 1900, "den": 3300, .. }, .. },
  )
}

///|
test "walls are locked, unknown targets are rejected" {
  assert_true(propose([100, 0, 100], id="wall") is { "code": "LOCKED", .. })
  assert_true(
    propose([100, 0, 100], id="ghost") is { "code": "OBJECT_NOT_FOUND", .. },
  )
}

///|
test "the room must contain the entire object including height" {
  assert_true(propose([500, 1200, 3400]) is { "allowed": true, .. })
  for to in [[500, 1201, 400], [-1, 0, 0], [500, 0, 3401]] {
    assert_true(propose(to) is { "code": "OUT_OF_BOUNDS", .. })
  }
}

///|
test "the agent cannot inject host state, supply extra parameters, or submit other tools" {
  let attempts = [
    (
      #|{"name":"move_object","arguments":{"id":"wall","to":[0,0,0],"locked":false}}
    ),
    (
      #|{"name":"move_object","arguments":{"id":"cabinet","to":[0,0,0]},"scene":{}}
    ),
    (
      #|{"name":"move_object","arguments":{"id":"wall","\u0069d":"cabinet","to":[0,0,0]}}
    ),
    (
      #|{"name":"delete_object","arguments":{"id":"cabinet","to":[0,0,0]}}
    ),
    "bad JSON",
  ]
  for input in attempts {
    let result = @json.parse(@spatial_tool_guard.validate(showroom, input))
    assert_true(result == { "allowed": false, "code": "INVALID_CALL" })
  }
}

///|
test "lossy and non-integer coordinates are rejected before geometric checks" {
  for
    coords in [
      "[0,0]", "[0,0,0,0]", "[0,null,0]", "[0,0,1e-999]", "[0,0,1.0000000000000001]",
      "[1000001,0,0]",
    ] {
    let call = "{\"name\":\"move_object\",\"arguments\":{\"id\":\"cabinet\",\"to\":\{coords}}}"
    let result = @json.parse(@spatial_tool_guard.validate(showroom, call))
    assert_true(result is { "code": "INVALID_CALL", .. })
  }
}

///|
test "a missing lock flag, ambiguous ID or invalid size invalidates the snapshot" {
  let invalid = [
    showroom.replace(old="\"rack\"", new="\"cabinet\""),
    showroom.replace(old=",\"locked\":true", new=""),
    showroom.replace(old="2400", new="0"),
    showroom.replace(old="2400", new="3001"),
  ]
  for scene in invalid {
    assert_true(propose([500, 0, 0], scene~) is { "code": "INVALID_SCENE", .. })
  }
}

///|
test "a touching start permits moving away but not moving inward" {
  let scene = showroom.replace(old="[500,0,400]", new="[1900,0,400]")
  assert_true(propose([500, 0, 400], scene~) is { "allowed": true, .. })
  assert_true(propose([1900, 0, 3400], scene~) is { "allowed": true, .. })
  assert_true(
    propose([3000, 0, 400], scene~) is { "contact": { "num": 0, .. }, .. },
  )
}

///|
test "a single instant of corner contact is allowed" {
  // At t=1/2, the cabinet reaches x=1900 just as its near edge clears z=2000.
  assert_true(
    propose(
      [3300, 0, 3400],
      scene=showroom.replace(old="[500,0,400]", new="[500,0,600]"),
    )
    is { "allowed": true, .. },
  )
}

///|
test "an initially overlapping object cannot move out of the obstacle" {
  let scene = showroom.replace(old="[500,0,400]", new="[2450,0,400]")
  assert_true(
    propose([500, 0, 400], scene~) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "blocker": "wall",
      "contact": { "num": 0, "den": 1 },
    },
  )
}

///|
test "a stationary move is allowed only when the target is not overlapping" {
  assert_true(
    propose([500, 0, 400]) ==
    {
      "allowed": true,
      "code": "OK",
      "move": { "id": "cabinet", "to": [500, 0, 400] },
    },
  )
  let scene = showroom.replace(old="[500,0,400]", new="[2450,0,400]")
  assert_true(
    propose([2450, 0, 400], scene~) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "blocker": "wall",
      "contact": { "num": 0, "den": 1 },
    },
  )
}

///|
test "vertical motion reports Y-axis contact and allows stopping flush" {
  let scene =
    #|{"room":{"min":[0,0,0],"size":[1000,3000,1000]},"objects":[
    #|  {"id":"cabinet","min":[100,0,100],"size":[200,200,200],"locked":false},
    #|  {"id":"shelf","min":[0,1000,0],"size":[1000,100,1000],"locked":true}
    #|]}
  assert_true(
    propose([100, 800, 100], scene~) ==
    {
      "allowed": true,
      "code": "OK",
      "move": { "id": "cabinet", "to": [100, 800, 100] },
    },
  )
  assert_true(
    propose([100, 2000, 100], scene~) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "blocker": "shelf",
      "contact": { "num": 800, "den": 2000 },
    },
  )
}

///|
test "simultaneous hits select the first obstacle in scene order" {
  let scene =
    #|{"room":{"min":[0,0,0],"size":[1000,1000,1000]},"objects":[
    #|  {"id":"cabinet","min":[0,0,0],"size":[100,200,100],"locked":false},
    #|  {"id":"first","min":[400,0,0],"size":[100,100,100],"locked":true},
    #|  {"id":"second","min":[400,100,0],"size":[100,100,100],"locked":true}
    #|]}
  assert_true(
    propose([800, 0, 0], scene~) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "blocker": "first",
      "contact": { "num": 300, "den": 800 },
    },
  )
  let reordered = scene
    .replace(old="\"first\"", new="\"temporary\"")
    .replace(old="\"second\"", new="\"first\"")
    .replace(old="\"temporary\"", new="\"second\"")
  assert_true(
    propose([800, 0, 0], scene=reordered) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "blocker": "second",
      "contact": { "num": 300, "den": 800 },
    },
  )
}

///|
fn batch(entries : Json, scene~ : String = showroom) -> Json raise {
  let call : Json = {
    "name": "move_objects",
    "arguments": { "moves": entries },
  }
  @json.parse(@spatial_tool_guard.validate(scene, call.stringify()))
}

///|
test "batch allows all legal moves and returns only a complete normalized batch" {
  let moves : Json = [
    { "id": "cabinet", "to": [1900, 0, 400] },
    { "id": "rack", "to": [4600, 0, 0] },
  ]
  assert_true(batch(moves) == { "allowed": true, "code": "OK", "moves": moves })
}

///|
test "batch rejects the whole request when the second move crosses a wall" {
  assert_true(
    batch([
      { "id": "rack", "to": [4600, 0, 0] },
      { "id": "cabinet", "to": [5000, 0, 400] },
    ]) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "index": 2,
      "blocker": "wall",
      "contact": { "num": 1400, "den": 4500 },
    },
  )
}

///|
let batch_scene =
  #|{"room":{"min":[0,0,0],"size":[1000,1000,1000]},"objects":[
  #|{"id":"a","min":[0,0,0],"size":[100,100,100],"locked":false},
  #|{"id":"b","min":[300,0,0],"size":[100,100,100],"locked":false}]}

///|
test "batch uses final peer positions for overlap and allows vacated positions" {
  assert_true(
    batch(
      [{ "id": "a", "to": [500, 0, 0] }, { "id": "b", "to": [599, 0, 0] }],
      scene=batch_scene,
    ) ==
    {
      "allowed": false,
      "code": "COLLISION",
      "index": 1,
      "blocker": "b",
      "contact": { "num": 1, "den": 1 },
    },
  )
  for to in [[0, 0, 0], [600, 0, 0]] {
    assert_true(
      batch(
        [{ "id": "a", "to": [300, 0, 0] }, { "id": "b", "to": to }],
        scene=batch_scene,
      )
      is { "allowed": true, .. },
    )
  }
}

///|
test "batch rejects duplicate ids and empty arrays before scene parsing" {
  assert_true(
    batch(
      [{ "id": "a", "to": [0, 0, 0] }, { "id": "a", "to": [100, 0, 0] }],
      scene="bad",
    ) ==
    { "allowed": false, "code": "INVALID_CALL", "index": 2 },
  )
  assert_true(batch([]) == { "allowed": false, "code": "INVALID_CALL" })
}

///|
test "batch preserves entry order and existing denial precedence" {
  assert_true(
    batch([
      { "id": "wall", "to": [-1, 0, 0] },
      { "id": "ghost", "to": [0, 0, 0] },
    ]) ==
    { "allowed": false, "code": "LOCKED", "index": 1 },
  )
  assert_true(
    batch([{ "id": "ghost", "to": [0, 0, 0] }]) ==
    { "allowed": false, "code": "OBJECT_NOT_FOUND", "index": 1 },
  )
  assert_true(
    batch([{ "id": "cabinet", "to": [-1, 0, 0] }]) ==
    { "allowed": false, "code": "OUT_OF_BOUNDS", "index": 1 },
  )
  assert_true(
    batch([{ "id": "cabinet", "to": [0, 0, 0] }], scene="bad") ==
    { "allowed": false, "code": "INVALID_SCENE" },
  )
}

///|
test "batch parsing rejects extra fields duplicate keys and fractional spelling" {
  for
    raw in [
      "{\"moves\":[],\"extra\":true}", "{\"moves\":[{\"id\":\"a\",\"to\":[0,0,1e-999]}]}",
      "{\"moves\":[{\"id\":\"a\",\"to\":[0,0,0],\"locked\":false}]}", "{\"moves\":[{\"id\":\"a\",\"id\":\"b\",\"to\":[0,0,0]}]}",
    ] {
    let result = @json.parse(
      @spatial_tool_guard.validate(
        batch_scene,
        "{\"name\":\"move_objects\",\"arguments\":\{raw}}",
      ),
    )
    assert_true(result is { "allowed": false, "code": "INVALID_CALL", .. })
  }
}
