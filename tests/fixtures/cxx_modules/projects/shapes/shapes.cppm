export module myproj.shapes;
import myproj.math;

export namespace myproj::shapes {
struct square {
  int side;
  [[nodiscard]] int perimeter() const { return myproj::math::twice(myproj::math::add(side, side)); }
};
} // namespace myproj::shapes
