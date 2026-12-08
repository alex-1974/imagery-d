module alias_sentinel; void verify(T)() @safe { static assert(false, "BODY_INSTANTIATED"); } alias labelCanary=verify!uint;
