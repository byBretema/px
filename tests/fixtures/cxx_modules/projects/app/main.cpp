#include <cstdio>

#include "myproj/plain/plain.hpp"

import myproj.shapes;
import myproj.app.greeting;

int main() {
  const myproj::shapes::square square{3};
  std::printf("%s: %d\n", myproj::app::greeting(), square.perimeter());
  return square.perimeter() == 12 && myproj::plain::seven() == 7 ? 0 : 1;
}
