///|
pub(all) struct SurveyPoint {
  id : String
  northing : Double
  easting : Double
  elevation : Double
}

///|
pub(all) enum SurveyStatus {
  Passed
  OutsideTolerance
  Uncovered
}

///|
pub struct SurveyResult {
  point : SurveyPoint
  status : SurveyStatus
  hit_count : Int32
  min_elevation : Double?
  max_elevation : Double?
  worst_hit : ElevationHit?
  max_absolute_error : Double?
}

///|
pub struct SurveyReport {
  linear_unit : String?
  tolerance : Double
  passed_count : Int32
  outside_tolerance_count : Int32
  uncovered_count : Int32
  results : Array[SurveyResult]
}

///|
priv struct SurveyHitAccumulator {
  mut count : Int32
  mut min_elevation : Double
  mut max_elevation : Double
  mut worst_error : Double
  mut worst_hit : ElevationHit?
  mut outside_tolerance : Bool
}

///|
fn SurveyHitAccumulator::new() -> SurveyHitAccumulator {
  {
    count: 0,
    min_elevation: 0.0,
    max_elevation: 0.0,
    worst_error: 0.0,
    worst_hit: None,
    outside_tolerance: false,
  }
}

///|
fn SurveyHitAccumulator::observe(
  self : SurveyHitAccumulator,
  point : SurveyPoint,
  triangle : SamplingTriangle,
  elevation : Double,
  tolerance : Double,
) -> Unit {
  let absolute_error = (elevation - point.elevation).abs()
  if !self.outside_tolerance && absolute_error > tolerance {
    // Interpolation can round at the scale of the vertices even near zero.
    let scale = point.elevation
      .abs()
      .max(triangle.a.elevation.abs())
      .max(triangle.b.elevation.abs())
      .max(triangle.c.elevation.abs())
    let roundoff = scale * (4.0 * 2.220446049250313e-16)
    self.outside_tolerance = tolerance <= roundoff ||
      absolute_error - tolerance > roundoff
  }
  if self.count == 0 {
    self.min_elevation = elevation
    self.max_elevation = elevation
  } else {
    self.min_elevation = self.min_elevation.min(elevation)
    self.max_elevation = self.max_elevation.max(elevation)
  }
  if self.count == 0 || absolute_error > self.worst_error {
    self.worst_error = absolute_error
    self.worst_hit = Some({
      surface_number: triangle.surface_number,
      surface_name: triangle.surface_name,
      face_number: triangle.face_number,
      elevation,
      point_ids: [triangle.a.id, triangle.b.id, triangle.c.id],
    })
  }
  self.count += 1
}

///|
fn SurveyHitAccumulator::result(
  self : SurveyHitAccumulator,
  point : SurveyPoint,
) -> SurveyResult {
  let status = if self.count == 0 {
    Uncovered
  } else if self.outside_tolerance {
    OutsideTolerance
  } else {
    Passed
  }
  {
    point,
    status,
    hit_count: self.count,
    min_elevation: if self.count == 0 {
      None
    } else {
      Some(self.min_elevation)
    },
    max_elevation: if self.count == 0 {
      None
    } else {
      Some(self.max_elevation)
    },
    worst_hit: self.worst_hit,
    max_absolute_error: if self.count > 0 &&
      finite_sample_value(self.worst_error) {
      Some(self.worst_error)
    } else {
      None
    },
  }
}

///|
priv struct SurveyIndexEntry {
  coordinate : Double
  point_index : Int32
}

///|
fn compare_survey_entry(a : SurveyIndexEntry, b : SurveyIndexEntry) -> Int32 {
  let coordinate_order = a.coordinate.compare(b.coordinate)
  if coordinate_order == 0 {
    a.point_index.compare(b.point_index)
  } else {
    coordinate_order
  }
}

///|
fn survey_index_bound(
  entries : Array[SurveyIndexEntry],
  coordinate : Double,
  inclusive_upper : Bool,
) -> Int32 {
  let mut low = 0
  let mut high = entries.length()
  while low < high {
    let middle = low + (high - low) / 2
    let value = entries[middle].coordinate
    if value < coordinate || (inclusive_upper && value == coordinate) {
      low = middle + 1
    } else {
      high = middle
    }
  }
  low
}

///|
fn survey_candidate_points(
  triangle : SamplingTriangle,
  northing_index : Array[SurveyIndexEntry],
  easting_index : Array[SurveyIndexEntry],
) -> ArrayView[SurveyIndexEntry] {
  let a = triangle.a
  let b = triangle.b
  let c = triangle.c
  let min_north = a.northing.min(b.northing).min(c.northing)
  let max_north = a.northing.max(b.northing).max(c.northing)
  if min_north > northing_index[northing_index.length() - 1].coordinate ||
    max_north < northing_index[0].coordinate {
    return northing_index[:0]
  }
  let min_east = a.easting.min(b.easting).min(c.easting)
  let max_east = a.easting.max(b.easting).max(c.easting)
  if min_east > easting_index[easting_index.length() - 1].coordinate ||
    max_east < easting_index[0].coordinate {
    return easting_index[:0]
  }
  let north_start = survey_index_bound(northing_index, min_north, false)
  let north_end = survey_index_bound(northing_index, max_north, true)
  if north_start == north_end {
    return northing_index[:0]
  }
  let east_start = survey_index_bound(easting_index, min_east, false)
  let east_end = survey_index_bound(easting_index, max_east, true)
  if north_end - north_start <= east_end - east_start {
    northing_index[north_start:north_end]
  } else {
    easting_index[east_start:east_end]
  }
}

///|
/// Checks measured elevations against every covering visible triangle.
/// The absolute elevation tolerance is inclusive. The comparison allows for
/// roundoff from interpolation when it is smaller than the tolerance.
pub fn check_survey_points(
  terrain : Terrain,
  points : ArrayView[SurveyPoint],
  tolerance : Double,
  surface_name? : String,
) -> SurveyReport raise SamplingError {
  if tolerance < 0.0 || !finite_sample_value(tolerance) {
    raise InvalidSample("survey tolerance must be finite and nonnegative")
  }
  if points.is_empty() {
    raise InvalidSample("at least one survey point is required")
  }
  let ids = Map([])
  let northing_index : Array[SurveyIndexEntry] = []
  let easting_index : Array[SurveyIndexEntry] = []
  let hits = []
  for index, point in points {
    if point.id.trim().is_empty() || ids.contains(point.id) {
      raise InvalidSample(
        "survey point #\{index + 1}: ID is blank or duplicated",
      )
    }
    if !finite_sample_value(point.northing) ||
      !finite_sample_value(point.easting) ||
      !finite_sample_value(point.elevation) {
      raise InvalidSample(
        "survey point '\{point.id}': coordinates must be finite",
      )
    }
    ids[point.id] = true
    northing_index.push({ coordinate: point.northing, point_index: index, })
    easting_index.push({ coordinate: point.easting, point_index: index, })
    hits.push(SurveyHitAccumulator::new())
  }
  northing_index.sort_by(compare_survey_entry)
  easting_index.sort_by(compare_survey_entry)
  each_visible_triangle(terrain, surface_name, fn(triangle) {
    for
      candidate in survey_candidate_points(
        triangle, northing_index, easting_index,
      ) {
      let index = candidate.point_index
      let point = points[index]
      if barycentric_elevation(
          triangle.a,
          triangle.b,
          triangle.c,
          point.northing,
          point.easting,
        )
        is Some(elevation) {
        hits[index].observe(point, triangle, elevation, tolerance)
      }
    }
  })
  let mut passed_count = 0
  let mut outside_tolerance_count = 0
  let mut uncovered_count = 0
  let results = []
  for index, point in points {
    let result = hits[index].result(point)
    match result.status {
      Passed => passed_count += 1
      OutsideTolerance => outside_tolerance_count += 1
      Uncovered => uncovered_count += 1
    }
    results.push(result)
  }
  {
    linear_unit: terrain.linear_unit,
    tolerance,
    passed_count,
    outside_tolerance_count,
    uncovered_count,
    results,
  }
}

///|
pub fn SurveyStatus::label(self : SurveyStatus) -> String {
  match self {
    Passed => "passed"
    OutsideTolerance => "outside_tolerance"
    Uncovered => "uncovered"
  }
}

///|
pub fn SurveyReport::passed(self : SurveyReport) -> Bool {
  self.outside_tolerance_count == 0 && self.uncovered_count == 0
}

///|
pub fn SurveyResult::to_json(self : SurveyResult) -> Json {
  {
    "id": ToJson::to_json(self.point.id),
    "northing": ToJson::to_json(self.point.northing),
    "easting": ToJson::to_json(self.point.easting),
    "measured_elevation": ToJson::to_json(self.point.elevation),
    "status": ToJson::to_json(self.status.label()),
    "hit_count": ToJson::to_json(self.hit_count),
    "min_elevation": metric_json(self.min_elevation),
    "max_elevation": metric_json(self.max_elevation),
    "max_absolute_error": metric_json(self.max_absolute_error),
    "worst_hit": match self.worst_hit {
      Some(hit) => hit.to_json()
      None => Json::null()
    },
  }
}

///|
pub fn SurveyReport::to_json(self : SurveyReport) -> Json {
  {
    "schema_version": 1,
    "passed": ToJson::to_json(self.passed()),
    "linear_unit": match self.linear_unit {
      Some(unit) => ToJson::to_json(unit)
      None => Json::null()
    },
    "tolerance": ToJson::to_json(self.tolerance),
    "passed_count": ToJson::to_json(self.passed_count),
    "outside_tolerance_count": ToJson::to_json(self.outside_tolerance_count),
    "uncovered_count": ToJson::to_json(self.uncovered_count),
    "results": ToJson::to_json(
      self.results.map(fn(result) { result.to_json() }),
    ),
  }
}
