// Learn more about moon.mod configuration:
// https://docs.moonbitlang.com/en/latest/toolchain/moon/module.html
//
// To add a dependency, run this command in your terminal:
//   moon add moonbitlang/x
//
// Or manually declare it in `import`, for example:
// import {
//   "moonbitlang/x@0.4.6",
// }

name = "eisem/moontin"

version = "0.2.0"

readme = "README.mbt.md"

repository = "https://github.com/Eisem/MoonTin"

license = "Apache-2.0"

keywords = [ "landxml", "tin", "terrain", "surveying" ]

preferred_target = "native"

description = "LandXML TIN terrain validation"

import {
  "moonbitlang/x@0.5.1",
  "moonbitlang/async@0.22.1",
  "Milky2018/xml@0.5.0",
}
