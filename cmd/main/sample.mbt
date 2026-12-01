///|
priv enum SampleFormat {
  Text
  Json
  JsonLines
  Csv
}

///|
priv struct SampleOptions {
  surface : String?
  format : SampleFormat
}

///|
fn parse_sample_options(
  args : ArrayView[String],
  allow_jsonl~ : Bool = false,
  allow_csv~ : Bool = false,
) -> SampleOptions raise {
  let mut surface = None
  let mut format = Text
  for rest = args {
    match rest {
      [] => break
      ["--surface", name, .. tail] => {
        surface = Some(name)
        continue tail
      }
      ["--format", "json", .. tail] => {
        format = Json
        continue tail
      }
      ["--format", "text", .. tail] => {
        format = Text
        continue tail
      }
      ["--format", "jsonl", .. tail] if allow_jsonl => {
        format = JsonLines
        continue tail
      }
      ["--format", "csv", .. tail] if allow_csv => {
        format = Csv
        continue tail
      }
      [option, ..] => raise InvalidOption("invalid option: \{option}")
    }
  }
  { surface, format, }
}

///|
fn query_coordinate(axis : String, value : String) -> Double raise {
  @string.parse_double(value[:]) catch {
    _ => raise InvalidOption("invalid \{axis} coordinate: \{value}")
  }
}

///|
async fn sample_file(
  path : String,
  north : String,
  east : String,
  options : SampleOptions,
) -> Int32 {
  let northing = query_coordinate("northing", north)
  let easting = query_coordinate("easting", east)
  let terrain = @moontin.parse(read_input(path, 16 * 1024 * 1024))
  let sample = @moontin.sample_elevation(
    terrain,
    northing,
    easting,
    surface_name?=options.surface,
  )
  if options.format is Json {
    println(sample.to_json().stringify())
  } else if sample.hits.is_empty() {
    println(
      "No visible TIN face covers northing \{northing}, easting \{easting}.",
    )
  } else {
    for hit in sample.hits {
      println(
        "\{hit.surface_name}, face #\{hit.face_number}: elevation \{hit.elevation}",
      )
    }
  }
  if sample.hits.is_empty() {
    1
  } else {
    0
  }
}
