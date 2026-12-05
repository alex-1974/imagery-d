module ranges_lazy_spatial;
import imagery : gaussianBlur;
import std.range : iota;
import std.algorithm : map;
@safe void invalid() {
 auto input=iota(0,4).map!(v=>cast(float)v);
 float[] output=new float[4];
 auto result=input.gaussianBlur(2,2,1.0f,output);
}
