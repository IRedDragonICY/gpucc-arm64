#include <math.h>

extern double trig_identity(double x);
extern double power_root(double base, double exp_v);

int main(void) {
    double t = trig_identity(1.2345);
    if (fabs(t - 1.0) > 1e-9) return 1;
    double pr = power_root(4.0, 6.0); /* sqrt(4096) = 64 */
    if (fabs(pr - 64.0) > 1e-9) return 2;
    if (fabs(sqrt(144.0) - 12.0) > 1e-9) return 3;
    return 0;
}
