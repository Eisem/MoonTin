///|
priv struct MeshOptions {
  surface : String?
  encode : (@moontin.TerrainMesh) -> String
  local_origin : Bool
}

///|
fn parse_mesh_options(args : ArrayView[String]) -> MeshOptions raise {
  let mut surface = None
  let mut encode : (@moontin.TerrainMesh) -> String = fn(mesh) {
    mesh.encode(Obj)
  }
  let mut local_origin = false
  for rest = args {
    match rest {
      [] => break
      ["--surface", name, .. tail] => {
        surface = Some(name)
        continue tail
      }
      ["--format", "obj", .. tail] => {
        encode = fn(mesh) { mesh.encode(Obj) }
        continue tail
      }
      ["--format", "ply", .. tail] => {
        encode = fn(mesh) { mesh.encode(Ply) }
        continue tail
      }
      ["--format", "wkt", .. tail] => {
        encode = fn(mesh) { mesh.to_wkt() }
        continue tail
      }
      ["--local-origin", .. tail] => {
        local_origin = true
        continue tail
      }
      [option, ..] => raise InvalidOption("invalid export option: \{option}")
    }
  }
  { surface, encode, local_origin, }
}

///|
async fn export_mesh(path : String, options : MeshOptions) -> Int32 {
  let terrain = @moontin.parse(read_input(path, 16 * 1024 * 1024))
  let mesh = @moontin.build_mesh(
    terrain,
    surface_name?=options.surface,
    local_origin=options.local_origin,
  )
  println((options.encode)(mesh).trim_end().to_owned())
  0
}
