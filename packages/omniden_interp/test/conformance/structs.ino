// Structs: initializers, nesting, arrays of structs, copies and pointers.
struct Point {
  int x;
  int y;
};

struct Rect {
  Point corner;
  int w, h;
};

Point pts[3] = {{1, 2}, {3, 4}, {5, 6}};

int area(Rect r) { return r.w * r.h; }

void grow(Rect *r) {
  r->w *= 2;
  r->h += 1;
}

Point mid(Point a, Point b) {
  Point m = {(a.x + b.x) / 2, (a.y + b.y) / 2};
  return m;
}

void setup() {
  Serial.begin(115200);
  Rect r = {{10, 20}, 3, 4};
  Serial.println(area(r));
  grow(&r);
  Serial.println(area(r));
  Serial.println(r.corner.y);
  Rect copy = r;
  copy.w = 100;
  Serial.println(r.w);
  Serial.println(copy.w);
  int sx = 0;
  for (int i = 0; i < 3; i++) sx += pts[i].x * pts[i].y;
  Serial.println(sx);
  Point m = mid(pts[0], pts[2]);
  Serial.println(m.x);
  Serial.println(m.y);
  Point *pp = &pts[1];
  pp->x = 30;
  Serial.println(pts[1].x);
  Point z = {};
  Serial.println(z.x + z.y);
  pts[0] = pts[2];
  pts[2].x = 0;
  Serial.println(pts[0].x);
}

void loop() {}
