///|
const DOUBLE_EPSILON : Double = 2.220446049250313e-16

///|
/// Keep zero and sub-resolution tolerances strict. Never round reported values.
fn exceeds_tolerance(
  magnitude : Double,
  tolerance : Double,
  roundoff : Double,
) -> Bool {
  magnitude > tolerance &&
  (tolerance <= roundoff || magnitude - tolerance > roundoff)
}

///|
fn coordinate_changed(a : Double, b : Double, tolerance : Double) -> Bool {
  let roundoff = a.abs().max(b.abs()) * DOUBLE_EPSILON
  exceeds_tolerance((a - b).abs(), tolerance, roundoff)
}

///|
/// Interpolation can cancel large vertex elevations even when the result is near zero.
fn SamplingTriangle::elevation_scale(self : SamplingTriangle) -> Double {
  self.a.elevation.abs().max(self.b.elevation.abs()).max(self.c.elevation.abs())
}

///|
fn elevation_roundoff(scale : Double) -> Double {
  scale * (4.0 * DOUBLE_EPSILON)
}

///|
// Subtracting large coordinates loses precision in short edges. Propagate
// each axis's coordinate uncertainty through the opposite span into area units.
fn area_within_tolerance(
  a : Point,
  b : Point,
  c : Point,
  area : Double,
  tolerance : Double,
) -> Bool {
  if area <= tolerance || tolerance == 0.0 {
    return area <= tolerance
  }
  let north = a.northing.abs().max(b.northing.abs()).max(c.northing.abs())
  let east = a.easting.abs().max(b.easting.abs()).max(c.easting.abs())
  let width = a.easting.max(b.easting).max(c.easting) -
    a.easting.min(b.easting).min(c.easting)
  let height = a.northing.max(b.northing).max(c.northing) -
    a.northing.min(b.northing).min(c.northing)
  let roundoff = north * DOUBLE_EPSILON * width +
    east * DOUBLE_EPSILON * height +
    area * (4.0 * DOUBLE_EPSILON)
  !exceeds_tolerance(area, tolerance, roundoff)
}
