#include <math.h>

double trig_identity(double x) {
    double s = sin(x);
    double c = cos(x);
    return s * s + c * c;
}

double power_root(double base, double exp_v) {
    return sqrt(pow(base, exp_v));
}
