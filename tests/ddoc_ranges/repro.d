module repro;
/// Target.
void target() {}
/// Example.
@safe unittest
{
    assert(true);
}

/// The following declaration must not appear in the example.
void following() { assert(true); }
