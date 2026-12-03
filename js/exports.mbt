///|
fn encode_result(operation : () -> Json raise) -> String {
  let response : Json = { "ok": true, "value": operation() } catch {
    error => { "ok": false, "error": error.to_string() }
  }
  response.stringify()
}

///|
#export_name("checkLandxml")
pub fn check_landxml(source : String) -> String {
  encode_result(() => @moontin.check(source).to_json())
}

///|
#export_name("sampleLandxml")
pub fn sample_landxml(
  source : String,
  northing : Double,
  easting : Double,
) -> String {
  encode_result(() => {
    @moontin.sample_elevation(@moontin.parse(source), northing, easting).to_json()
  })
}

///|
#export_name("meshWkt")
pub fn mesh_wkt(source : String) -> String {
  encode_result(() => {
    ToJson::to_json(@moontin.build_mesh(@moontin.parse(source)).to_wkt())
  })
}
