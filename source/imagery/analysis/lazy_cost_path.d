/++
Find minimum-cost routes while evaluating only visited image costs. Prepare
`LazyCostPath` with a stable cost callback and a bounded search window. Start
a new search epoch when the source revision, seeds or window changes.

Notes:
Prepared, window-bounded geometric shortest paths with lazy image costs.

The cost functor supplies stable nonnegative costs for one search epoch, using
global image coordinates. NaN and positive infinity block pixels. A changed
source revision, seed set or window starts a new epoch. No settled state is
silently preserved across a changed graph. Coordinates and steps are in pixels.
+/
module imagery.analysis.lazy_cost_path;

import imagery.result : Result;
import imagery.analysis.cost_path : PathConnectivity, OwnedCostPlane;
import raster.region : Region2D;
import std.math : isFinite, sqrt;
import std.algorithm.mutation : move;

@safe:

/++
 Why a cost search could not start or stopped. Invalid reset coordinates preserve the prior search; an invalid or blocked seed or a negative lazy observation invalidates the new epoch, so distance, predecessor and path queries cannot publish partial answers.
+/
enum PathSearchError : ubyte
{
    /++ Required preparation has not completed. +/
    notPrepared,
    /++ Request dimensions, parameters or callbacks violate the operation contract. +/
    invalidRequest,
    /++ A seed is blocked, outside the window or otherwise invalid. +/
    invalidSeed,
    /++ The lazy provider returned a negative cost. +/
    invalidCost
}

/// Noncopyable serial search over a caller-sized window capacity. CostFn is a
/// copyable value with double opCall(size_t x,size_t y) @safe nothrow @nogc.
/// Its samples must remain stable within an epoch; it must not reenter this
/// search. Costs are cached once per touched cell per epoch, including missing
/// cells. Ordinary reset is O(seeds); first setup and ushort epoch wrap clear
/// the reserved state once. prepare allocates, reset/advance/queries do not.
///
/// Heap positions encode settled state. Byte predecessor directions preserve
/// global size_t indices without a full predecessor-index array. On x86-64 the
/// lazy payload is 27 bytes per reserved window pixel, including cached costs;
/// allocator/GC headers, provider memory and caller paths are separate.
struct LazyCostPath(CostFn)
{
    @disable this(this);
    private enum absent = uint.max, settled = uint.max-1;
    private enum cachedCosts = !is(CostFn == OwnedCostPlane);
    private CostFn provider;
    private size_t imageWidth, imageHeight, heapLength;
    private Region2D domain;
    private double stepX,stepY,diagonal;
    private PathConnectivity connectivity;
    private double[] distances;
    static if(cachedCosts) private double[] costs;
    private uint[] heap,positions;
    private ushort[] stamps;
    private ubyte[] parents;
    private ushort epoch;
    private Result!(void,PathSearchError) state=Result!(void,PathSearchError).failure(PathSearchError.notPrepared);
    private bool prepared;
    private size_t touched,processed;
    private ulong evaluations;
    private bool cleared;

/++
 Set up a search for the cheapest route through an image whose costs are computed on demand.
 Instead of a grid of costs you pass a function that returns the cost of a pixel. The search asks for a cell's cost only when it reaches that cell, and only once per search, so large or expensive cost maps are never computed in full. Nothing is read yet. The image may be larger than 2^32 pixels, but the search window may hold at most 4,294,967,294 pixels. If an argument is invalid or memory runs out, an `Exception` is thrown and the old search stays intact. A successful call discards earlier results.

     Params:
      source = Cost function: a copyable value with `double opCall(size_t x, size_t y)`. Costs must not be negative and must stay the same during one search. NaN and positive infinity block a pixel.
      width = Image width in pixels.
      height = Image height in pixels.
      maxWindowPixels = Number of pixels of search state to reserve. This bounds the size of the search window.
      neighbors = Which cells count as neighbors: `four` (left, right, up, down) or `eight` (also the diagonals).
      xStep = Length of a horizontal step between neighbors, in any unit you choose; finite and positive.
      yStep = Length of a vertical step in the same unit; finite and positive.

     Throws:
     Exception for Invalid cost search capacity or grid.
+/
    void prepare(CostFn source,size_t width,size_t height,size_t maxWindowPixels,
        PathConnectivity neighbors=PathConnectivity.eight,double xStep=1,double yStep=1)
    {
        if(!width||!height||width>size_t.max/height||!maxWindowPixels||
            maxWindowPixels>width*height||maxWindowPixels>uint.max-1||
            maxWindowPixels>size_t.max/27||cast(uint)neighbors>PathConnectivity.max||
            !isFinite(xStep)||!isFinite(yStep)||xStep<=0||yStep<=0||!isFinite(xStep+yStep))
            throw new Exception("Invalid cost search capacity or grid");
        LazyCostPath candidate=typeof(this).init;
        candidate.provider=source;candidate.imageWidth=width;candidate.imageHeight=height;
        candidate.stepX=xStep;candidate.stepY=yStep;candidate.connectivity=neighbors;
        const scale=xStep>yStep?xStep:yStep;
        candidate.diagonal=scale*sqrt((xStep/scale)^^2+(yStep/scale)^^2);
        candidate.distances=new double[maxWindowPixels];
        static if(cachedCosts) candidate.costs=new double[maxWindowPixels];
        candidate.heap=new uint[maxWindowPixels];candidate.positions=new uint[maxWindowPixels];
        candidate.stamps=new ushort[maxWindowPixels];candidate.parents=new ubyte[maxWindowPixels];
        candidate.prepared=true;candidate.state=Result!(void,PathSearchError).success();
        move(candidate,this);
    }

/++
 Start a new search from new seeds, and optionally inside a new window.
 Call it whenever the cost function, the seeds or the window changes, because old results are not valid for a changed problem. The call is cheap and does not clear the reserved memory. A bad coordinate or too large a window is reported and the previous search stays as it was. A blocked seed, or a negative cost read from the function, makes the new search unusable, so no partial answer can be read.

     Params:
      seeds = Start cells of the search, as row-major pixel indices (`y * width + x`). Routes begin at the nearest of them.
      window = New search rectangle in image pixels. An empty value keeps the previous rectangle.

     Returns:
 Success when the new search has started; otherwise the `PathSearchError` that says why it could not.
+/
    Result!(void, PathSearchError) reset(scope const(size_t)[] seeds,Region2D window=Region2D.init) nothrow @nogc
    {
    alias R = Result!(void, PathSearchError);
        if(!prepared)return R.failure(PathSearchError.notPrepared);
        if(window.empty)window=domain.empty?Region2D(0,0,imageWidth,imageHeight):domain;
        if(!seeds.length||window.empty||window.x>imageWidth||window.y>imageHeight||
            window.width>imageWidth-window.x||window.height>imageHeight-window.y||
            window.width>distances.length/window.height)
            return R.failure(PathSearchError.invalidRequest);
        foreach(seed;seeds) {
            if(seed>=imageWidth*imageHeight)return R.failure(PathSearchError.invalidRequest);
            const x=seed%imageWidth,y=seed/imageWidth;
            if(x<window.x||y<window.y||x-window.x>=window.width||y-window.y>=window.height)
                return R.failure(PathSearchError.invalidRequest);
        }
        cleared=epoch==ushort.max;
        if(cleared){stamps[]=0;epoch=1;}else ++epoch;
        domain=window;heapLength=touched=processed=0;evaluations=0;state=R.success();
        foreach(seed;seeds) {
            const local=cast(uint)((seed/imageWidth-window.y)*window.width+seed%imageWidth-window.x);
            double cost;
            if(!touch(local,cost)) {
                if(state.hasValue)state=R.failure(PathSearchError.invalidSeed);
                heapLength=0;return state;
            }
            if(distances[local]==0)continue;
            distances[local]=0;parents[local]=4;insert(local);
        }
        return R.success();
    }

    pragma(inline,true)
    private size_t globalIndex(size_t local) const nothrow @nogc
    {return domain.width==imageWidth?domain.y*imageWidth+local:
        (domain.y+local/domain.width)*imageWidth+domain.x+local%domain.width;}
    pragma(inline,true)
    private size_t localIndex(size_t global) const nothrow @nogc
    {
        if(!epoch||state.hasError||global>=imageWidth*imageHeight)return size_t.max;
        if(domain.width==imageWidth) {
            const begin=domain.y*imageWidth;
            return global>=begin&&global-begin<domain.width*domain.height?global-begin:size_t.max;
        }
        const x=global%imageWidth,y=global/imageWidth;
        if(x<domain.x||y<domain.y||x-domain.x>=domain.width||y-domain.y>=domain.height)return size_t.max;
        return (y-domain.y)*domain.width+x-domain.x;
    }
    pragma(inline,true)
    private double costAt(uint local) nothrow @nogc
    {
        static if(cachedCosts)return costs[local];
        else return provider.values[globalIndex(local)];
    }
    pragma(inline,true)
    private bool touch(uint local,out double cost) nothrow @nogc
    {
        if(stamps[local]!=epoch) {
            stamps[local]=epoch;distances[local]=double.infinity;positions[local]=absent;parents[local]=4;++touched;
            static if(cachedCosts) {
                const global=globalIndex(local);++evaluations;
                costs[local]=provider(global%imageWidth,global/imageWidth);
            }
        }
        cost=costAt(local);
        static if(cachedCosts)if(cost<0){state=Result!(void,PathSearchError).failure(PathSearchError.invalidCost);heapLength=0;return false;}
        return isFinite(cost);
    }
    private bool less(uint a,uint b) const nothrow @nogc
    {return distances[a]<distances[b]||(distances[a]==distances[b]&&a<b);}
    private void swapAt(size_t a,size_t b) nothrow @nogc
    {const t=heap[a];heap[a]=heap[b];heap[b]=t;positions[heap[a]]=cast(uint)a;positions[heap[b]]=cast(uint)b;}
    private void rise(size_t at) nothrow @nogc
    {while(at&&less(heap[at],heap[(at-1)/2])){const parent=(at-1)/2;swapAt(at,parent);at=parent;}}
    private void insert(uint node) nothrow @nogc
    {positions[node]=cast(uint)heapLength;heap[heapLength++]=node;rise(heapLength-1);}
    private uint pop() nothrow @nogc
    {
        const result=heap[0];positions[result]=settled;
        if(--heapLength) {
            heap[0]=heap[heapLength];positions[heap[0]]=0;
            size_t at;
            while(at<heapLength/2) {
                auto child=2*at+1;
                if(child+1<heapLength&&less(heap[child+1],heap[child]))++child;
                if(!less(heap[child],heap[at]))break;
                swapAt(at,child);at=child;
            }
        }
        return result;
    }

/++
 Search outward from the seeds, always expanding the cheapest unfinished cell next, until the target is final or a work limit is reached.
 A cell is settled when its cheapest cost from the seeds is known for sure. Earlier work is kept, so you can call `advance` again to continue. A target outside the search window is never reached, and the window is never enlarged. The cost of a step is its length times the mean of the costs of its two end cells, as in `CostPath`.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.
      maxSettled = Most cells to settle in this call; `size_t.max` means no limit. Use a small value to spread the work over several frames.

     Returns:
 `true` when the target is settled. `false` means the search is not done yet, the target cannot be reached, or an error occurred; check `error` and `exhausted` to tell them apart.
+/
    bool advance(size_t target,size_t maxSettled=size_t.max) nothrow @nogc
    {
        const local=localIndex(target);
        if(local==size_t.max)return false;
        if(stamps[local]==epoch&&positions[local]==settled)return true;
        size_t work;
        while(heapLength&&work<maxSettled) {
            const node=pop(),x=node%domain.width,y=node/domain.width;
            ++work;++processed;const cost=costAt(node);
            foreach(dy;-1..2)foreach(dx;-1..2) {
                if((!dx&&!dy)||(connectivity==PathConnectivity.four&&dx&&dy)||
                    (dx<0&&!x)||(dy<0&&!y)||(dx>0&&x==domain.width-1)||(dy>0&&y==domain.height-1))continue;
                const nx=dx<0?x-1:dx>0?x+1:x,ny=dy<0?y-1:dy>0?y+1:y;
                const other=cast(uint)(ny*domain.width+nx);
                if(stamps[other]==epoch&&positions[other]==settled)continue;
                double otherCost;
                if(!touch(other,otherCost)){if(state.hasError)return false;continue;}
                const step=dx&&dy?diagonal:dx?stepX:stepY;
                const distance=distances[node]+(cost*.5+otherCost*.5)*step;
                if(distance<distances[other]) {
                    distances[other]=distance;parents[other]=cast(ubyte)((dy+1)*3+dx+1);
                    if(positions[other]==absent)insert(other);else rise(positions[other]);
                }
            }
            if(node==local)return true;
        }
        return false;
    }

/++
 Report whether the current search is usable, and why not if it is not.

     Returns:
 Success when there is no problem. A `PathSearchError` that names the problem that stopped the search, or `notPrepared` before the first successful `prepare`.
+/
    Result!(void,PathSearchError) status() const nothrow @nogc {return state;}
/++
 Tell whether the search has nothing left to explore, so that further calls to `advance` cannot settle new cells.

     Returns:
 `true` before the first `reset`, after an error, or when no reachable, unsettled cell remains.
+/
    bool exhausted() const nothrow @nogc {return !epoch||state.hasError||heapLength==0;}
/++
 Return the rectangle to which the current search is limited.

     Returns:
 The search rectangle in image pixels; empty before the first `reset`.
+/
    Region2D window() const nothrow @nogc {return domain;}
/++
 Return how many pixels of search state are reserved.

     Returns:
 Number of reserved search pixels.
+/
    size_t reservedPixels() const nothrow @nogc {return distances.length;}
/++
 Return how much memory the search state holds, in bytes: 27 bytes per reserved pixel on x86-64, including the cached costs. Your cost function, your path buffers and allocator overhead are not counted.

     Returns:
 Memory in bytes.
+/
    size_t storageBytes() const nothrow @nogc {
        static if(cachedCosts)enum bytesPerCell=27;else enum bytesPerCell=19;
        return distances.length*bytesPerCell;
    }
/++
 Count the cells that the search has looked at since the last `reset`, including blocked ones. Use it to see how much work a search needed.

     Returns:
 Number of cells reached since the latest `reset`.
+/
    size_t touchedCells() const nothrow @nogc {return touched;}
/++
 Count the cells whose cheapest cost is final since the last `reset`.

     Returns:
 Number of settled cells since the latest `reset`.
+/
    size_t settledCells() const nothrow @nogc {return processed;}
/++
 Count how often the search has called your cost function since the last `reset`. Each reached cell is evaluated only once.

     Returns:
 Number of calls to the cost function.
+/
    ulong costEvaluations() const nothrow @nogc {return evaluations;}
/++
 Tell whether the last `reset` had to clear all search state. Normally a `reset` only marks the old state as outdated, which is fast; after about 65,000 resets the marks wrap around and everything is cleared once.

     Returns:
 `true` when the latest `reset` cleared all reserved state.
+/
    bool epochCleared() const nothrow @nogc {return cleared;}
/++
 Return the total cost of the cheapest route from the seeds to a cell.
 The result is only known for settled cells.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.

     Returns:
 The total cost of the cheapest route, or positive infinity for a blocked, unreached, out-of-window or unusable cell.
+/
    double distanceTo(size_t target) const nothrow @nogc {
        const local=localIndex(target);
        return local!=size_t.max&&stamps[local]==epoch&&positions[local]==settled?distances[local]:double.infinity;
    }
    private size_t predecessor(uint local) const nothrow @nogc {
        const code=parents[local];
        const x=local%domain.width,y=local/domain.width;
        const dx=cast(int)(code%3)-1,dy=cast(int)(code/3)-1;
        const px=dx<0?x+1:dx>0?x-1:x,py=dy<0?y+1:dy>0?y-1:y;
        return py*domain.width+px;
    }
/++
 Return the cell from which the cheapest route enters a cell. Following these cells backwards leads to a seed.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.

     Returns:
 The index of the previous cell, `size_t.max` if the route is unknown, or the cell itself for a seed.
+/
    size_t predecessorOf(size_t target) const nothrow @nogc {
        const local=localIndex(target);
        return local!=size_t.max&&stamps[local]==epoch&&positions[local]==settled?globalIndex(predecessor(cast(uint)local)):size_t.max;
    }
/++
 Write the cheapest route from a seed to a cell as a list of pixel indices.
 Call it first with an empty buffer to learn the length, then again with a buffer of that size. A buffer that is too short is left untouched.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.
      output = Output: the route from seed to target as row-major pixel indices, if the buffer is long enough.

     Returns:
 Number of cells on the route, or 0 when the target is not settled.
+/
    size_t pathTo(size_t target,scope size_t[] output) const nothrow @nogc {
        auto node=localIndex(target);
        if(node==size_t.max||stamps[node]!=epoch||positions[node]!=settled)return 0;
        size_t length=1;
        for(auto at=node;parents[at]!=4;at=predecessor(cast(uint)at))++length;
        if(output.length<length)return length;
        foreach_reverse(i;0..length){output[i]=globalIndex(node);node=predecessor(cast(uint)node);}
        return length;
    }
}

/// Reserve once and reset a bounded corridor without scanning the full image.
unittest
{
    static struct Costs {double opCall(size_t x,size_t y) @safe nothrow @nogc {return x==5&&y<3?double.infinity:1;}}
    LazyCostPath!Costs search;search.prepare(Costs.init,10000,10000,64);
    size_t[1] seed=[10001];
    assert(search.reset(seed[],Region2D(1,1,8,8)).hasValue);
    assert(search.advance(20002)&&search.distanceTo(20002)==sqrt(2.0));
    const first=search.costEvaluations;
    assert(search.advance(20002)&&search.costEvaluations==first);
    size_t[8] path;
    assert(search.pathTo(20002,path[])==2&&path[0]==seed[0]&&path[1]==20002);
    assert(search.storageBytes==27*64&&search.costEvaluations==search.touchedCells);
    assert(search.reset(seed[]).hasValue&&!search.epochCleared);
    assert(search.touchedCells==1&&!isFinite(search.distanceTo(20002)));
}

@safe unittest
{
    static struct Costs {double opCall(size_t x,size_t y) @safe nothrow @nogc {return x==2&&y==2?-1:1;}}
    LazyCostPath!Costs search;assert(search.exhausted&&search.status().hasError&&search.status().error()==PathSearchError.notPrepared);
    search.prepare(Costs.init,8,8,64);size_t[1] seeds=[0];
    assert(search.reset(seeds[]).hasValue);
    assert(!search.advance(63)&&search.status().hasError&&search.status().error()==PathSearchError.invalidCost);
    assert(!isFinite(search.distanceTo(0))&&search.predecessorOf(0)==size_t.max);
    assert(search.reset(seeds[],Region2D(0,0,2,2)).hasValue);
    assert(search.advance(9));const old=search.distanceTo(9);
    assert(search.reset(seeds[],Region2D(1,1,2,2)).error() == PathSearchError.invalidRequest);
    assert(search.distanceTo(9)==old);
    search.epoch=ushort.max;
    assert(search.reset(seeds[]).hasValue&&search.epochCleared);
    assert(!isFinite(search.distanceTo(9))&&search.advance(9));
}

// Expanding the graph can make an already settled path cheaper. It must not
// preserve that old answer as settled; ordinary reset supplies a new epoch.
@safe unittest
{
    static struct Costs {
        double opCall(size_t x,size_t y) @safe nothrow @nogc {return y==0?.1:1;}
    }
    LazyCostPath!Costs search;search.prepare(Costs.init,5,3,10,PathConnectivity.four);
    size_t[1] seeds=[5];
    assert(search.reset(seeds[],Region2D(0,1,5,1)).hasValue);
    assert(search.advance(9)&&search.distanceTo(9)==4);
    assert(search.reset(seeds[],Region2D(0,0,5,2)).hasValue);
    assert(!isFinite(search.distanceTo(9))&&search.advance(9));
    import std.math : abs;
    assert(abs(search.distanceTo(9)-1.5)<3e-15);
}
