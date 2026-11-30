///|
priv struct EdgeUse {
  face_number : Int32
  forward : Bool
}

///|
priv struct SurfaceTopology {
  faces : Map[(String, String, String), Int32]
  edges : Map[(String, String), Array[EdgeUse]]
}

///|
fn SurfaceTopology::new() -> SurfaceTopology {
  { faces: Map([]), edges: Map([]), }
}

///|
fn sorted_face_key(
  a : String,
  b : String,
  c : String,
) -> (String, String, String) {
  let (lo, hi) = if a <= b { (a, b) } else { (b, a) }
  if c <= lo {
    (c, lo, hi)
  } else if c >= hi {
    (lo, hi, c)
  } else {
    (lo, c, hi)
  }
}

///|
fn SurfaceTopology::add_face(
  self : SurfaceTopology,
  vertices : (String, String, String),
  face_number : Int32,
  emit : (Rule, Int32?, Array[String], Array[Int32]) -> Unit,
) -> Bool {
  let (a, b, c) = vertices
  let key = sorted_face_key(a, b, c)
  if self.faces.get(key) is Some(first) {
    let (lo, mid, hi) = key
    emit(DuplicateFace, Some(face_number), [lo, mid, hi], [first])
    return false
  }
  self.faces[key] = face_number
  self.add_edge(a, b, face_number)
  self.add_edge(b, c, face_number)
  self.add_edge(c, a, face_number)
  true
}

///|
fn SurfaceTopology::add_edge(
  self : SurfaceTopology,
  start : String,
  end : String,
  face_number : Int32,
) -> Unit {
  let forward = start < end
  let key = if forward { (start, end) } else { (end, start) }
  let usage = EdgeUse::{ face_number, forward, }
  match self.edges.get(key) {
    Some(uses) => uses.push(usage)
    None => self.edges[key] = [usage]
  }
}

///|
fn SurfaceTopology::check_edges(
  self : SurfaceTopology,
  emit : (Rule, Int32?, Array[String], Array[Int32]) -> Unit,
) -> Unit {
  self.edges.each(fn(edge, uses) {
    let (a, b) = edge
    if uses.length() > 2 {
      emit(
        NonManifoldEdge,
        Some(uses[2].face_number),
        [a, b],
        uses.filter_map(fn(usage) {
          if usage.face_number == uses[2].face_number {
            None
          } else {
            Some(usage.face_number)
          }
        }),
      )
    } else if uses.length() == 2 && uses[0].forward == uses[1].forward {
      emit(SharedEdgeDirection, Some(uses[1].face_number), [a, b], [
        uses[0].face_number,
      ])
    }
  })
}

///|
fn SurfaceTopology::summarize(self : SurfaceTopology) -> (Int32, Int32) {
  let mut highest_face = 0
  self.faces.each(fn(_, number) { highest_face = highest_face.max(number) })
  // A negative entry identifies a root and stores the negated set size.
  let parents = FixedArray::make(highest_face + 1, -1)
  let mut boundary = 0
  let mut components = self.faces.length()
  self.edges.each(fn(_, uses) {
    if uses.length() == 1 {
      boundary += 1
    } else {
      let mut first = component_root(parents, uses[0].face_number)
      for index = 1; index < uses.length(); index = index + 1 {
        let other = component_root(parents, uses[index].face_number)
        if first != other {
          first = merge_components(parents, first, other)
          components -= 1
        }
      }
    }
  })
  (boundary, components)
}

///|
fn component_root(parents : FixedArray[Int32], face : Int32) -> Int32 {
  let mut root = face
  while parents[root] >= 0 {
    root = parents[root]
  }
  let mut child = face
  while child != root {
    let parent = parents[child]
    parents[child] = root
    child = parent
  }
  root
}

///|
fn merge_components(
  parents : FixedArray[Int32],
  first : Int32,
  second : Int32,
) -> Int32 {
  let (large, small) = if parents[first] <= parents[second] {
    (first, second)
  } else {
    (second, first)
  }
  parents[large] += parents[small]
  parents[small] = large
  large
}
