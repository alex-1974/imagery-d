module review.copy_negative;
import review.closed_delivery : Delivery;
void bad(ref Delivery original) { auto copy = original; }
