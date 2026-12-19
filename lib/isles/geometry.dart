/// Board geometry: hex tiles, their corners (where Inns stand) and their sides
/// (where Passages run).
///
/// A corner is named by the 3 hexes that meet there and a side by the 2 hexes it
/// separates. Some of those hexes may be sea, which keeps the island's coast simple:
/// a corner or side belongs to the island if it touches at least one land tile.
library;

/// A hex position in axial coordinates.
class Hex implements Comparable<Hex> {
  const Hex(this.q, this.r);

  /// Accepts `-0.0` too: a web build sends every number as a double.
  factory Hex.fromJson(List<dynamic> j) => Hex((j[0] as num).toInt(), (j[1] as num).toInt());

  final int q;
  final int r;
  int get s => -q - r;

  static const origin = Hex(0, 0);

  /// The six neighbour directions, in rotational order: consecutive directions are
  /// neighbours of each other, so `this`, `this + d[i]` and `this + d[i + 1]` meet at a corner.
  static const directions = [Hex(1, 0), Hex(1, -1), Hex(0, -1), Hex(-1, 0), Hex(-1, 1), Hex(0, 1)];

  Hex operator +(Hex o) => Hex(q + o.q, r + o.r);
  List<Hex> get neighbors => [for (final d in directions) this + d];
  int distanceTo(Hex o) => ((q - o.q).abs() + (r - o.r).abs() + (s - o.s).abs()) ~/ 2;

  /// The ring this hex is on, counted from the centre (0 = the centre tile).
  int get ring => distanceTo(origin);

  /// All hexes within [radius] of the centre.
  static List<Hex> disc(int radius) => [
    for (var q = -radius; q <= radius; q++)
      for (var r = -radius; r <= radius; r++)
        if ((-q - r).abs() <= radius) Hex(q, r),
  ];

  /// The 6 corners of this hex.
  List<Vertex> get corners => [
    for (var i = 0; i < 6; i++) Vertex(this, this + directions[i], this + directions[(i + 1) % 6]),
  ];

  /// The 6 sides of this hex.
  List<Edge> get sides => [for (final d in directions) Edge(this, this + d)];

  /// `x == 0 ? 0 : x` turns a web build's -0 into a plain 0.
  List<int> toJson() => [q == 0 ? 0 : q, r == 0 ? 0 : r];

  @override
  int compareTo(Hex o) => q != o.q ? q.compareTo(o.q) : r.compareTo(o.r);
  @override
  bool operator ==(Object other) => other is Hex && other.q == q && other.r == r;
  @override
  int get hashCode => Object.hash(q, r);
  @override
  String toString() => '($q,$r)';
}

/// A corner where 3 hexes meet: a building spot.
class Vertex implements Comparable<Vertex> {
  factory Vertex(Hex x, Hex y, Hex z) {
    final h = [x, y, z]..sort();
    return Vertex._(h[0], h[1], h[2]);
  }
  const Vertex._(this.a, this.b, this.c);

  factory Vertex.fromJson(List<dynamic> j) => Vertex(
    Hex.fromJson(j[0] as List<dynamic>),
    Hex.fromJson(j[1] as List<dynamic>),
    Hex.fromJson(j[2] as List<dynamic>),
  );

  final Hex a, b, c;
  List<Hex> get hexes => [a, b, c];

  /// The 3 sides that end here.
  List<Edge> get edges => [Edge(a, b), Edge(a, c), Edge(b, c)];

  /// The corners one side away.
  List<Vertex> get neighbors => [for (final e in edges) e.otherEnd(this)];

  List<List<int>> toJson() => [a.toJson(), b.toJson(), c.toJson()];

  @override
  int compareTo(Vertex o) {
    for (final (x, y) in [(a, o.a), (b, o.b), (c, o.c)]) {
      final d = x.compareTo(y);
      if (d != 0) return d;
    }
    return 0;
  }

  @override
  bool operator ==(Object other) => other is Vertex && other.a == a && other.b == b && other.c == c;
  @override
  int get hashCode => Object.hash(a, b, c);
  @override
  String toString() => 'V$a$b$c';
}

/// A side between 2 hexes: a Passage spot.
class Edge implements Comparable<Edge> {
  factory Edge(Hex x, Hex y) => x.compareTo(y) <= 0 ? Edge._(x, y) : Edge._(y, x);
  const Edge._(this.a, this.b);

  factory Edge.fromJson(List<dynamic> j) =>
      Edge(Hex.fromJson(j[0] as List<dynamic>), Hex.fromJson(j[1] as List<dynamic>));

  final Hex a, b;

  /// The 2 hexes next to both [a] and [b]: with them, the side's two ends.
  List<Hex> get _flanks => [
    for (final n in a.neighbors)
      if (n.distanceTo(b) == 1) n,
  ];

  /// The two corners at the ends of this side. Worked out once per side and kept: the rules
  /// ask for them after every move.
  List<Vertex> get ends => _ends[this] ??= List.unmodifiable([for (final f in _flanks) Vertex(a, b, f)]);
  static final _ends = <Edge, List<Vertex>>{};

  Vertex otherEnd(Vertex v) => ends.firstWhere((e) => e != v);

  List<List<int>> toJson() => [a.toJson(), b.toJson()];

  @override
  int compareTo(Edge o) {
    final d = a.compareTo(o.a);
    return d != 0 ? d : b.compareTo(o.b);
  }

  @override
  bool operator ==(Object other) => other is Edge && other.a == a && other.b == b;
  @override
  int get hashCode => Object.hash(a, b);
  @override
  String toString() => 'E$a$b';
}
