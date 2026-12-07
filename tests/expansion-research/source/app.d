module app;
import imagery.analysis.primitives : gaussianBlur,medianBlur,bilateralFilter;
import std.json : JSONValue,JSONType,parseJSON;
import std.file : readText;
import std.stdio : writeln;
import std.exception : enforce;
import core.time : MonoTime;
import std.algorithm : sort;
private double number(JSONValue v){return v.type==JSONType.integer?cast(double)v.integer:v.floating;}
void main(string[] args)
{
    JSONValue[] results;
    foreach(q;parseJSON(readText(args[1])).array)
    {
        float[] source;foreach(v;q["values"].array)source~=cast(float)number(v);
        auto output=new float[source.length];double[] rounds;
        foreach(i;0..8)
        {
            const start=MonoTime.currTime;
            switch(q["method"].str)
            {
                case "gaussian":enforce(gaussianBlur(source,q["w"].integer,q["h"].integer,1,output).hasValue);break;
                case "median":enforce(medianBlur(source,q["w"].integer,q["h"].integer,output).hasValue);break;
                case "bilateral":enforce(bilateralFilter(source,q["w"].integer,q["h"].integer,1,.1,output).hasValue);break;
                default:enforce(false);
            }
            const elapsed=(MonoTime.currTime-start).total!"nsecs"/1e6;if(i>=3)rounds~=elapsed;
        }
        JSONValue r;r["rounds_ms"]=JSONValue(rounds);rounds.sort;r["median_ms"]=JSONValue(rounds[2]);JSONValue[] samples;foreach(v;output)samples~=JSONValue(cast(double)v);r["values"]=JSONValue(samples);results~=r;
    }
    writeln(JSONValue(results));
}
