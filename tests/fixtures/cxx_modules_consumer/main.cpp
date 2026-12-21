import myproj.math;
import myproj.shapes;

int main() { return myproj::shapes::square{5}.perimeter() == myproj::math::twice(10) ? 0 : 1; }
