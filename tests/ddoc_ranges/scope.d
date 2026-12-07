module range_scope;
/// Target.
void target() {}
/// Documented multiline example.
@safe unittest
{
    assert(true);
}

/// The next function.
void following()
{
    assert(true);
}

unittest { assert(true); }
/// A second documented test.
unittest { assert(true); }
int afterTests;

struct S
{
    /// A member.
    void member() {}
    /// A member example.
    @safe unittest { assert(true); }
    void afterMember() {}
    invariant() { assert(true); }
    int afterInvariant;
    /// A final member example.
    unittest { assert(true); }
}

/// A final module example.
unittest { assert(true); }
