/++
Filter scalar images, find edges and segment masks using caller-supplied
arrays. Allocate the destination arrays first, then call an operation with its
image width and height. Use `import imagery;` for the common names or this
module for advanced parallel and staged forms.
+/
module imagery.analysis.primitives;

import std.math : exp, sqrt, abs, log, atan2, isFinite;
import raster.parallel_rows : parallelRows, ParallelRowsResult;
public import imagery.result : ImageOpError, ImageOpResult, ImageOpValue;

private ImageOpResult bad(ImageOpError e) @safe pure nothrow @nogc { return ImageOpResult.failure(e); }
private bool positive(float x) @safe pure nothrow @nogc { return x > 0 && isFinite(x); }
private bool nonNegative(float x) @safe pure nothrow @nogc { return x >= 0 && isFinite(x); }
private ImageOpResult done() @safe pure nothrow @nogc { return ImageOpResult.success(); }
private ImageOpResult fromRows(ParallelRowsResult r) @safe pure nothrow @nogc { return r == ParallelRowsResult.completed ? done() : bad(ImageOpError.executionFailed); }
private size_t at(size_t w, size_t x, size_t y) @safe pure nothrow @nogc { return y * w + x; }
private bool valid(size_t w, size_t h, scope const(float)[] p) @safe pure nothrow @nogc { return w != 0 && h != 0 && p.length == w * h; }
private float px(scope const(float)[] p, size_t w, size_t h, long x, long y) @safe pure nothrow @nogc {
    if (x < 0) x = 0; else if (x >= cast(long)w) x = cast(long)w - 1;
    if (y < 0) y = 0; else if (y >= cast(long)h) y = cast(long)h - 1;
    return p[at(w, cast(size_t)x, cast(size_t)y)];
}

@safe unittest {
    float[] p = [0, 0, 0, 0, 1, 0, 0, 0, 0]; float[] blurred = new float[](9);
    assert(gaussianBlur(p, 3, 3, 1, blurred).hasValue); assert(blurred.length == 9);
    float[] gx = new float[](9), gy = new float[](9); assert(sobel(p, 3, 3, gx, gy).hasValue);
    assert(gx.length == 9 && gy.length == 9);
    ubyte[] mask = [1,1,0,1,1,0,0,0,1], opened = new ubyte[](9); assert(open(mask,3,3,1,opened).hasValue);
    uint[] labels = new uint[](9); assert(tryConnectedComponents(mask,3,3,labels).value()==2);
    ubyte[] filled = new ubyte[](9); assert(floodFill(p,3,3,1,1,0.1f,filled).hasValue); assert(filled[4] == 1);
    auto cgx = new float[](9), cgy = new float[](9), mag = new float[](9); assert(cannyGradient(p,3,3,cgx,cgy,mag).hasValue);
    ubyte[] fifo = new ubyte[](9), frontier = new ubyte[](9);
    assert(cannyFromGradient(cgx,cgy,mag,3,3,0.1f,0.2f,fifo).hasValue); assert(cannyFromGradientFrontier(cgx,cgy,mag,3,3,0.1f,0.2f,frontier).hasValue);
    assert(fifo == frontier);
}

/++
 Soften an image by replacing each pixel with a weighted average of its neighbors; nearer neighbors count more (a Gaussian blur).
 Use it to reduce noise or fine detail, for example before finding edges. A larger `sigma` averages over a wider area. Boundary pixels are replicated, and the discrete support radius is round(3*sigma). Supply a finite positive sigma with a representable kernel size. This convenience form allocates a kernel and a full temporary plane on each valid call.

 The destination is already allocated; it is not resized. Source dimensions must have a representable product. No mask or NoData policy is inferred.

 Params:
   src = Read-only input samples in row-major order; shape must match the supplied dimensions.
   width = Image or grid width in pixels.
   height = Image or grid height in pixels.
   sigma = Standard deviation of the blur in pixels; larger values blur more. Finite and positive, and the temporary kernel must fit addressable storage.
   dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`; `invalidParameter` when `sigma` is not a finite number greater than zero. On failure nothing is written to the output.
+/
ImageOpResult gaussianBlur(scope const(float)[] src, size_t width, size_t height, float sigma, ref float[] dst) @safe {
    if(!valid(width,height,src))return bad(ImageOpError.invalidSize); if(dst.length < src.length)return bad(ImageOpError.outputTooShort); if(!positive(sigma))return bad(ImageOpError.invalidParameter);
    auto r = cast(size_t)(sigma * 3.0f + 0.5f); auto k = new float[](r * 2 + 1); float sum=0;
    foreach (i; 0 .. k.length) { auto d = cast(float)(cast(long)i - cast(long)r); k[i] = exp(-(d*d)/(2*sigma*sigma)); sum += k[i]; }
    foreach (ref v; k) v /= sum; auto tmp = new float[](src.length);
    foreach (y; 0 .. height) foreach (x; 0 .. width) { float v=0; foreach (i; 0 .. k.length) { auto xx=cast(long)x+cast(long)i-cast(long)r; if(xx<0)xx=0;else if(xx>=cast(long)width)xx=cast(long)width-1; v += src[y*width+cast(size_t)xx]*k[i]; } tmp[y*width+x] = v; }
    foreach (y; 0 .. height) foreach (x; 0 .. width) { float v=0; foreach (i; 0 .. k.length) { auto yy=cast(long)y+cast(long)i-cast(long)r; if(yy<0)yy=0;else if(yy>=cast(long)height)yy=cast(long)height-1; v += tmp[cast(size_t)yy*width+x]*k[i]; } dst[y*width+x] = v; } return done(); }

/// Smooth a dense plane using ordinary and UFCS calls; both write explicit outputs.
@safe unittest
{
    import std.math : abs;
    float[9] source=1;
    float[] output=new float[9];
    assert(gaussianBlur(source[],3,3,1,output).hasValue);
    float[] ufcsOutput=new float[9];
    assert(source[].gaussianBlur(3,3,1,ufcsOutput).hasValue);
    assert(output==ufcsOutput);
    foreach(value;output) assert(abs(value-1)<1e-6f);
    float[] shortOutput=[42.0f];
    assert(source[].gaussianBlur(3,3,1,shortOutput).error()==ImageOpError.outputTooShort);
    assert(shortOutput[0]==42);
}


/++
 Soften an image like `gaussianBlur`, spreading the rows over several worker threads.
 The blur runs as one horizontal and one vertical pass. Use it for large images; `workers` limits the number of threads.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  sigma = Standard deviation of the blur in pixels; larger values blur more. Finite and positive, and the temporary kernel must fit addressable storage.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.
  workers = Upper limit on the number of worker threads; zero lets raster-d choose.
  chunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`; `invalidParameter` when `sigma` is not a finite number greater than zero; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult gaussianBlurParallel(scope const(float)[] src,size_t w,size_t h,float sigma,ref float[] dst,size_t workers=0,size_t chunk=1) @trusted {
    if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(dst.length<src.length)return bad(ImageOpError.outputTooShort); if(!positive(sigma))return bad(ImageOpError.invalidParameter);auto r=cast(size_t)(sigma*3.0f+0.5f);auto k=new float[](r*2+1);float sum=0;foreach(i;0..k.length){auto d=cast(float)(cast(long)i-cast(long)r);k[i]=exp(-(d*d)/(2*sigma*sigma));sum+=k[i];}foreach(ref v;k)v/=sum;auto tmp=new float[](src.length);auto a=parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w){float v=0;foreach(i;0..k.length){auto xx=cast(long)x+cast(long)i-cast(long)r;if(xx<0)xx=0;else if(xx>=cast(long)w)xx=cast(long)w-1;v+=src[y*w+cast(size_t)xx]*k[i];}tmp[y*w+x]=v;}return true;});if(a!=ParallelRowsResult.completed)return fromRows(a);return fromRows(parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w){float v=0;foreach(i;0..k.length){auto yy=cast(long)y+cast(long)i-cast(long)r;if(yy<0)yy=0;else if(yy>=cast(long)h)yy=cast(long)h-1;v+=tmp[cast(size_t)yy*w+x]*k[i];}dst[y*w+x]=v;}return true;}));
}

/++
 Remove isolated bright or dark pixels, such as speckle noise, by replacing each pixel with the median of the 3x3 pixels around it.
 The median is the middle value of the nine, so a single outlier does not change the result. Boundary pixels are replicated. The destination must already hold at least the input sample count and must not overlap the input. This allocating convenience form uses temporary neighborhood storage.

 Params:
   src = Read-only input samples in row-major order; shape must match the supplied dimensions.
   width = Image or grid width in pixels.
   height = Image or grid height in pixels.
   dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult medianBlur(scope const(float)[] src, size_t width, size_t height, ref float[] dst) @safe {
    if(!valid(width,height,src))return bad(ImageOpError.invalidSize); if(dst.length < src.length)return bad(ImageOpError.outputTooShort); auto a = new float[9];
    foreach (y; 0 .. height) foreach (x; 0 .. width) { size_t n; foreach (dy; -1 .. 2) foreach (dx; -1 .. 2) a[n++] = px(src,width,height,cast(long)x+dx,cast(long)y+dy); import std.algorithm : sort; a.sort(); dst[at(width,x,y)] = a[4]; } return done(); }

/// Remove an isolated bright impulse while preserving the input.
@safe unittest
{
    float[9] source=0; source[4]=1;
    float[] output=new float[9];
    assert(source[].medianBlur(3,3,output).hasValue);
    assert(output[4]==0 && source[4]==1);
}

/// Compatibility spelling retained for direct module users.
alias medianFilter = medianBlur;

/++
 Smooth an image while keeping its edges sharp.
 Each output pixel is a weighted average of the pixels around it. A neighbor counts more when it is close and when its value is similar, so pixels on the far side of an edge hardly contribute. The window radius is round(2.5 * `spatialSigma`) pixels, and boundary pixels are replicated.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  width = Image or grid width in pixels.
  height = Image or grid height in pixels.
  spatialSigma = How far neighbors reach, in pixels; larger values average over a wider area. Finite and positive.
  rangeSigma = How different a neighbor's value may be and still count, in input sample units; larger values blur across stronger edges. Finite and positive.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`; `invalidParameter` when `spatialSigma` or `rangeSigma` is not a finite number greater than zero. On failure nothing is written to the output.
+/
ImageOpResult bilateralFilter(scope const(float)[] src, size_t width, size_t height,
    float spatialSigma, float rangeSigma, ref float[] dst) @safe {
    if(!valid(width, height, src))return bad(ImageOpError.invalidSize); if(dst.length < src.length)return bad(ImageOpError.outputTooShort); if(!positive(spatialSigma) || !positive(rangeSigma))return bad(ImageOpError.invalidParameter);
    auto radius = cast(size_t)(spatialSigma * 2.5f + 0.5f);
    foreach (y; 0 .. height) foreach (x; 0 .. width) {
        auto center = src[at(width, x, y)]; float sum=0, weightSum=0;
        foreach (dy; -(cast(long)radius) .. cast(long)(radius + 1)) foreach (dx; -(cast(long)radius) .. cast(long)(radius + 1)) {
            auto v = px(src, width, height, cast(long)x + dx, cast(long)y + dy);
            auto spatial = exp(-cast(float)(dx*dx + dy*dy) / (2*spatialSigma*spatialSigma));
            auto range = exp(-(v-center)*(v-center) / (2*rangeSigma*rangeSigma));
            auto w = spatial * range; sum += v*w; weightSum += w;
        }
        dst[at(width,x,y)] = weightSum > 0 ? sum / weightSum : center;
    }
    return done();
}

/++
 Smooth an image while following the edges of a second image, the guide.
 In each neighborhood the filter fits a straight-line relation between the guide and `src` and applies it to the guide pixel, so edges in the guide stay sharp in the result. This one-pass approximation computes local mean, variance and covariance for each output pixel. It does not perform a second neighborhood average of the linear coefficients. Both planes share the same dense shape; boundaries are replicated.

 Params:
   src = Read-only input samples in row-major order; shape must match the supplied dimensions.
   guide = Read-only guide plane with the same shape as src.
   width = Image or grid width in pixels.
   height = Image or grid height in pixels.
   radius = Half-width of the square neighborhood in pixels; the neighborhood is 2*radius+1 pixels wide.
   epsilon = Finite positive regularizer. Larger values smooth more and follow the guide less.
   dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src` or `guide`; `outputTooShort` when `dst` is shorter than `src`; `invalidParameter` when `epsilon` is not a finite number greater than zero. On failure nothing is written to the output.
+/
ImageOpResult guidedFilter(scope const(float)[] src, scope const(float)[] guide,
    size_t width, size_t height, size_t radius, float epsilon, ref float[] dst) @safe {
    if(!valid(width,height,src) || !valid(width,height,guide))return bad(ImageOpError.invalidSize); if(dst.length < src.length)return bad(ImageOpError.outputTooShort); if(!positive(epsilon))return bad(ImageOpError.invalidParameter);
    foreach (y; 0 .. height) foreach (x; 0 .. width) {
        float sumI=0,sumP=0,sumII=0,sumIP=0; size_t n;
        foreach(dy; -(cast(long)radius) .. cast(long)(radius+1)) foreach(dx; -(cast(long)radius) .. cast(long)(radius+1)) {
            auto i=px(guide,width,height,cast(long)x+dx,cast(long)y+dy); auto p=px(src,width,height,cast(long)x+dx,cast(long)y+dy);
            sumI+=i;sumP+=p;sumII+=i*i;sumIP+=i*p;++n;
        }
        auto ni=cast(float)n; auto meanI=sumI/ni; auto meanP=sumP/ni;
        auto varI=sumII/ni-meanI*meanI; auto cov=sumIP/ni-meanI*meanP; auto a=cov/(varI+epsilon); auto b=meanP-a*meanI;
        dst[at(width,x,y)]=a*guide[at(width,x,y)]+b;
    }
    return done();
}

/++
 Measure how fast brightness changes at each pixel, to the right (`gx`) and downward (`gy`), with a Sobel filter.
 The values are large along edges between light and dark areas and near zero in flat areas. Use the result to find edges, for example as input to `cannyFromGradient`. The 3x3 stencil is not normalized: on a ramp that brightens by 1 per pixel, `gx` is 8. Source edges replicate. Supply finite scalar samples in declared units.
 The source, gx and gy storage must be pairwise disjoint; overlap is not supported or detected.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  width = Image or grid width in pixels.
  height = Image or grid height in pixels.
  gx = Output: horizontal brightness change per pixel; positive where the image brightens toward the right. At least as long as `src`.
  gy = Output: vertical brightness change per pixel; positive where the image brightens toward higher row numbers (downward). At least as long as `src`.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src`; `outputTooShort` when `gx` or `gy` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult sobel(scope const(float)[] src, size_t width, size_t height, ref float[] gx, ref float[] gy) @safe {
    if(!valid(width,height,src))return bad(ImageOpError.invalidSize); if(gx.length < src.length || gy.length < src.length)return bad(ImageOpError.outputTooShort);
    immutable int[3][3] kx = [[-1,0,1],[-2,0,2],[-1,0,1]]; immutable int[3][3] ky = [[-1,-2,-1],[0,0,0],[1,2,1]];
    foreach (y; 0 .. height) foreach (x; 0 .. width) { float ax=0, ay=0; foreach (dy; -1 .. 2) foreach (dx; -1 .. 2) { auto v=px(src,width,height,cast(long)x+dx,cast(long)y+dy); ax += v*kx[dy+1][dx+1]; ay += v*ky[dy+1][dx+1]; } gx[at(width,x,y)]=ax; gy[at(width,x,y)]=ay; } return done(); }

/// Measure the unnormalized Sobel derivative of a horizontal ramp.
@safe unittest
{
    float[9] source=[0,1,2,0,1,2,0,1,2];
    float[] gx=new float[9],gy=new float[9];
    assert(source[].sobel(3,3,gx,gy).hasValue);
    assert(gx[4]==8 && gy[4]==0);
}


/++
 Measure brightness changes like `sobel`, for an 8-bit image.
 The outputs are floats, so they can feed the Canny steps (`cannyFromGradient`) directly. `gx` is positive where the image brightens toward the right and `gy` where it brightens downward.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  gx = Output: horizontal brightness change per pixel; positive where the image brightens toward the right. At least as long as `src`.
  gy = Output: vertical brightness change per pixel; positive where the image brightens toward higher row numbers (downward). At least as long as `src`.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `gx` or `gy` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult sobelUbyte(scope const(ubyte)[] src,size_t w,size_t h,ref float[] gx,ref float[] gy) @safe {
    if(w==0||h==0||src.length!=w*h)return bad(ImageOpError.invalidSize); if(gx.length<src.length||gy.length<src.length)return bad(ImageOpError.outputTooShort); immutable int[3][3] kx=[[-1,0,1],[-2,0,2],[-1,0,1]]; immutable int[3][3] ky=[[-1,-2,-1],[0,0,0],[1,2,1]];
    foreach(y;0..h)foreach(x;0..w){int ax,ay;if(x>0&&y>0&&x+1<w&&y+1<h){auto p=y*w+x;ax=cast(int)src[p-w-1]*-1+cast(int)src[p-w+1]+cast(int)src[p-1]*-2+cast(int)src[p+1]*2+cast(int)src[p+w-1]*-1+cast(int)src[p+w+1];ay=cast(int)src[p-w-1]*-1+cast(int)src[p-w]*-2+cast(int)src[p-w+1]*-1+cast(int)src[p+w-1]+cast(int)src[p+w]*2+cast(int)src[p+w+1];}else foreach(dy;-1..2)foreach(dx;-1..2){auto v=cast(int)maskPx(src,w,h,cast(long)x+dx,cast(long)y+dy);ax+=v*kx[dy+1][dx+1];ay+=v*ky[dy+1][dx+1];}auto p=y*w+x;gx[p]=cast(float)ax;gy[p]=cast(float)ay;} return done(); }

/++
 Measure brightness changes like `sobelUbyte`, using several worker threads.
 The 3x3 stencil is not normalized. The output planes must not overlap the input or each other. The call returns after all workers have finished.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  gx = Output: horizontal brightness change per pixel; positive where the image brightens toward the right. At least as long as `src`.
  gy = Output: vertical brightness change per pixel; positive where the image brightens toward higher row numbers (downward). At least as long as `src`.
  workers = Upper limit on the number of worker threads; zero lets raster-d choose.
  chunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `gx` or `gy` is shorter than `src`; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult sobelUbyteParallel(scope const(ubyte)[] src,size_t w,size_t h,ref float[] gx,ref float[] gy,size_t workers=0,size_t chunk=1) @trusted {
    if(w==0||h==0||src.length!=w*h)return bad(ImageOpError.invalidSize); if(gx.length<src.length||gy.length<src.length)return bad(ImageOpError.outputTooShort);
    return fromRows(parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w){int ax,ay;auto p=y*w+x;if(x>0&&y>0&&x+1<w&&y+1<h){ax=cast(int)src[p-w-1]*-1+cast(int)src[p-w+1]+cast(int)src[p-1]*-2+cast(int)src[p+1]*2+cast(int)src[p+w-1]*-1+cast(int)src[p+w+1];ay=cast(int)src[p-w-1]*-1+cast(int)src[p-w]*-2+cast(int)src[p-w+1]*-1+cast(int)src[p+w-1]+cast(int)src[p+w]*2+cast(int)src[p+w+1];}else foreach(dy;-1..2)foreach(dx;-1..2){auto v=cast(int)maskPx(src,w,h,cast(long)x+dx,cast(long)y+dy);ax+=v*[[-1,0,1],[-2,0,2],[-1,0,1]][dy+1][dx+1];ay+=v*[[-1,-2,-1],[0,0,0],[1,2,1]][dy+1][dx+1];}gx[p]=cast(float)ax;gy[p]=cast(float)ay;}return true;}));
}

/++
 Measure brightness changes like `sobel`, using several worker threads.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  gx = Output: horizontal brightness change per pixel; positive where the image brightens toward the right. At least as long as `src`.
  gy = Output: vertical brightness change per pixel; positive where the image brightens toward higher row numbers (downward). At least as long as `src`.
  workers = Upper limit on the number of worker threads; zero lets raster-d choose.
  chunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `gx` or `gy` is shorter than `src`; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult sobelParallel(scope const(float)[] src,size_t w,size_t h,ref float[] gx,ref float[] gy,size_t workers=0,size_t chunk=1) @trusted {
    if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(gx.length<src.length||gy.length<src.length)return bad(ImageOpError.outputTooShort);immutable int[3][3] kx=[[-1,0,1],[-2,0,2],[-1,0,1]];immutable int[3][3] ky=[[-1,-2,-1],[0,0,0],[1,2,1]];return fromRows(parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w){float ax=0,ay=0;foreach(dy;-1..2)foreach(dx;-1..2){auto v=px(src,w,h,cast(long)x+dx,cast(long)y+dy);ax+=v*kx[dy+1][dx+1];ay+=v*ky[dy+1][dx+1];}auto p=y*w+x;gx[p]=ax;gy[p]=ay;}return true;}));
}

/++
 Measure how much each pixel differs from the average of its four neighbors (left, right, above, below).
 The result is the sum of the four neighbors minus four times the pixel. It is positive where a pixel is darker than its surroundings, negative where it is brighter, and zero in flat areas and on even slopes. Use it to find edges and small bright or dark spots. Boundary pixels are replicated.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  width = Image or grid width in pixels.
  height = Image or grid height in pixels.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult laplacian(scope const(float)[] src, size_t width, size_t height, ref float[] dst) @safe { if(!valid(width,height,src))return bad(ImageOpError.invalidSize); if(dst.length<src.length)return bad(ImageOpError.outputTooShort); foreach(y;0..height)foreach(x;0..width) dst[at(width,x,y)]=px(src,width,height,x,y-1)+px(src,width,height,x-1,y)+px(src,width,height,x+1,y)+px(src,width,height,x,y+1)-4*px(src,width,height,x,y); return done(); }
/// Compatibility spelling retained for direct module users.
alias laplace = laplacian;
/++
 Keep the detail between two sizes: blur the image twice and subtract.
 The image is blurred with `sigma1` and with `sigma2`, and the second result is subtracted from the first. Use it to find blobs and edges of a chosen size; flat areas give zero. Supply finite positive scales and a nonempty dense image. This convenience form checks both scales and the sizes before it allocates its two temporary images.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  width = Image or grid width in pixels.
  height = Image or grid height in pixels.
  sigma1 = Finite positive first Gaussian standard deviation in pixels.
  sigma2 = Finite positive second Gaussian standard deviation in pixels.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `width` or `height` is zero, or `width * height` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`; `invalidParameter` when `sigma1` or `sigma2` is not a finite number greater than zero. On failure nothing is written to the output.
+/
ImageOpResult differenceOfGaussians(scope const(float)[] src,size_t width,size_t height,float sigma1,float sigma2,ref float[] dst) @safe { if(!valid(width,height,src))return bad(ImageOpError.invalidSize); if(dst.length<src.length)return bad(ImageOpError.outputTooShort); if(!positive(sigma1)||!positive(sigma2))return bad(ImageOpError.invalidParameter); auto a=new float[](src.length);auto b=new float[](src.length);auto first=gaussianBlur(src,width,height,sigma1,a);if(first.hasError)return first;auto second=gaussianBlur(src,width,height,sigma2,b);if(second.hasError)return second;foreach(i;0..src.length)dst[i]=a[i]-b[i];return done(); }

/++
 Measure how steeply brightness changes at each pixel and in which direction.
 `magnitude` is the steepness, in input units per pixel. `direction` is the angle, in radians, in which brightness rises fastest, measured from the positive x axis toward increasing y (downward). The gradient comes from `sobel`, so the magnitude uses the same unnormalized scale. This is the first step of Canny edge detection.
 The magnitude and direction output storage must be disjoint; overlap is not
 supported or detected. The source may overlap either output because both
 derivative planes are computed before any output write.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  magnitude = Row-major gradient magnitude plane in input units per pixel.
  direction = Output: gradient angle per pixel in radians, from -pi (excluded) to pi (included), measured from the positive x axis toward increasing y.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `magnitude` or `direction` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult gradientMagnitude(scope const(float)[] src,size_t w,size_t h,ref float[] magnitude,ref float[] direction) @safe { if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(magnitude.length<src.length||direction.length<src.length)return bad(ImageOpError.outputTooShort);auto gx=new float[](src.length);auto gy=new float[](src.length);auto gradient=sobel(src,w,h,gx,gy);if(gradient.hasError)return gradient;foreach(i;0..src.length){magnitude[i]=sqrt(gx[i]*gx[i]+gy[i]*gy[i]);direction[i]=atan2(gy[i],gx[i]);} return done(); }

/++
 Compute the brightness gradient at every pixel, the first of the two Canny steps.
 The outputs are the horizontal and vertical Sobel components `gx` and `gy` and their magnitude. The work can be split by row or tile when each piece has a one-pixel halo, a border of one extra pixel around it.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  gx = Output: horizontal brightness change per pixel; positive where the image brightens toward the right. At least as long as `src`.
  gy = Output: vertical brightness change per pixel; positive where the image brightens toward higher row numbers (downward). At least as long as `src`.
  magnitude = Row-major gradient magnitude plane in input units per pixel.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `gx` or `gy` or `magnitude` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult cannyGradient(scope const(float)[] src, size_t w, size_t h,
    ref float[] gx, ref float[] gy, ref float[] magnitude) @safe {
    if (!valid(w,h,src)) return bad(ImageOpError.invalidSize);
    if (gx.length < src.length || gy.length < src.length || magnitude.length < src.length) return bad(ImageOpError.outputTooShort);
    auto gradient = sobel(src,w,h,gx,gy); if (gradient.hasError) return gradient;
    foreach(i;0..src.length) magnitude[i]=sqrt(gx[i]*gx[i]+gy[i]*gy[i]);
    return done();
}

/++
 Compute the gradients like `cannyGradient`, using several worker threads that write disjoint rows.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  gx = Output: horizontal brightness change per pixel; positive where the image brightens toward the right. At least as long as `src`.
  gy = Output: vertical brightness change per pixel; positive where the image brightens toward higher row numbers (downward). At least as long as `src`.
  magnitude = Row-major gradient magnitude plane in input units per pixel.
  workerLimit = Upper limit on the number of worker threads; zero lets raster-d choose.
  minimumChunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `gx` or `gy` or `magnitude` is shorter than `src`; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult cannyGradientParallel(scope const(float)[] src, size_t w, size_t h,
    ref float[] gx, ref float[] gy, ref float[] magnitude,
    size_t workerLimit = 0, size_t minimumChunk = 1) @trusted {
    if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(gx.length < src.length || gy.length < src.length || magnitude.length < src.length)return bad(ImageOpError.outputTooShort);
    immutable int[3][3] kx = [[-1,0,1],[-2,0,2],[-1,0,1]];
    immutable int[3][3] ky = [[-1,-2,-1],[0,0,0],[1,2,1]];
    return fromRows(parallelRows(h, workerLimit, minimumChunk, (size_t first, size_t last) @safe nothrow {
        foreach (y; first .. last) foreach (x; 0 .. w) {
            float ax=0, ay=0; foreach (dy; -1 .. 2) foreach (dx; -1 .. 2) {
                auto v=px(src,w,h,cast(long)x+dx,cast(long)y+dy); ax += v*kx[dy+1][dx+1]; ay += v*ky[dy+1][dx+1];
            }
            auto p=y*w+x; gx[p]=ax; gy[p]=ay; magnitude[p]=sqrt(ax*ax+ay*ay);
        }
        return true;
    }));
}

/++
 Finish Canny edge detection from precomputed gradients: thin the edges, keep the strong ones and keep the weak ones that touch them.
 First, only the strongest pixel across each edge survives (non-maximum suppression, comparing with two neighbors in four direction sectors, with ties kept). Then every thinned pixel at or above `high` becomes an edge, and so does any weaker pixel at or above `low` that connects to one through eight-connected neighbors (hysteresis). The outermost sample ring is suppressed. Connectivity is global; a fixed halo is not enough.

 Params:
  gx = Horizontal gradient component, for example from `cannyGradient`.
  gy = Vertical gradient component, for example from `cannyGradient`.
  magnitude = Gradient magnitude per pixel, for example from `cannyGradient`.
  w = Image width in pixels.
  h = Image height in pixels.
  low = Weak-edge threshold: a thinned pixel at or above it counts as an edge only when it connects to a strong edge. Nonnegative, no greater than `high`.
  high = Strong-edge threshold: a thinned pixel at or above it is always an edge. At least `low`.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `magnitude`; `outputTooShort` when `gx` or `gy` or `edges` is shorter than `magnitude`; `invalidParameter` when `low` or `high` is negative or not finite, or `high` is below `low`. On failure nothing is written to the output.
+/
ImageOpResult cannyFromGradient(scope const(float)[] gx, scope const(float)[] gy,
    scope const(float)[] magnitude, size_t w, size_t h, float low, float high,
    ref ubyte[] edges) @safe {
    if(!valid(w,h,magnitude))return bad(ImageOpError.invalidSize); if(gx.length < magnitude.length || gy.length < magnitude.length || edges.length < magnitude.length)return bad(ImageOpError.outputTooShort); if(!nonNegative(low)||!nonNegative(high)||high<low)return bad(ImageOpError.invalidParameter);
    auto state=new ubyte[](magnitude.length); foreach(y;1..(h>1?h-1:1)) foreach(x;1..(w>1?w-1:1)){auto p=at(w,x,y),ax=abs(gx[p]),ay=abs(gy[p]);float a,b;if(ax>=ay*2.4142f){a=magnitude[at(w,x-1,y)];b=magnitude[at(w,x+1,y)];}else if(ay>=ax*2.4142f){a=magnitude[at(w,x,y-1)];b=magnitude[at(w,x,y+1)];}else if(gx[p]*gy[p]>=0){a=magnitude[at(w,x-1,y-1)];b=magnitude[at(w,x+1,y+1)];}else{a=magnitude[at(w,x+1,y-1)];b=magnitude[at(w,x-1,y+1)];}if(magnitude[p]>=a&&magnitude[p]>=b)state[p]=magnitude[p]>=high?2:(magnitude[p]>=low?1:0);} edges[]=0;auto q=new size_t[](magnitude.length);size_t head,tail;foreach(i;0..state.length)if(state[i]==2){edges[i]=1;q[tail++]=i;}while(head<tail){auto p=q[head++],x=p%w,y=p/w;foreach(dy;-1..2)foreach(dx;-1..2){auto nx=cast(long)x+dx,ny=cast(long)y+dy;if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h){auto n=at(w,cast(size_t)nx,cast(size_t)ny);if(edges[n]==0&&state[n]>=1){edges[n]=1;q[tail++]=n;}}}} return done(); }

/++
 Find the edges in an image: places where brightness changes sharply, such as the boundary of a field or the side of a road.
 The result is a byte mask with one on edge pixels, thinned to about one pixel in width, and zero elsewhere. Pixels with a gradient of at least `high` are surely edges. Weaker pixels, at least `low`, count only when they connect to a sure edge. This is Canny edge detection: Sobel gradients, thinning (non-maximum suppression) and hysteresis thresholding.

 Finite scalar input is required. No Gaussian smoothing is applied; blur a noisy image first, for example with `gaussianBlur`. Thresholds use the unnormalized Sobel magnitude in source units. The outer sample ring is suppressed. Hysteresis is eight-connected across the complete supplied domain. Independent tiles require a separate global connectivity pass, not a fixed halo alone.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  low = Weak-edge threshold: a thinned pixel at or above it counts as an edge only when it connects to a strong edge. Nonnegative, no greater than `high`.
  high = Strong-edge threshold: a thinned pixel at or above it is always an edge. At least `low`.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `edges` is shorter than `src`; `invalidParameter` when `low` or `high` is negative or not finite, or `high` is below `low`. On failure nothing is written to the output.
+/
ImageOpResult canny(scope const(float)[] src,size_t w,size_t h,float low,float high,ref ubyte[] edges) @safe { if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(edges.length<src.length)return bad(ImageOpError.outputTooShort); if(!nonNegative(low)||!nonNegative(high)||high<low)return bad(ImageOpError.invalidParameter);auto gx=new float[](src.length);auto gy=new float[](src.length);auto gradient=sobel(src,w,h,gx,gy);if(gradient.hasError)return gradient;auto m=new float[](src.length);foreach(i;0..src.length)m[i]=sqrt(gx[i]*gx[i]+gy[i]*gy[i]);auto thin=new float[](src.length);foreach(y;1..(h>1?h-1:1))foreach(x;1..(w>1?w-1:1)){auto p=at(w,x,y), ax=abs(gx[p]), ay=abs(gy[p]);float a,b;if(ax>=ay*2.4142f){a=m[at(w,x-1,y)];b=m[at(w,x+1,y)];}else if(ay>=ax*2.4142f){a=m[at(w,x,y-1)];b=m[at(w,x,y+1)];}else if((gx[p]*gy[p])>=0){a=m[at(w,x-1,y-1)];b=m[at(w,x+1,y+1)];}else{a=m[at(w,x+1,y-1)];b=m[at(w,x-1,y+1)];}if(m[p]>=a&&m[p]>=b)thin[p]=m[p];}edges[]=0;auto q=new size_t[](src.length);size_t head,tail;foreach(i;0..thin.length)if(thin[i]>=high){edges[i]=1;q[tail++]=i;}while(head<tail){auto p=q[head++];auto x=p%w;auto y=p/w;foreach(dy;-1..2)foreach(dx;-1..2){auto nx=cast(long)x+dx,ny=cast(long)y+dy;if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h){auto n=at(w,cast(size_t)nx,cast(size_t)ny);if(edges[n]==0&&thin[n]>=low){edges[n]=1;q[tail++]=n;}}}} return done(); }

/++
 Mark edges quickly, for an interactive preview.
 A pixel is marked when its gradient is at least `threshold` and is a local maximum across the edge. Unlike `canny`, weak edges are not connected to strong ones (no hysteresis); use `canny` for a final edge map. The gradients are computed in parallel.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  threshold = Nonnegative gradient magnitude from which a pixel counts as an edge.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.
  workers = Upper limit on the number of worker threads; zero lets raster-d choose.
  chunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `edges` is shorter than `src`; `invalidParameter` when `threshold` is negative or not finite; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult cannyPreview(scope const(float)[] src,size_t w,size_t h,float threshold,ref ubyte[] edges,size_t workers=0,size_t chunk=1) @trusted { if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(edges.length<src.length)return bad(ImageOpError.outputTooShort); if(!nonNegative(threshold))return bad(ImageOpError.invalidParameter);auto gx=new float[](src.length),gy=new float[](src.length),m=new float[](src.length);auto s=cannyGradientParallel(src,w,h,gx,gy,m,workers,chunk);if(s.hasError)return s;edges[]=0;return fromRows(parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w)if(x>0&&y>0&&x+1<w&&y+1<h){auto p=y*w+x,ax=abs(gx[p]),ay=abs(gy[p]);float a,b;if(ax>=ay*2.4142f){a=m[p-1];b=m[p+1];}else if(ay>=ax*2.4142f){a=m[p-w];b=m[p+w];}else if(gx[p]*gy[p]>=0){a=m[p-w-1];b=m[p+w+1];}else{a=m[p-w+1];b=m[p+w-1];}if(m[p]>=threshold&&m[p]>=a&&m[p]>=b)edges[p]=1;}return true;})); }

/++
 Mark edges for a preview like `cannyPreview`, from an 8-bit image without first converting it to float.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  threshold = Nonnegative gradient magnitude from which a pixel counts as an edge.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.
  workers = Upper limit on the number of worker threads; zero lets raster-d choose.
  chunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `edges` is shorter than `src`; `invalidParameter` when `threshold` is negative or not finite; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult cannyPreviewUbyte(scope const(ubyte)[] src,size_t w,size_t h,float threshold,ref ubyte[] edges,size_t workers=0,size_t chunk=1) @trusted { if(w==0||h==0||src.length!=w*h)return bad(ImageOpError.invalidSize); if(edges.length<src.length)return bad(ImageOpError.outputTooShort); if(!nonNegative(threshold))return bad(ImageOpError.invalidParameter);auto gx=new float[](src.length),gy=new float[](src.length);auto gradient=sobelUbyte(src,w,h,gx,gy);if(gradient.hasError)return gradient;auto threshold2=threshold*threshold;edges[]=0;return fromRows(parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w)if(x>0&&y>0&&x+1<w&&y+1<h){auto p=y*w+x,ax=abs(gx[p]),ay=abs(gy[p]),m=gx[p]*gx[p]+gy[p]*gy[p];float a,b;if(ax>=ay*2.4142f){auto q=p-1,r=p+1;a=gx[q]*gx[q]+gy[q]*gy[q];b=gx[r]*gx[r]+gy[r]*gy[r];}else if(ay>=ax*2.4142f){auto q=p-w,r=p+w;a=gx[q]*gx[q]+gy[q]*gy[q];b=gx[r]*gx[r]+gy[r]*gy[r];}else if(gx[p]*gy[p]>=0){auto q=p-w-1,r=p+w+1;a=gx[q]*gx[q]+gy[q]*gy[q];b=gx[r]*gx[r]+gy[r]*gy[r];}else{auto q=p-w+1,r=p+w-1;a=gx[q]*gx[q]+gy[q]*gy[q];b=gx[r]*gx[r]+gy[r]*gy[r];}if(m>=threshold2&&m>=a&&m>=b)edges[p]=1;}return true;})); }

/++
 Select the region around a starting pixel whose values are close to the starting value.
 Starting at (`seedX`, `seedY`), the fill spreads to the four neighbors (left, right, above, below) as long as a pixel differs from the seed value by at most `tolerance`. On a valid request the destination is cleared first, then the selected pixels are set to one.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  seedX = Seed column in the source grid.
  seedY = Seed row in the source grid.
  tolerance = Nonnegative absolute difference from the seed in source scalar units.
  mask = Output byte mask of the image size: one for pixels in the region, zero elsewhere.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `mask` is shorter than `src`; `invalidParameter` when the seed lies outside the image, or `tolerance` is negative or not finite. On failure nothing is written to the output.
+/
ImageOpResult floodFill(scope const(float)[] src,size_t w,size_t h,size_t seedX,size_t seedY,float tolerance,ref ubyte[] mask) @safe { if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(mask.length<src.length)return bad(ImageOpError.outputTooShort); if(seedX>=w||seedY>=h||!nonNegative(tolerance))return bad(ImageOpError.invalidParameter);mask[]=0;auto q=new size_t[](src.length);size_t head,tail;q[tail++]=at(w,seedX,seedY);mask[q[0]]=1;auto seed=src[q[0]];while(head<tail){auto p=q[head++];auto x=p%w;auto y=p/w;foreach(k;0..4){long nx=cast(long)x,ny=cast(long)y;final switch(k){case 0:nx--;break;case 1:nx++;break;case 2:ny--;break;case 3:ny++;break;}if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h){auto n=at(w,cast(size_t)nx,cast(size_t)ny);if(mask[n]==0&&abs(src[n]-seed)<=tolerance){mask[n]=1;q[tail++]=n;}}}} return done(); }

/// Fill only the four-connected values within the seed tolerance.
@safe unittest
{
    float[4] source=[0,0,9,9];
    ubyte[] included=new ubyte[4];
    assert(source[].floodFill(2,2,0,0,0.1f,included).hasValue);
    assert(included==[1,1,0,0]);
}


/++
 Split an image into regions the way water basins divide a landscape, treating brightness as height.
 Every pixel with no lower neighbor starts a region. The regions then grow outward over their neighbors. A pixel that two different regions reach stays at label zero, so zero also marks unresolved boundaries. Because every such pixel starts its own region, flat areas produce many small regions. Use the result as an approximate partition. The implementation repeatedly scans the grid rather than using a priority queue.

 Params:
   src = Read-only input samples in row-major order; shape must match the supplied dimensions.
   w = Image width in pixels.
   h = Image height in pixels.
   labels = Output: region label per pixel, 1 and up for regions and 0 for unresolved boundaries.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `labels` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult watershed(scope const(float)[] src, size_t w, size_t h, ref uint[] labels) @safe {
    if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(labels.length < src.length)return bad(ImageOpError.outputTooShort); labels[] = 0; uint next;
    foreach (i; 0 .. src.length) { bool minimum=true; auto x=i%w; auto y=i/w; foreach(dy;-1..2)foreach(dx;-1..2)if(dx!=0||dy!=0){auto nx=cast(long)x+dx,ny=cast(long)y+dy;if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h&&src[at(w,cast(size_t)nx,cast(size_t)ny)]<src[i])minimum=false;} if(minimum)labels[i]=++next; }
    foreach (pass; 0 .. w+h) foreach (y;0..h) foreach(x;0..w) if(labels[at(w,x,y)]==0){uint found;foreach(dy;-1..2)foreach(dx;-1..2){auto nx=cast(long)x+dx,ny=cast(long)y+dy;if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h){auto q=labels[at(w,cast(size_t)nx,cast(size_t)ny)];if(q!=0){if(found!=0&&found!=q)found=uint.max;else found=q;}}}if(found!=uint.max)labels[at(w,x,y)]=found;} return done(); }

/++
 Finish Canny edge detection like `cannyFromGradient`, through the entry point meant for tile-based code.
 The result is the same as that of `cannyFromGradient`. The function exists so that a tiled executor can replace the way weak edges are connected to strong ones without changing the gradient or thinning steps.

 Params:
  gx = Horizontal gradient component, for example from `cannyGradient`.
  gy = Vertical gradient component, for example from `cannyGradient`.
  magnitude = Gradient magnitude per pixel, for example from `cannyGradient`.
  w = Image width in pixels.
  h = Image height in pixels.
  low = Weak-edge threshold: a thinned pixel at or above it counts as an edge only when it connects to a strong edge. Nonnegative, no greater than `high`.
  high = Strong-edge threshold: a thinned pixel at or above it is always an edge. At least `low`.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `magnitude`; `outputTooShort` when `gx` or `gy` or `edges` is shorter than `magnitude`; `invalidParameter` when `low` or `high` is negative or not finite, or `high` is below `low`. On failure nothing is written to the output.
+/
ImageOpResult cannyFromGradientFrontier(scope const(float)[] gx, scope const(float)[] gy,
    scope const(float)[] magnitude, size_t w, size_t h, float low, float high,
    ref ubyte[] edges) @safe {
    if(!valid(w,h,magnitude))return bad(ImageOpError.invalidSize); if(gx.length < magnitude.length || gy.length < magnitude.length || edges.length < magnitude.length)return bad(ImageOpError.outputTooShort); if(!nonNegative(low)||!nonNegative(high)||high<low)return bad(ImageOpError.invalidParameter);
    auto state=new ubyte[](magnitude.length); foreach(y;1..(h>1?h-1:1)) foreach(x;1..(w>1?w-1:1)){auto p=at(w,x,y),ax=abs(gx[p]),ay=abs(gy[p]);float a,b;if(ax>=ay*2.4142f){a=magnitude[at(w,x-1,y)];b=magnitude[at(w,x+1,y)];}else if(ay>=ax*2.4142f){a=magnitude[at(w,x,y-1)];b=magnitude[at(w,x,y+1)];}else if(gx[p]*gy[p]>=0){a=magnitude[at(w,x-1,y-1)];b=magnitude[at(w,x+1,y+1)];}else{a=magnitude[at(w,x+1,y-1)];b=magnitude[at(w,x-1,y+1)];}if(magnitude[p]>=a&&magnitude[p]>=b)state[p]=magnitude[p]>=high?2:(magnitude[p]>=low?1:0);}
    return cannyFrontierFromState(state,w,h,edges);
}

/++
 Connect weak edge pixels to strong ones, the last step of Canny edge detection.
 `state` marks every pixel as background (0), weak candidate (1) or strong seed (2). Every strong seed becomes an edge, and so does every weak candidate that connects to a seed through eight-connected weak candidates. The function spreads outward from the seeds in waves. Tile-based code uses it for the connectivity step; the thinning (non-maximum suppression) is produced separately.
 Two size_t arrays of domain size bound wavefront storage (16 bytes/sample on x86-64, excluding caller state/edges and allocator overhead). Buffers are allocated once per call and reused across waves; no successor is dropped.

 Params:
  state = Dense Canny state: zero background, one weak candidate, two strong seed.
  w = Image width in pixels.
  h = Image height in pixels.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `state`; `outputTooShort` when `edges` is shorter than `state`. On failure nothing is written to the output.
+/
ImageOpResult cannyFrontierFromState(scope const(ubyte)[] state, size_t w, size_t h,
    ref ubyte[] edges) @safe {
    if(state.length != w*h || w == 0 || h == 0)return bad(ImageOpError.invalidSize); if(edges.length < state.length)return bad(ImageOpError.outputTooShort);
    edges[] = 0;
    auto frontier = new size_t[](state.length);
    auto next = new size_t[](state.length);
    size_t count;
    foreach (i; 0 .. state.length) if (state[i] == 2) { edges[i]=1; frontier[count++]=i; }
    while (count != 0) {
        size_t nextCount;
        foreach (j; 0 .. count) { auto p=frontier[j]; auto x=p%w; auto y=p/w;
            foreach (dy; -1 .. 2) foreach (dx; -1 .. 2) { auto nx=cast(long)x+dx, ny=cast(long)y+dy;
                if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h){auto n=at(w,cast(size_t)nx,cast(size_t)ny);if(edges[n]==0&&state[n]==1){edges[n]=1;next[nextCount++]=n;}}
            }
        }
        // Every pixel is marked before enqueue and enters at most once.
        // Either full-domain buffer can hold the complete next wave.
        import std.algorithm.mutation : swap;
        swap(frontier,next);count=nextCount;
    }
    return done();
}

@safe unittest
{
    import std.math : isFinite;
    float[] input=[0,1,2,0,1,2,0,1,2];
    auto gx=new float[9],gy=new float[9];
    assert(sobel(input,3,3,gx,gy).hasValue);
    assert(gx[4]==8 && gy[4]==0);
    auto result=new float[9];assert(gaussianBlur(input,3,3,1,result).hasValue);
    foreach(value;result)assert(isFinite(value));
    float[] shortOutput=[123];assert(gaussianBlur(input,3,3,1,shortOutput).error()==ImageOpError.outputTooShort);
    assert(shortOutput[0]==123);
    input[]=0;input[4]=1;assert(bilateralFilter(input,3,3,1,1,result).hasValue);
    double spatialSum=0;
    foreach(x;-3..4)spatialSum+=exp(-.5*x*x);
    const expected=1/(1+exp(-.5)*(spatialSum*spatialSum-1));
    assert(abs(result[4]-expected)<3e-7 && result[0]>0);
    input[]=7;assert(bilateralFilter(input,3,3,1,2,result).hasValue);
    foreach(value;result)assert(abs(value-7)<2e-6f);
    assert(guidedFilter(input,input,3,3,1,.01f,result).hasValue);
    foreach(value;result)assert(abs(value-7)<2e-6f);
    ubyte[25] state;state[12]=2;
    foreach(dy;-1..2)foreach(dx;-1..2)if(dx || dy)foreach(distance;1..3)
        state[(2+dy*distance)*5+2+dx*distance]=1;
    auto edges=new ubyte[25];assert(cannyFrontierFromState(state[],5,5,edges).hasValue);
    size_t reached;foreach(value;edges)reached+=value;
    assert(reached==17);
}

/++
 Find edges like `canny`, using several worker threads for the gradient and thinning steps.
 The final step, which connects weak edges to strong ones, runs on one thread and gives the same result on every run.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  low = Weak-edge threshold: a thinned pixel at or above it counts as an edge only when it connects to a strong edge. Nonnegative, no greater than `high`.
  high = Strong-edge threshold: a thinned pixel at or above it is always an edge. At least `low`.
  edges = Output byte mask of the image size: one on an edge, zero elsewhere.
  workers = Upper limit on the number of worker threads; zero lets raster-d choose.
  chunk = Minimum row chunk per worker, at least one.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `edges` is shorter than `src`; `invalidParameter` when `low` or `high` is negative or not finite, or `high` is below `low`; `executionFailed` when a worker thread could not run or finish; the output may then be partly written.
+/
ImageOpResult cannyParallel(scope const(float)[] src,size_t w,size_t h,float low,float high,ref ubyte[] edges,size_t workers=0,size_t chunk=1) @trusted {
    if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(edges.length<src.length)return bad(ImageOpError.outputTooShort); if(!nonNegative(low)||!nonNegative(high)||high<low)return bad(ImageOpError.invalidParameter);
    auto gx=new float[](src.length),gy=new float[](src.length),m=new float[](src.length);auto gradient=cannyGradientParallel(src,w,h,gx,gy,m,workers,chunk);if(gradient.hasError)return gradient;auto state=new ubyte[](src.length);
    auto nms=parallelRows(h,workers,chunk,(size_t first,size_t last)@safe nothrow{foreach(y;first..last)foreach(x;0..w)if(x>0&&y>0&&x+1<w&&y+1<h){auto p=y*w+x,ax=abs(gx[p]),ay=abs(gy[p]);float a,b;if(ax>=ay*2.4142f){a=m[p-1];b=m[p+1];}else if(ay>=ax*2.4142f){a=m[p-w];b=m[p+w];}else if(gx[p]*gy[p]>=0){a=m[p-w-1];b=m[p+w+1];}else{a=m[p-w+1];b=m[p+w-1];}if(m[p]>=a&&m[p]>=b)state[p]=m[p]>=high?2:(m[p]>=low?1:0);}return true;});if(nms!=ParallelRowsResult.completed)return fromRows(nms);return cannyFrontierFromState(state,w,h,edges);
}

/++
 Divide an image into small, compact patches of similar value, called superpixels.
 Seed points sit on a regular grid, `spacing` pixels apart. Each pixel joins the seed that is nearest in value and position, and the seeds then move to the center of their patches; this repeats four times. Labels start at 1.

 This is a scalar baseline of SLIC (simple linear iterative clustering). It makes four exhaustive assignment/centroid passes, with squared scalar contrast plus squared pixel distance/spacing² and first-seed ties. Caller normalization determines the contrast weight. It does not implement color SLIC, connectivity enforcement or stable IDs across independently cropped regions. Work is O(4*N*ceil(w/s)*ceil(h/s)).

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  spacing = Distance between seed points in pixels, positive; patches are about this wide.
  labels = Output: patch label per pixel, starting at 1.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `labels` is shorter than `src`; `invalidParameter` when `spacing` is zero. On failure nothing is written to the output.
+/
ImageOpResult slic(scope const(float)[] src,size_t w,size_t h,size_t spacing,ref uint[] labels) @safe
{
    if(!valid(w,h,src))return bad(ImageOpError.invalidSize); if(labels.length<src.length)return bad(ImageOpError.outputTooShort); if(spacing==0)return bad(ImageOpError.invalidParameter);
    const nx=(w+spacing-1)/spacing,ny=(h+spacing-1)/spacing,n=nx*ny;
    auto cx=new float[n],cy=new float[n],cc=new float[n];
    foreach(j;0..ny)foreach(i;0..nx) {
        const k=j*nx+i;
        cx[k]=cast(float)((i*spacing+spacing/2<w)?i*spacing+spacing/2:w-1);
        cy[k]=cast(float)((j*spacing+spacing/2<h)?j*spacing+spacing/2:h-1);
        cc[k]=src[at(w,cast(size_t)cx[k],cast(size_t)cy[k])];
    }
    auto distance=new float[src.length];
    foreach(iteration;0..4) {
        distance[]=float.max;
        foreach(k;0..n)foreach(y;0..h)foreach(x;0..w) {
            const dx=cast(float)x-cx[k],dy=cast(float)y-cy[k];
            const dc=src[at(w,x,y)]-cc[k];
            const cost=dc*dc+(dx*dx+dy*dy)/(spacing*spacing);
            const p=at(w,x,y);
            if(cost<distance[p]) {distance[p]=cost;labels[p]=cast(uint)(k+1);}
        }
        auto sx=new float[n],sy=new float[n],sc=new float[n];
        // D float.init is NaN. These are sums, not unavailable samples.
        sx[]=0;sy[]=0;sc[]=0;
        auto counts=new uint[n];
        foreach(p;0..src.length) {
            const k=labels[p]-1;
            sx[k]+=cast(float)(p%w);sy[k]+=cast(float)(p/w);sc[k]+=src[p];++counts[k];
        }
        foreach(k;0..n)if(counts[k]!=0) {
            cx[k]=sx[k]/counts[k];cy[k]=sy[k]/counts[k];cc[k]=sc[k]/counts[k];
        }
    }
    return done();
}

/// Zero centroid sums replace NaN sums, allowing the assignment to evolve.
@safe unittest
{
    float[] input=[0,0,.7f,1,1, 0,.2f,.8f,1,1, 0,.3f,.9f,1,1, 0,.3f,.9f,1,1];
    auto labels=new uint[input.length];assert(input.slic(5,4,2,labels).hasValue);
    // Independent four-pass scalar-grid reference: centers must move after
    // the first assignment. The old NaN sums froze that first label map.
    assert(labels==[1,1,2,2,3, 1,1,2,2,3, 4,4,5,5,3, 4,4,5,5,6]);
}

/++
 Make bright areas larger: each output byte is the maximum of the bytes in the square of side 2*`radius`+1 around its pixel.
 Small dark gaps and holes inside bright areas fill in. It works on grayscale bytes as well as binary masks. Boundary samples are replicated. A radius of zero copies the input. Source and destination must be disjoint.

 Params:
   src = Read-only input samples in row-major order; shape must match the supplied dimensions.
   w = Image width in pixels.
   h = Image height in pixels.
   radius = Half-width of the square in pixels; the square is 2*radius+1 pixels wide.
   dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult dilate(scope const(ubyte)[] src,size_t w,size_t h,size_t radius,ref ubyte[] dst) @safe { return morph(src,w,h,radius,true,dst); }
/++
 Make bright areas smaller: each output byte is the minimum of the bytes in the square of side 2*`radius`+1 around its pixel.
 Small bright specks disappear and dark areas grow. Boundary samples are replicated. Supply disjoint source and destination buffers.

 Params:
  src = Read-only input samples in row-major order; shape must match the supplied dimensions.
  w = Image width in pixels.
  h = Image height in pixels.
  radius = Half-width of the square in pixels; the square is 2*radius+1 pixels wide.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `src`; `outputTooShort` when `dst` is shorter than `src`. On failure nothing is written to the output.
+/
ImageOpResult erode(scope const(ubyte)[] src,size_t w,size_t h,size_t radius,ref ubyte[] dst) @safe { return morph(src,w,h,radius,false,dst); }
private ubyte maskPx(scope const(ubyte)[] s,size_t w,size_t h,long x,long y) @safe pure nothrow @nogc { if(x<0)x=0;else if(x>=cast(long)w)x=cast(long)w-1;if(y<0)y=0;else if(y>=cast(long)h)y=cast(long)h-1;return s[at(w,cast(size_t)x,cast(size_t)y)]; }
private ImageOpResult morph(scope const(ubyte)[] s,size_t w,size_t h,size_t r,bool maxOp,ref ubyte[] d) @safe { if(w==0||h==0||s.length!=w*h)return bad(ImageOpError.invalidSize); if(d.length<s.length)return bad(ImageOpError.outputTooShort);foreach(y;0..h)foreach(x;0..w){ubyte v=maxOp?0:255;foreach(dy;-(cast(long)r)..cast(long)(r+1))foreach(dx;-(cast(long)r)..cast(long)(r+1)){auto z=maskPx(s,w,h,cast(long)x+dx,cast(long)y+dy);if(maxOp&&z>v)v=z;if(!maxOp&&z<v)v=z;}d[at(w,x,y)]=v;} return done(); }
/++
 Remove small bright specks and thin bright lines while keeping larger bright shapes at about their original size.
 It erodes the image and then dilates it with the same square. Allocates a temporary byte plane. Supply valid nonempty dimensions and a destination of at least the source length.

 Params:
  s = Read-only dense row-major byte samples.
  w = Image width in pixels.
  h = Image height in pixels.
  r = Half-width of the square in pixels; the square is 2*r+1 pixels wide.
  d = Preallocated byte destination with at least w*h entries.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `s`; `outputTooShort` when `d` is shorter than `s`. On failure nothing is written to the output.
+/
ImageOpResult opening(scope const(ubyte)[] s,size_t w,size_t h,size_t r,ref ubyte[] d) @safe {auto t=new ubyte[](s.length);auto first=erode(s,w,h,r,t);if(first.hasError)return first;return dilate(t,w,h,r,d);}

/// Remove a small bright island with square morphology.
@safe unittest
{
    ubyte[9] source; source[4]=255;
    ubyte[] result=new ubyte[9];
    assert(source[].opening(3,3,1,result).hasValue);
    assert(result[4]==0);
}

/++
 Fill small dark holes and gaps inside bright areas while keeping the outline of larger shapes.
 It dilates the image and then erodes it with the same square. Allocates a temporary byte plane. Supply valid nonempty dimensions and a destination of at least the source length.

 Params:
  s = Read-only dense row-major byte samples.
  w = Image width in pixels.
  h = Image height in pixels.
  r = Half-width of the square in pixels; the square is 2*r+1 pixels wide.
  d = Preallocated byte destination with at least w*h entries.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `s`; `outputTooShort` when `d` is shorter than `s`. On failure nothing is written to the output.
+/
ImageOpResult closing(scope const(ubyte)[] s,size_t w,size_t h,size_t r,ref ubyte[] d) @safe {auto t=new ubyte[](s.length);auto first=dilate(s,w,h,r,t);if(first.hasError)return first;return erode(t,w,h,r,d);}
/// Compatibility spellings retained for direct module users.
alias open = opening;
/++
 Compatibility spelling of closing; shares its square-element, storage and failure contract.
+/
alias close = closing;

/++
 Give each group of touching nonzero pixels in a mask its own number.
 Two pixels touch when they are neighbors to the left, right, above or below (four-connected). The first group gets label 1, the next 2, and so on; background pixels get 0. The function returns the number of groups.

 Params:
  mask = Byte mask of length `w * h`; nonzero pixels belong to a group.
  w = Image width in pixels.
  h = Image height in pixels.
  labels = Output: label per pixel, 0 for background and 1 and up for groups. At least as long as `mask`.

 Returns:
 The number of groups, or an `ImageOpError`: `invalidSize` when `w` or `h` is zero, or `w * h` does not match the length of `mask`; `outputTooShort` when `labels` is shorter than `mask`. Zero is a valid answer: the mask has no nonzero pixel. On failure `labels` is unchanged.
+/
ImageOpValue!size_t tryConnectedComponents(scope const(ubyte)[] mask,size_t w,size_t h,ref uint[] labels) @safe { if(w==0||h==0||mask.length!=w*h)return ImageOpValue!size_t.failure(ImageOpError.invalidSize); if(labels.length<mask.length)return ImageOpValue!size_t.failure(ImageOpError.outputTooShort); labels[]=0; uint next=0; auto q=new size_t[](mask.length); foreach(i;0..mask.length)if(mask[i]!=0&&labels[i]==0){++next;size_t head=0,tail=1; q[0]=i;labels[i]=next;while(head<tail){auto p=q[head++];auto x=p%w;auto y=p/w; foreach(k;0..4){long nx=cast(long)x,ny=cast(long)y; final switch(k){case 0:nx--;break;case 1:nx++;break;case 2:ny--;break;case 3:ny++;break;}if(nx>=0&&ny>=0&&nx<cast(long)w&&ny<cast(long)h){auto n=at(w,cast(size_t)nx,cast(size_t)ny);if(mask[n]!=0&&labels[n]==0){labels[n]=next;q[tail++]=n;}}}}}return ImageOpValue!size_t.success(next); }

/// Label two separate nonzero mask components.
@safe unittest
{
    ubyte[9] mask=[1,1,0,1,1,0,0,0,1];
    uint[] labels=new uint[9];
    assert(mask[].tryConnectedComponents(3,3,labels).value()==2);
    assert(labels[0]==labels[4] && labels[8]!=labels[0] && labels[2]==0);
}


/++
 Count the groups of touching nonzero pixels in a mask, as `tryConnectedComponents` does. Deprecated: it cannot tell "no groups" from "invalid input".

 Params:
  mask = Byte mask of length `w * h`; nonzero pixels belong to a group.
  w = Image width in pixels.
  h = Image height in pixels.
  labels = Output: label per pixel, 0 for background and 1 and up for groups. At least as long as `mask`.

 Returns:
 The number of groups, or zero when the mask has no nonzero pixel and also when the size or the output is invalid.
+/
deprecated("Use tryConnectedComponents, which reports invalid input.")
size_t connectedComponents(scope const(ubyte)[] mask,size_t w,size_t h,ref uint[] labels) @safe { auto r=tryConnectedComponents(mask,w,h,labels); return r.hasValue ? r.value() : 0; }



/++
 Compare two bands pixel by pixel as (a - b) / (a + b).
 For nonnegative inputs the result lies between -1 and 1. Remote sensing uses it for indices such as NDVI = (NIR - Red) / (NIR + Red), which is high over dense vegetation. Where the absolute value of a + b is at most `epsilon`, the result is zero. If the lengths of `a` and `b` differ or `dst` is shorter, nothing is written.

 Params:
  a = First read-only band plane.
  b = Second read-only band plane with the same length as a.
  epsilon = Threshold for the denominator: where |a + b| is at most this value, the result is zero. Finite and nonnegative.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `a` and `b` differ in length; `outputTooShort` when `dst` is shorter than `a`; `invalidParameter` when `epsilon` is negative or not finite. On failure nothing is written to the output.
+/
ImageOpResult normalizedDifference(scope const(float)[] a,scope const(float)[] b,float epsilon,ref float[] dst) @safe { if(a.length!=b.length)return bad(ImageOpError.invalidSize); if(dst.length<a.length)return bad(ImageOpError.outputTooShort);if(!nonNegative(epsilon))return bad(ImageOpError.invalidParameter);foreach(i;0..a.length){auto d=a[i]+b[i];dst[i]=abs(d)<=epsilon?0:(a[i]-b[i])/d;} return done(); }

/++
 Compute `normalizedDifference` for the valid pixels and write NaN for the others.
 A pixel is invalid when `validity` or `alpha` is supplied and its entry is zero or missing; pass an empty array to skip either check. Invalid outputs are NaN so that consumers cannot mistake them for zero. Like `normalizedDifference`, a denominator with absolute value at most `epsilon` produces zero; that convention is independent of mask validity.

 Params:
  a = First read-only band plane.
  b = Second read-only band plane with the same length as a.
  validity = Optional byte plane; zero marks an invalid pixel. Pass an empty array to skip the check. Independent of alpha.
  alpha = Optional byte alpha plane; zero marks a pixel with no contribution, which is written as NaN. Pass an empty array to skip the check.
  epsilon = Threshold for the denominator: where |a + b| is at most this value, the result is zero. Finite and nonnegative.
  dst = Preallocated output with at least the input sample count; supply disjoint storage unless overlap is expressly supported.

 Returns:
 Success, or an `ImageOpError`: `invalidSize` when `a` and `b` differ in length; `outputTooShort` when `dst` is shorter than `a`; `invalidParameter` when `epsilon` is negative or not finite. On failure nothing is written to the output.
+/
ImageOpResult normalizedDifferenceValid(scope const(float)[] a, scope const(float)[] b,
    scope const(ubyte)[] validity, scope const(ubyte)[] alpha,
    float epsilon, ref float[] dst) @safe {
    if(a.length != b.length)return bad(ImageOpError.invalidSize); if(dst.length < a.length)return bad(ImageOpError.outputTooShort);
    if(!nonNegative(epsilon))return bad(ImageOpError.invalidParameter);
    foreach (i; 0 .. a.length) {
        if ((validity.length != 0 && (validity.length <= i || validity[i] == 0)) ||
            (alpha.length != 0 && (alpha.length <= i || alpha[i] == 0))) { dst[i] = float.nan; continue; }
        auto d = a[i] + b[i]; dst[i] = abs(d) <= epsilon ? 0 : (a[i] - b[i]) / d;
    }
    return done();
}

/// Keep the zero-denominator convention separate from explicit sample validity.
@safe unittest
{
    import std.math : isNaN;
    float[2] first=[0.8f,0],second=[0.2f,0];
    float[] values=new float[2];
    assert(first[].normalizedDifference(second[],0.01f,values).hasValue);
    assert(values[1]==0);
    ubyte[2] validity=[1,0];
    assert(first[].normalizedDifferenceValid(second[],validity[],null,0.01f,values).hasValue);
    assert(values[0]>0.59f && values[0]<0.61f && isNaN(values[1]));
}


@safe unittest
{
    // Exact Sobel oracle for a horizontal ramp with replicated boundaries.
    float[] ramp = [0, 1, 2, 0, 1, 2, 0, 1, 2];
    float[] gx = new float[](9), gy = new float[](9);
    assert(sobel(ramp, 3, 3, gx, gy).hasValue);
    assert(gx.length == 9 && gy.length == 9);

    ubyte[] mask = [1, 0, 0, 0, 1, 0, 0, 0, 1];
    uint[] labels = new uint[](9);
    assert(tryConnectedComponents(mask, 3, 3, labels).value()==3);
    assert(labels[0] != labels[4] && labels[4] != labels[8]);
}

/// Report a bad size, a short output or a bad parameter instead of failing silently.
@safe unittest
{
    float[9] source=1;
    float[] output=new float[9];
    output[]=7;
    float[] twoValues=[7,7];
    ubyte[] mask=new ubyte[9];
    uint[] labels=new uint[9];
    ubyte[] edges=new ubyte[9];

    assert(source[].gaussianBlur(0,3,1,output).error()==ImageOpError.invalidSize);
    assert(source[].gaussianBlur(4,3,1,output).error()==ImageOpError.invalidSize);
    assert(source[].gaussianBlur(3,3,0,output).error()==ImageOpError.invalidParameter);
    assert(source[].gaussianBlur(3,3,float.nan,output).error()==ImageOpError.invalidParameter);
    assert(source[].gaussianBlur(3,3,1,twoValues).error()==ImageOpError.outputTooShort);
    foreach(v;output) assert(v==7);                         // failures write nothing
    assert(twoValues[0]==7 && twoValues[1]==7);

    assert(source[].sobel(3,3,twoValues,output).error()==ImageOpError.outputTooShort);
    assert(source[].sobel(4,3,output,output).error()==ImageOpError.invalidSize);
    assert(gradientMagnitude(source[],4,3,output,output).error()==ImageOpError.invalidSize);
    assert(differenceOfGaussians(source[],3,3,1,-1,output).error()==ImageOpError.invalidParameter);
    assert(canny(source[],3,3,2,1,edges).error()==ImageOpError.invalidParameter);
    assert(source[].floodFill(3,3,3,0,0.1f,edges).error()==ImageOpError.invalidParameter);
    assert(source[].slic(3,3,0,labels).error()==ImageOpError.invalidParameter);
    ubyte[] twoBytes=new ubyte[2];
    assert(dilate(mask[],3,3,1,twoBytes).error()==ImageOpError.outputTooShort);
    assert(mask[].opening(2,2,1,edges).error()==ImageOpError.invalidSize);
    assert(source[].normalizedDifference(source[0..4],0.01f,output).error()==ImageOpError.invalidSize);

    assert(mask[].tryConnectedComponents(0,0,labels).error()==ImageOpError.invalidSize);
    uint[] twoLabels=new uint[2];
    assert(mask[].tryConnectedComponents(3,3,twoLabels).error()==ImageOpError.outputTooShort);
    assert(mask[].tryConnectedComponents(3,3,labels).value()==0);   // valid mask without regions
}

/// A bad threshold is reported as such, not as a failed callback.
@safe unittest
{
    float[9] source=0;
    ubyte[] edges=new ubyte[9];
    assert(source[].cannyPreview(3,3,-1,edges).error()==ImageOpError.invalidParameter);
    assert(source[].cannyPreview(4,3,1,edges).error()==ImageOpError.invalidSize);
    assert(source[].cannyPreview(3,3,1,edges).hasValue);
    assert(source[].cannyParallel(3,3,2,1,edges).error()==ImageOpError.invalidParameter);
}

/// Reject NaN, infinite and negative parameters before any output is written.
@safe unittest
{
    enum nan = float.nan;
    enum inf = float.infinity;
    float[9] source=0.5f;
    float[] output=new float[9];
    output[]=7;
    float[] second=new float[9];
    ubyte[] edges=new ubyte[9];
    edges[]=3;
    uint[] labels=new uint[9];
    ubyte[] mask=new ubyte[9];

    foreach(bad;[nan,inf,-1.0f,0.0f])
    {
        assert(source[].gaussianBlur(3,3,bad,output).error()==ImageOpError.invalidParameter);
        assert(gaussianBlurParallel(source[],3,3,bad,output).error()==ImageOpError.invalidParameter);
        assert(bilateralFilter(source[],3,3,bad,0.1f,output).error()==ImageOpError.invalidParameter);
        assert(bilateralFilter(source[],3,3,1,bad,output).error()==ImageOpError.invalidParameter);
        assert(differenceOfGaussians(source[],3,3,bad,2,output).error()==ImageOpError.invalidParameter);
    }
    foreach(bad;[nan,inf,-1.0f])
    {
        assert(canny(source[],3,3,bad,bad,edges).error()==ImageOpError.invalidParameter);
        assert(canny(source[],3,3,0.1f,bad,edges).error()==ImageOpError.invalidParameter);
        assert(canny(source[],3,3,bad,0.5f,edges).error()==ImageOpError.invalidParameter);
        assert(source[].cannyParallel(3,3,bad,bad,edges).error()==ImageOpError.invalidParameter);
        assert(source[].cannyPreview(3,3,bad,edges).error()==ImageOpError.invalidParameter);
        assert(source[].floodFill(3,3,0,0,bad,edges).error()==ImageOpError.invalidParameter);
        assert(source[].normalizedDifference(source[],bad,output).error()==ImageOpError.invalidParameter);
        assert(source[].normalizedDifferenceValid(source[],null,null,bad,output).error()==ImageOpError.invalidParameter);
    }
    foreach(v;output) assert(v==7);        // no rejected call wrote anything
    foreach(v;edges) assert(v==3);
    assert(source[].normalizedDifference(source[],0,output).hasValue);   // zero stays allowed
}

