module review.escape_negative;
import review.closed_delivery : Delivery;
auto bad(ref Delivery original) { return original.lease; }
