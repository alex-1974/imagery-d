/+ dub.sdl:
name "result-projection-runtime"
dependency "error-d" version="~>0.4.1"
+/
// Reduced DMD 2.111/2.112 return-buffer failure. The default complete-value
// boundary must run correctly. DirectProjection and NamedProjection retain
// the failing diagnostic forms; do not enable them in ordinary qualification.
module result_projection_runtime;
import error_d : Result;
import std.exception : enforce;

struct Owner
{
    int* data;
    ulong[16] metadata;
    this(this) @safe nothrow @nogc {}
    ~this() @safe nothrow @nogc {}
}
struct Composite { Owner owner; ulong[48] more; }
enum Error { invalid }
alias Whole=Result!(Composite,Error);
alias Part=Result!(Owner,Error);

Whole make()
{
    Composite c;
    c.owner.metadata[]=9;
    c.more[]=17;
    return Whole.success(c);
}
Part pack(Owner owner) { return Part.success(owner); }
pragma(inline, false)
Composite fullValue(ref Whole whole) { return whole.value(); }
Part project()
{
    auto whole=make();
    version(DirectProjection) return pack(whole.value().owner);
    else version(NamedProjection)
    {
        auto composite=whole.value();
        return pack(composite.owner);
    }
    else
    {
        auto composite=fullValue(whole);
        return pack(composite.owner);
    }
}
void main()
{
    auto part=project();
    enforce(part.hasValue);
    auto owner=part.value();
    foreach(value;owner.metadata)enforce(value==9);
    import std.stdio : writeln;
    writeln("RESULT_PROJECTION_RUNTIME=PASS; complete payload before smaller owner Result");
}
