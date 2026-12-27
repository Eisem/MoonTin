///|
fn delta_fixture(origin : Double, heights : Array[Double]) -> Terrain {
  let surfaces : Array[Surface] = []
  for number, height in heights {
    surfaces.push({
      name: "Surface \{number + 1}",
      points: [
        { id: "a", northing: origin, easting: 0.0, elevation: height, },
        { id: "b", northing: origin, easting: 1.0, elevation: height, },
        { id: "c", northing: origin + 1.0, easting: 0.0, elevation: height, },
      ],
      faces: [{ vertices: ("a", "b", "c"), visible: true, }],
    })
  }
  { linear_unit: Some("meter"), surfaces, }
}

///|
fn delta_test_grid() -> ElevationGridSpec {
  {
    northing: 0.25,
    easting: 0.25,
    rows: 3,
    columns: 1,
    north_step: 1.0,
    east_step: 1.0,
  }
}

///|
test "overlapping faces produce a delta interval with unresolved direction" {
  let before = build_elevation_index(delta_fixture(0.0, [1.0, 3.0]))
  let after = build_elevation_index(delta_fixture(0.0, [2.0]))
  let report = compare_elevation_grids(
    before,
    after,
    delta_test_grid(),
    tolerance=0.5,
  )
  assert_eq(report.counts.ambiguous, 1)
  assert_eq(report.counts.no_coverage, 2)
  assert_eq(report.cells[0].min_delta, Some(-1.0))
  assert_eq(report.cells[0].max_delta, Some(1.0))
  assert_true(report.needs_review())
  assert_false(
    compare_elevation_grids(before, after, delta_test_grid(), tolerance=1.0).needs_review(),
  )
}

///|
test "coverage added and lost are distinct from zero elevation difference" {
  let before = build_elevation_index(delta_fixture(0.0, [0.0]))
  let after = build_elevation_index(delta_fixture(1.0, [0.0]))
  let report = compare_elevation_grids(before, after, delta_test_grid())
  let summary = summarize_elevation_grid_delta(before, after, delta_test_grid())
  assert_eq(summary.to_json().stringify(), report.counts.to_json().stringify())
  assert_true(summary.needs_review())
  assert_eq(report.counts.coverage_lost, 1)
  assert_eq(report.counts.coverage_added, 1)
  assert_eq(report.counts.no_coverage, 1)
  assert_eq(report.cells[0].min_delta, None)
  assert_eq(report.cells[1].max_delta, None)
}

///|
test "grid deltas include both decimal limits without masking real changes" {
  let base = build_elevation_index(delta_fixture(0.0, [100.0]))
  let grid = delta_test_grid()
  fn changes(heights : Array[Double], limit : Double) -> GridChange raise {
    let revised = build_elevation_index(delta_fixture(0.0, heights))
    let report = compare_elevation_grids(base, revised, grid, tolerance=limit)
    report.cells[0].change
  }
  assert_true(changes([100.01], 0.01) is WithinTolerance)
  assert_true(changes([99.99], 0.01) is WithinTolerance)
  assert_true(changes([99.99, 100.01], 0.01) is WithinTolerance)
  assert_true(changes([100.01, 100.0101], 0.01) is Ambiguous)
  assert_true(changes([99.9899, 99.99], 0.01) is Ambiguous)
  assert_true(changes([100.0101], 0.01) is Raised)
  assert_true(changes([99.9899], 0.01) is Lowered)
  assert_true(changes([100.00000000000001], 0.0) is Raised)
  assert_true(changes([100.00000000000001], 1.0e-15) is Raised)
}

///|
test "grid comparison near zero accounts for interpolation on steep slopes" {
  let slope = delta_fixture(0.0, [100.0])
  let points = slope.surfaces[0].points
  points[1] = { ..points[1], elevation: 101.0, }
  points[2] = { ..points[2], elevation: -100.0, }
  let grid = { ..delta_test_grid(), northing: 0.5, easting: 0.01, rows: 1, }
  let before = build_elevation_index(slope)
  let after = build_elevation_index(delta_fixture(0.0, [0.02]))
  assert_false(
    summarize_elevation_grid_delta(before, after, grid, tolerance=0.01).needs_review(),
  )
  assert_true(
    summarize_elevation_grid_delta(after, before, grid, tolerance=0.0099).needs_review(),
  )
}
