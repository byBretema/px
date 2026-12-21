import myproj.shapes;
import myproj.tests.expect;

int main() { return myproj::tests::expect(myproj::shapes::square{2}.perimeter() == 8); }
