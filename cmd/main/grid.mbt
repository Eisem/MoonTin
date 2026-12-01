///|
fn grid_dimension(axis : String, value : String) -> Int32 raise {
  @string.parse_int(value[:]) catch {
    _ => raise InvalidOption("invalid grid \{axis}: \{value}")
  }
}

///|
fn parse_grid_spec(
  north : String,
  east : String,
  rows : String,
  columns : String,
  north_step : String,
  east_step : String,
) -> @moontin.ElevationGridSpec raise {
  {
    northing: query_coordinate("grid northing", north),
    easting: query_coordinate("grid easting", east),
    rows: grid_dimension("row count", rows),
    columns: grid_dimension("column count", columns),
    north_step: query_coordinate("northing spacing", north_step),
    east_step: query_coordinate("easting spacing", east_step),
  }
}

///|
async fn grid_file(
  path : String,
  spec : @moontin.ElevationGridSpec,
  options : SampleOptions,
) -> Int32 {
  let terrain = @moontin.parse(read_input(path, 16 * 1024 * 1024))
  let index = @moontin.build_elevation_index(
    terrain,
    surface_name?=options.surface,
  )
  match options.format {
    Csv => write_grid_csv(index, spec)
    Json => {
      let grid = index.sample_grid(spec)
      println(grid.to_json().stringify())
      if grid.covered_cells == 0 {
        1
      } else {
        0
      }
    }
    _ => write_grid_summary(index, spec)
  }
}

///|
fn write_grid_summary(
  index : @moontin.ElevationIndex,
  spec : @moontin.ElevationGridSpec,
) -> Int32 raise @moontin.SamplingError {
  let mut covered = 0
  let mut overlapping = 0
  index.visit_grid_cells(spec, fn(cell) {
    if cell.hit_count > 0 {
      covered += 1
    }
    if cell.hit_count > 1 {
      overlapping += 1
    }
  })
  let uncovered = spec.rows * spec.columns - covered
  println(
    "Grid: \{covered} covered, \{uncovered} uncovered, \{overlapping} with multiple triangle hits.",
  )
  if covered == 0 {
    1
  } else {
    0
  }
}

///|
fn write_grid_csv(
  index : @moontin.ElevationIndex,
  spec : @moontin.ElevationGridSpec,
) -> Int32 raise @moontin.SamplingError {
  let output = StringBuilder()
  output.write_string(
    "row,column,easting,northing,hit_count,min_elevation,max_elevation",
  )
  let mut covered = false
  let mut pending_rows = 0
  index.visit_grid_cells(spec, fn(cell) {
    if cell.hit_count > 0 {
      covered = true
    }
    if !output.is_empty() {
      output.write_char('\n')
    }
    output.write_string(
      "\{cell.row},\{cell.column},\{cell.easting},\{cell.northing},\{cell.hit_count},",
    )
    if cell.min_elevation is Some(minimum) {
      output.write_string(minimum.to_string())
    }
    output.write_char(',')
    if cell.max_elevation is Some(maximum) {
      output.write_string(maximum.to_string())
    }
    pending_rows += 1
    if pending_rows == 128 {
      println(output.to_string())
      output.reset()
      pending_rows = 0
    }
  })
  if pending_rows > 0 {
    println(output.to_string())
  }
  if covered {
    0
  } else {
    1
  }
}

///|
async fn grid_diff_files(
  before_path : String,
  after_path : String,
  spec : @moontin.ElevationGridSpec,
  tolerance : Double,
  options : SampleOptions,
) -> Int32 {
  let before = @moontin.parse(read_input(before_path, 16 * 1024 * 1024))
  let after = @moontin.parse(read_input(after_path, 16 * 1024 * 1024))
  let before_index = @moontin.build_elevation_index(
    before,
    surface_name?=options.surface,
  )
  let after_index = @moontin.build_elevation_index(
    after,
    surface_name?=options.surface,
  )
  let review = if options.format is JsonLines {
    write_grid_delta_lines(before_index, after_index, spec, tolerance).needs_review()
  } else if options.format is Json {
    let report = @moontin.compare_elevation_grids(
      before_index,
      after_index,
      spec,
      tolerance~,
    )
    println(report.to_json().stringify())
    report.needs_review()
  } else {
    let counts = @moontin.summarize_elevation_grid_delta(
      before_index,
      after_index,
      spec,
      tolerance~,
    )
    println(
      "Elevations: \{counts.raised} raised, \{counts.lowered} lowered, \{counts.within_tolerance} within tolerance, \{counts.ambiguous} ambiguous.",
    )
    println(
      "Coverage: \{counts.coverage_added} added, \{counts.coverage_lost} lost, \{counts.no_coverage} uncovered in both revisions.",
    )
    counts.needs_review()
  }
  if review {
    1
  } else {
    0
  }
}

///|
fn write_grid_delta_lines(
  before : @moontin.ElevationIndex,
  after : @moontin.ElevationIndex,
  spec : @moontin.ElevationGridSpec,
  tolerance : Double,
) -> @moontin.GridChangeCounts raise @moontin.SamplingError {
  let output = StringBuilder()
  let mut buffered_lines = 0
  let mut header_written = false
  let write_line = fn(value : Json) {
    if buffered_lines > 0 {
      output.write_char('\n')
    }
    output.write_string(value.stringify())
    buffered_lines += 1
    if buffered_lines == 128 {
      println(output.to_string())
      output.reset()
      buffered_lines = 0
    }
  }
  let counts = @moontin.visit_elevation_grid_delta(
    before,
    after,
    spec,
    fn(cell) {
      if !header_written {
        write_line({
          "type": "header",
          "schema_version": 1,
          "grid": spec.to_json(),
          "linear_unit": match before.linear_unit {
            Some(unit) => ToJson::to_json(unit)
            None => Json::null()
          },
          "tolerance": ToJson::to_json(tolerance),
        })
        header_written = true
      }
      write_line({ "type": "cell", "cell": cell.to_json() })
    },
    tolerance~,
  )
  write_line({
    "type": "summary",
    "counts": counts.to_json(),
    "needs_review": ToJson::to_json(counts.needs_review()),
  })
  if buffered_lines > 0 {
    println(output.to_string())
  }
  counts
}
