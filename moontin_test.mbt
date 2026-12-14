///|
test "reads prefixed LandXML and preserves northing and easting order" {
  let source =
    #|<l:LandXML xmlns:l="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|  <l:Surfaces><l:Surface name="Terrain"><l:Definition surfType="TIN">
    #|    <l:Pnts><l:P id="01">100 200 10</l:P><l:P id="2">100 201 11</l:P><l:P id="3">101 200 12</l:P></l:Pnts>
    #|    <l:Faces><l:F>01 2 3</l:F></l:Faces>
    #|  </l:Definition></l:Surface></l:Surfaces>
    #|</l:LandXML>
  assert_true(@moontin.check(source, max_records=4).passed())
  try @moontin.check(source, max_records=3) catch {
    @moontin.InvalidLandXml(message) =>
      assert_true(message.contains("record limit"))
    error => raise error
  } noraise {
    _ => fail("expected the fourth record to exceed the limit")
  }
  let terrain = @moontin.parse(source)
  let first = terrain.surfaces[0].points[0]
  assert_eq(first.id, "01")
  assert_eq(first.northing, 100.0)
  assert_eq(first.easting, 200.0)
  assert_true(@moontin.validate(terrain).is_empty())
}

///|
test "rejects document type declarations before reading XML events" {
  try
    @moontin.parse("<!DOCTYPE LandXML SYSTEM \"local.dtd\"><LandXML/>")
  catch {
    error => assert_true(error is @moontin.InvalidLandXml(_))
  } noraise {
    _ => fail("expected a LandXML error")
  }
}

///|
test "continues after malformed records and retains original face ordinals" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="bad">wrong 200 10</P><P id="1">100 200 10</P><P id="2">100 201 11</P><P id="3">101 200 12</P></Pnts>
    #|<Faces><F>1 2</F><F>1 2 99</F><F>1 2 3</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(source)
  assert_false(report.passed())
  assert_eq(report.record_issues.length(), 2)
  assert_eq(report.record_issues[0].record_kind, "point")
  assert_eq(report.record_issues[1].record_number, 1)
  assert_eq(report.diagnostics.length(), 1)
  assert_eq(report.diagnostics[0].face_number, Some(2))
  let summary = report.surfaces[0]
  assert_eq(summary.indexed_faces, 1)
  assert_eq(summary.boundary_edges, 3)
  assert_eq(summary.connected_components, 1)
  assert_true(summary.bounds is Some(bounds) && bounds.max_elevation == 12.0)
}

///|
test "counts a connected pair and one isolated face" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 0</P><P id="2">0 1 0</P><P id="3">1 0 0</P><P id="4">1 1 0</P>
    #|<P id="5">10 10 0</P><P id="6">10 11 0</P><P id="7">11 10 0</P></Pnts>
    #|<Faces><F>1 2 3</F><F>3 2 4</F><F>5 6 7</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(source)
  assert_true(report.passed())
  assert_eq(report.surfaces[0].connected_components, 2)
  assert_eq(report.surfaces[0].boundary_edges, 7)
  assert_eq(report.surfaces[0].boundary_loops, 2)
}

///|
test "strict mode and truncation use full diagnostic totals" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 0</P><P id="2">0 1 0</P><P id="3">1 0 0</P></Pnts>
    #|<Faces><F>1 2 3</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let normal = @moontin.check(source, max_diagnostics=0)
  assert_true(normal.passed())
  assert_true(normal.truncated)
  assert_eq(normal.warning_count, 1)
  assert_true(normal.record_issues.is_empty())
  let strict = @moontin.check(source, strict=true, max_diagnostics=0)
  assert_false(strict.passed())
  let failing = @moontin.check(source, area_tolerance=1.0, max_diagnostics=1)
  assert_false(failing.passed())
  assert_true(failing.truncated)
  assert_eq(failing.error_count, 1)
  assert_eq(failing.warning_count, 1)
  assert_eq(failing.record_issues.length() + failing.diagnostics.length(), 1)
}

///|
test "skipped grid surface preserves exact ordinal of later TIN" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Grid"><Definition surfType="GRID"/></Surface>
    #|<Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 0</P><P id="2">0 1 0</P><P id="3">1 0 0</P></Pnts>
    #|<Faces><F>1 2 99</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(source)
  assert_eq(report.warning_count, 1)
  assert_eq(report.record_issues[0].surface_number, 1)
  assert_eq(report.error_count, 1)
  assert_eq(report.surfaces[0].surface_number, 2)
  assert_eq(report.diagnostics[0].surface_number, 2)
}

///|
test "reports locations for malformed records, duplicate points and later faces" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Imperial linearUnit="foot"/></Units>
    #|<Surfaces><Surface name="Survey"><Definition surfType="TIN"><Pnts>
    #|  <P id="1">1e3 2e3 3</P>
    #|  <P id="1">1000 2000 4</P>
    #|  <P id="2" pntRef="123"/>
    #|  <P id="3">1001 2000 3</P>
    #|</Pnts><Faces>
    #|  <F>1 3</F>
    #|  <F>1 3 99</F>
    #|</Faces></Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(source)
  assert_eq(report.linear_unit, Some("foot"))
  assert_eq(report.record_issues[0].code, "invalid_point")
  assert_true(
    report.record_issues[0].message.contains("external point references"),
  )
  assert_eq(report.record_issues[0].location.line, 6)
  assert_eq(report.record_issues[1].location.line, 9)
  assert_eq(report.record_issues[1].location.column, 3)
  assert_eq(report.diagnostics[0].rule.code(), "duplicate_point")
  assert_true(
    report.diagnostics[0].location is Some(position) && position.line == 5,
  )
  assert_eq(report.diagnostics[2].face_number, Some(2))
  assert_true(
    report.diagnostics[2].location is Some(position) && position.line == 10,
  )
}

///|
test "rejects deeply nested XML" {
  let source = StringBuilder()
  for _ in 0..<129 {
    source.write_string("<node>")
  }
  for _ in 0..<129 {
    source.write_string("</node>")
  }
  try @moontin.parse(source.to_string()) catch {
    @moontin.InvalidLandXml(message) =>
      assert_true(message.contains("nesting limit"))
    error => raise error
  } noraise {
    _ => fail("expected the XML nesting limit to be enforced")
  }
}

///|
test "surface counts distinguish invalid visible faces from invisible faces" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 0</P><P id="2">0 1 0</P><P id="3">1 0 0</P>
    #|<P id="4">1 1 0</P><P id="4">8 8 8</P></Pnts>
    #|<Faces><F>1 2 3</F><F>1 2 99</F><F i="1">1 3 2</F><F>1 2</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(source)
  let summary = report.surfaces[0]
  assert_eq(summary.decoded_points, 5)
  assert_eq(summary.usable_points, 3)
  assert_eq(summary.decoded_faces, 3)
  assert_eq(summary.indexed_faces, 1)
  assert_eq(summary.skipped_visible_faces, 1)
  assert_eq(summary.invisible_faces, 1)
  assert_eq(report.record_issues.length(), 1)
}

///|
test "two triangles touching at one point produce a branching boundary" {
  let xml =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 0</P><P id="2">0 1 0</P><P id="3">1 0 0</P>
    #|<P id="4">0 -1 0</P><P id="5">-1 0 0</P></Pnts>
    #|<Faces><F>1 2 3</F><F>1 4 5</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(xml)
  assert_eq(report.surfaces[0].boundary_loops, 0)
  assert_eq(report.surfaces[0].branched_boundaries, 1)
  assert_eq(report.error_count, 1)
  assert_eq(report.diagnostics[0].rule.code(), "branching_boundary")
  assert_eq(report.diagnostics[0].point_ids, ["1"])
  assert_eq(report.diagnostics[0].related_faces[0].number, 2)
}

///|
test "face geometry sums only valid unique visible triangles" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 0</P><P id="2">0 3 4</P><P id="3">2 0 0</P></Pnts>
    #|<Faces><F>1 2 3</F><F>3 2 1</F><F i="1">3 1 2</F><F>1 2 9</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let geometry = @moontin.check(source).surfaces[0].geometry
  assert_eq(geometry.projected_area, Some(3.0))
  assert_eq(geometry.surface_area, Some(5.0))
  assert_eq(geometry.measured_faces, 1)
  assert_eq(geometry.overflow_faces, 0)
  assert_true(
    geometry.max_grade_percent is Some(grade) &&
    (grade - 400.0 / 3.0).abs() < 1.0e-10,
  )
}

///|
test "survey rejects a control point if any overlapping face is outside tolerance" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Surfaces><Surface name="Lower"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 10</P><P id="2">0 1 10</P><P id="3">1 0 10</P></Pnts>
    #|<Faces><F>1 2 3</F></Faces></Definition></Surface>
    #|<Surface name="Upper"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 11</P><P id="2">0 1 11</P><P id="3">1 0 11</P></Pnts>
    #|<Faces><F>1 2 3</F></Faces></Definition></Surface></Surfaces></LandXML>
  let terrain = @moontin.parse(source)
  let points : Array[@moontin.SurveyPoint] = [
    { id: "control", northing: 0.25, easting: 0.25, elevation: 10.0, },
  ]
  let result = @moontin.check_survey_points(terrain, points[:], 0.5).results[0]
  assert_true(result.status is OutsideTolerance)
  assert_eq(result.hit_count, 2)
  assert_eq(result.min_elevation, Some(10.0))
  assert_eq(result.max_elevation, Some(11.0))
  assert_true(result.worst_hit is Some(hit) && hit.surface_name == "Upper")
  assert_true(
    @moontin.check_survey_points(terrain, points[:], 0.5, surface_name="Lower").passed(),
  )
}

///|
test "survey accepts the one-centimeter boundary in both directions" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Flat"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 100</P><P id="2">0 1 100</P><P id="3">1 0 100</P></Pnts>
    #|<Faces><F>1 2 3</F></Faces></Definition></Surface></Surfaces></LandXML>
  let terrain = @moontin.parse(source)
  let points : Array[@moontin.SurveyPoint] = [
    { id: "upper-limit", northing: 0.25, easting: 0.25, elevation: 100.01, },
    { id: "lower-limit", northing: 0.25, easting: 0.25, elevation: 99.99, },
    { id: "inside", northing: 0.25, easting: 0.25, elevation: 100.0099, },
    { id: "above", northing: 0.25, easting: 0.25, elevation: 100.0101, },
    { id: "below", northing: 0.25, easting: 0.25, elevation: 99.9899, },
  ]
  let accepted = @moontin.check_survey_points(terrain, points[:3], 0.01)
  assert_true(accepted.passed())
  assert_eq(accepted.passed_count, 3)
  let rejected = @moontin.check_survey_points(terrain, points[3:], 0.01)
  assert_false(rejected.passed())
  assert_eq(rejected.outside_tolerance_count, 2)
  let exact = @moontin.check_survey_points(
    terrain,
    [
      {
        id: "zero-tolerance",
        northing: 0.25,
        easting: 0.25,
        elevation: 100.00000000000001,
      },
    ],
    0.0,
  )
  assert_eq(exact.outside_tolerance_count, 1)
}

///|
test "survey accepts the one-centimeter boundary on a slope" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Slope"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 100</P><P id="2">0 1 101</P><P id="3">1 0 102</P></Pnts>
    #|<Faces><F>1 2 3</F></Faces></Definition></Surface></Surfaces></LandXML>
  let terrain = @moontin.parse(source)
  let points : Array[@moontin.SurveyPoint] = [
    { id: "lower-limit", northing: 0.06, easting: 0.1, elevation: 100.21, },
    { id: "upper-limit", northing: 0.06, easting: 0.1, elevation: 100.23, },
    { id: "outside", northing: 0.06, easting: 0.1, elevation: 100.2099, },
  ]
  let accepted = @moontin.check_survey_points(terrain, points[:2], 0.01)
  assert_true(accepted.passed())
  assert_eq(accepted.passed_count, 2)
  let rejected = @moontin.check_survey_points(terrain, points[2:], 0.01)
  assert_false(rejected.passed())
  assert_eq(rejected.outside_tolerance_count, 1)
}

///|
test "survey accepts the one-centimeter boundary near zero on a slope" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Surfaces><Surface name="Slope"><Definition surfType="TIN">
    #|<Pnts><P id="1">0 0 100</P><P id="2">0 1 101</P><P id="3">1 0 -100</P></Pnts>
    #|<Faces><F>1 2 3</F></Faces></Definition></Surface></Surfaces></LandXML>
  let terrain = @moontin.parse(source)
  let points : Array[@moontin.SurveyPoint] = [
    { id: "upper-limit", northing: 0.5, easting: 0.01, elevation: 0.02, },
    { id: "outside", northing: 0.5, easting: 0.01, elevation: 0.0201, },
  ]
  let report = @moontin.check_survey_points(terrain, points[:], 0.01)
  assert_true(report.results[0].status is Passed)
  assert_true(report.results[1].status is OutsideTolerance)
}

///|
test "contour joins adjacent triangles across their shared edge" {
  let xml =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Surfaces><Surface name="Ramp"><Definition surfType="TIN">
    #|<Pnts><P id="a">0 0 0</P><P id="b">0 1 1</P><P id="c">1 0 0</P><P id="d">1 1 1</P></Pnts>
    #|<Faces><F>a b c</F><F>c b d</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.extract_contours(@moontin.parse(xml), [0.5])
  assert_eq(report.paths.length(), 1)
  let path = report.paths[0]
  assert_false(path.closed)
  assert_eq(path.points.length(), 3)
  assert_eq(path.points[1].northing, 0.5)
  assert_true(path.points.all(fn(point) { point.easting == 0.5 }))
}

///|
test "LandXML writer preserves escaped names and hides and renumbers on request" {
  let source =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Imperial linearUnit="foot"/></Units>
    #|<Surfaces><Surface name="A &amp; B"><Definition surfType="TIN">
    #|<Pnts><P id="a&amp;b">0 0 0</P><P id="02">0 1 0</P><P id="3">1 0 0</P><P id="4">1 1 0</P></Pnts>
    #|<Faces><F>a&amp;b 02 3</F><F i="1">3 02 4</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let original = @moontin.parse(source)
  let restored = @moontin.parse(@moontin.write_landxml(original))
  assert_eq(restored.surfaces[0].name, "A & B")
  assert_eq(restored.surfaces[0].points[0].id, "a&b")
  assert_false(restored.surfaces[0].faces[1].visible)
  assert_false(@moontin.compare_terrain(original, restored).changed())
  let visible = @moontin.parse(
    @moontin.write_landxml(original, visible_only=true, renumber_points=true),
  )
  assert_eq(visible.linear_unit, Some("foot"))
  assert_eq(visible.surfaces[0].points.length(), 3)
  assert_eq(visible.surfaces[0].faces[0].vertices, ("1", "2", "3"))
}

///|
test "ignores unrelated subtrees but reports nested elements in TIN records" {
  let xml =
    #|<LandXML xmlns="http://www.landxml.org/schema/LandXML-1.2" version="1.2">
    #|<Units><Metric linearUnit="meter"/></Units>
    #|<Feature><Surfaces><Surface name="Ignored"><Definition surfType="TIN"/></Surface></Surfaces></Feature>
    #|<Surfaces><Surface name="Terrain"><Definition surfType="TIN">
    #|<Pnts><P id="a">0 0 0</P><P id="b">0 1 0</P><P id="c">1 0 0</P></Pnts>
    #|<Faces><F>a b c<ext:Note xmlns:ext="urn:extension"/></F><F>a b c</F></Faces>
    #|</Definition></Surface></Surfaces></LandXML>
  let report = @moontin.check(xml)
  assert_eq(report.surfaces.length(), 1)
  assert_eq(report.surfaces[0].indexed_faces, 1)
  assert_eq(report.error_count, 1)
  assert_eq(report.record_issues[0].record_number, 1)
  assert_true(
    report.record_issues[0].message.contains("unexpected XML inside face"),
  )
  let broken = xml.replace(old="<Feature>", new="<Different>")
  try @moontin.check(broken) catch {
    _ => ()
  } noraise {
    _ => fail("expected invalid XML in unrelated data to be rejected")
  }
}
