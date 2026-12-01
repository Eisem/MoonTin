///|
priv struct MeshOptions {
  surface : String?
  write : (@moontin.TerrainMesh) -> Unit
  local_origin : Bool
}

///|
fn parse_mesh_options(args : ArrayView[String]) -> MeshOptions raise {
  let mut surface = None
  let mut write : (@moontin.TerrainMesh) -> Unit = fn(mesh) {
    println(mesh.encode(Obj).trim_end().to_owned())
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
        write = fn(mesh) { println(mesh.encode(Obj).trim_end().to_owned()) }
        continue tail
      }
      ["--format", "ply", .. tail] => {
        write = fn(mesh) { println(mesh.encode(Ply).trim_end().to_owned()) }
        continue tail
      }
      ["--format", "wkt", .. tail] => {
        write = fn(mesh) { println(mesh.to_wkt()) }
        continue tail
      }
      ["--format", "csv", .. tail] => {
        write = fn(mesh) { mesh.visit_wkt_csv_lines(line => println(line)) }
        continue tail
      }
      ["--local-origin", .. tail] => {
        local_origin = true
        continue tail
      }
      [option, ..] => raise InvalidOption("invalid export option: \{option}")
    }
  }
  { surface, write, local_origin, }
}

///|
async fn export_mesh(path : String, options : MeshOptions) -> Int32 {
  let terrain = @moontin.parse(read_input(path, 16 * 1024 * 1024))
  let mesh = @moontin.build_mesh(
    terrain,
    surface_name?=options.surface,
    local_origin=options.local_origin,
  )
  (options.write)(mesh)
  0
}
