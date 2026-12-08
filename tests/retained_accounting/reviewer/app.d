module review.app;
import review.closed_delivery : closedTrace, foreignAliasCounterexample, precommitFailure, occupiedAndEmpty, emptyGeometryStillOwns, Delivery, Registry;
import std.stdio : writeln;
void main() {
    closedTrace();
    foreignAliasCounterexample();
    precommitFailure();
    occupiedAndEmpty();
    emptyGeometryStillOwns();
    writeln("PASS: two subscribers/A+B/eviction/move/RAII/reuse, hidden-owner/writable-alias counterexample, precommit rollback, occupied outputs/.init, empty geometry; 8 tagged payload frees");
    writeln("sizeof Delivery=", Delivery.sizeof, "; Registry(3 records)=", Registry.sizeof,
        "; payload bytes/generation=64; allocator/control metadata not included");
}
