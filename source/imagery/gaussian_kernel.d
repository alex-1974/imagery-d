/++ Internal shared sampled Gaussian coefficients; no public export. +/
module imagery.gaussian_kernel;
import std.math : exp;
@safe:
package(imagery) void gaussianWeights(double sigma,size_t radius,scope double[] output) pure nothrow @nogc
{
    assert(output.length==2*radius+1);
    if(sigma==0){output[]=0;output[radius]=1;return;}
    double sum=0;
    foreach(i;0..output.length)
    {
        const x=cast(long)i-cast(long)radius;
        output[i]=exp(-.5*(x/sigma)^^2);sum+=output[i];
    }
    foreach(ref value;output)value/=sum;
}
@safe pure nothrow @nogc unittest
{
    import std.math : abs;
    double[7] weights;gaussianWeights(1,3,weights[]);double sum=0;
    foreach(i,v;weights){assert(v==weights[$-1-i]);sum+=v;}assert(abs(sum-1)<1e-15);
    double[5] tiny;gaussianWeights(1e-300,2,tiny[]);assert(tiny==[0.,0.,1.,0.,0.]);
}
