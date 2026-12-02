// bugprone-integer-division: the fraction is lost before the conversion.
int main(int argc, char**) {
    const double half = argc / 2;
    return half > 1.0 ? 1 : 0;
}
