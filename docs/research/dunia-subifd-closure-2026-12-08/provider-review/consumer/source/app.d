module app;
import imageio.tiff : inspect, planRegion, decodeRegion;
import transport : MemorySource;
import std.file : read;
import std.json : JSONValue, parseJSON;
import std.stdio : writeln;
import std.exception : enforce;
void main(string[] args)
{
    auto requests = parseJSON(cast(string)read(args[1]));
    JSONValue[] output;
    foreach (q; requests.arrayNoRef)
    {
        auto source = new MemorySource(cast(ubyte[])read(q["path"].str));
        auto a=inspect(source);
        auto b=planRegion(source,0,0,2,2);
        auto c=decodeRegion(source,0,0,2,2);
        enforce(a.ok && b.ok && c.ok,"public path failed: "~q["name"].str);
        JSONValue r;
        r["name"]=q["name"];
        r["hasSubIfds"]=JSONValue(a.info.hasSubIfds);
        r["subIfdCount"]=JSONValue(a.info.subIfdCount);
        r["planHasSubIfds"]=JSONValue(b.plan.info.hasSubIfds);
        r["planSubIfdCount"]=JSONValue(b.plan.info.subIfdCount);
        r["decodedHasSubIfds"]=JSONValue(c.sourceInfo.hasSubIfds);
        r["decodedSubIfdCount"]=JSONValue(c.sourceInfo.subIfdCount);
        r["pixels"]=JSONValue(c.region.data);
        output~=r;
    }
    writeln(JSONValue(output).toPrettyString());
}
