/++
Find minimum-cost routes through an image cost grid. Prepare `CostPath` with
owned float64 costs, then reuse its storage for new seeds or search windows.
Choose `LazyCostPath` instead when costs should be evaluated only for visited
cells.

Notes:
Incremental geometric paths over explicit image costs.
The owned plane API preserves float64 costs/distances and deterministic ties.
New seed sets reuse reserved window state through epoch reset. LazyCostPath
instead evaluates a stable cost functor only at touched global coordinates.
+/
module imagery.analysis.cost_path;

import std.math : isFinite,sqrt;
import imagery.result : Result;
import raster.region : Region2D;
public import imagery.analysis.lazy_cost_path : LazyCostPath,PathSearchError;

@safe:

/// Eight neighbors use Euclidean diagonal step lengths; four use axes only.
enum PathConnectivity {
    /++ Use horizontal and vertical neighbors. +/
    four,
    /++ Also use diagonal neighbors with Euclidean step lengths. +/
    eight }

package struct OwnedCostPlane
{
    const(double)[] values;
    size_t width;
    this(const(double)[] values,size_t width) nothrow @nogc {this.values=values;this.width=width;}
    double opCall(size_t x,size_t y) const nothrow @nogc {return values[y*width+x];}
}

/++
 Find a minimum-cost route through a scalar image cost grid.

 Use prepare to copy the costs, then advance to settle a target and pathTo to
 recover global row-major indices. Each edge costs its geometric length times
 the arithmetic mean of its endpoint costs. Four-connectivity uses axial steps;
 eight-connectivity adds diagonals. NaN and positive infinity block cells;
 negative costs and blocked seeds are rejected. Step lengths use caller-selected
 spatial units; distances have cost units multiplied by those step units.

 The search is noncopyable and serial. prepare/reserve allocate; subsequent
 reset, advance and path queries reuse working storage. A normal reset is
 O(seeds), with a rare full capacity clear on epoch wrap. `.init` is empty and
 exhausted, distanceTo returns infinity, and pathTo returns zero.
+/
struct CostPath
{
    @disable this(this);
    private OwnedCostPlane owned;
    private LazyCostPath!OwnedCostPlane search;
    private size_t width,height;
    private PathConnectivity neighbors;
    private double xStep=1,yStep=1;

/++
 Load a grid of costs and set up a search for the cheapest route from the seeds to any other cell.
 Each cell has a cost for passing through it: low where travel is easy (for example along a road) and high where it is hard. The grid is copied, so you can change your own array afterwards. NaN and positive infinity mark cells that cannot be crossed; negative costs are rejected. Integer samples are converted to double, which can lose precision for very large values. Afterwards call `advance` to search and `pathTo` to read a route.

 Throws an `Exception`, and keeps the previous state, for an invalid grid or step length, a negative cost, a seed that is out of range or blocked, an invalid window, or a seed outside the window.

     Params:
      cost = Costs in row-major order, one per pixel and not negative. NaN and positive infinity block a cell.
      w = Image width in pixels.
      h = Image height in pixels.
      seeds = Start cells of the search, as row-major pixel indices (`y * width + x`). Routes begin at the nearest of them.
      neighbors = Which cells count as neighbors: `four` (left, right, up, down) or `eight` (also the diagonals).
      xStep = Length of a horizontal step between neighbors, in any unit you choose; finite and positive.
      yStep = Length of a vertical step in the same unit; finite and positive.
      initialWindow = Rectangle that limits the search. An empty value means the whole image.

     Throws:
     Exception for Invalid cost plane or step lengths; Negative cost; Invalid or blocked seed; Invalid search window; Seed outside search window; Invalid initial search.
+/
    void prepare(T)(scope const(T)[] cost,size_t w,size_t h,
        scope const(size_t)[] seeds,PathConnectivity neighbors=PathConnectivity.eight,
        double xStep=1,double yStep=1,Region2D initialWindow=Region2D.init)
    {
        if(!w||!h||w>size_t.max/h||cost.length!=w*h||!seeds.length||
            cast(uint)neighbors>PathConnectivity.max||!isFinite(xStep)||!isFinite(yStep)||
            xStep<=0||yStep<=0||!isFinite(xStep+yStep))throw new Exception("Invalid cost plane or step lengths");
        foreach(value;cost)if(value<0)throw new Exception("Negative cost");
        foreach(seed;seeds)if(seed>=cost.length||!isFinite(cast(double)cost[seed]))
            throw new Exception("Invalid or blocked seed");
        if(initialWindow.empty)initialWindow=Region2D(0,0,w,h);
        if(initialWindow.x>w||initialWindow.y>h||initialWindow.width>w-initialWindow.x||
            initialWindow.height>h-initialWindow.y||initialWindow.width>size_t.max/initialWindow.height)
            throw new Exception("Invalid search window");
        foreach(seed;seeds)if(seed%w<initialWindow.x||seed/w<initialWindow.y||
            seed%w-initialWindow.x>=initialWindow.width||seed/w-initialWindow.y>=initialWindow.height)
            throw new Exception("Seed outside search window");
        CostPath candidate;candidate.width=w;candidate.height=h;candidate.neighbors=neighbors;
        candidate.xStep=xStep;candidate.yStep=yStep;
        auto samples=new double[cost.length];foreach(i,value;cost)samples[i]=cast(double)value;
        candidate.owned=OwnedCostPlane(samples,w);
        candidate.search.prepare(candidate.owned,w,h,initialWindow.width*initialWindow.height,neighbors,xStep,yStep);
        if(candidate.search.reset(seeds,initialWindow).hasError)throw new Exception("Invalid initial search");
        import std.algorithm.mutation : move;move(candidate,this);
    }

/++
 Change how many pixels the search window may hold, without copying the costs again.
 The search state is discarded, so call `reset` before the next `advance`. If the call fails, the previous search stays intact. Throws an `Exception` when no costs have been prepared.

     Params:
      maxWindowPixels = Number of pixels of search state to reserve. This bounds the size of the search window.

     Throws:
     Exception for Prepare costs before reserving a window.
+/
    void reserve(size_t maxWindowPixels)
    {
        if(!width)throw new Exception("Prepare costs before reserving a window");
        search.prepare(owned,width,height,maxWindowPixels,neighbors,xStep,yStep);
    }
/++
 Start a new search from new seeds, and optionally inside a new window, keeping the loaded costs.
 This is cheap: the time depends on the number of seeds, not on the window size. If a seed is out of range or blocked, or the window is invalid, the call reports the error and the previous search stays as it was.

     Params:
      seeds = Start cells of the search, as row-major pixel indices (`y * width + x`). Routes begin at the nearest of them.
      window = New search rectangle in image pixels. An empty value keeps the previous rectangle.

     Returns:
 Success when the new search has started; otherwise the `PathSearchError` that says why it could not.
+/
    Result!(void, PathSearchError) reset(scope const(size_t)[] seeds,Region2D window=Region2D.init) nothrow @nogc
    {
    alias R = Result!(void, PathSearchError);
        if(!width)return R.failure(PathSearchError.notPrepared);
        foreach(seed;seeds)if(seed>=owned.values.length||!isFinite(owned.values[seed]))return R.failure(PathSearchError.invalidSeed);
        return search.reset(seeds,window);
    }
/++
 Search outward from the seeds, always expanding the cheapest unfinished cell next, until the target is final or a work limit is reached.
 A cell is settled when its cheapest cost from the seeds is known for sure. Because earlier work is kept, you can call `advance` again with the same or a new target and the search continues where it stopped. A target outside the search window is never reached.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.
      maxSettled = Most cells to settle in this call; `size_t.max` means no limit. Use a small value to spread the work over several frames.

     Returns:
 `true` when the target is settled. `false` means the search is not done yet, the target cannot be reached, or an error occurred; call `exhausted` to tell them apart.
+/
    bool advance(size_t target,size_t maxSettled=size_t.max) nothrow @nogc {return search.advance(target,maxSettled);}
/++
 Tell whether the search has nothing left to explore, so that further calls to `advance` cannot settle new cells.

     Returns:
 `true` when no reachable, unsettled cell remains, also for a search that was never prepared.
+/
    bool exhausted() const nothrow @nogc {return search.exhausted;}
/++
 Return the total cost of the cheapest route from the seeds to a cell.
 The cost of a step is its length times the mean of the costs of its two end cells. The result is only known for settled cells.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.

     Returns:
 The total cost of the cheapest route, or positive infinity for a blocked, unsettled or out-of-window cell.
+/
    double distanceTo(size_t target) const nothrow @nogc {return search.distanceTo(target);}
/++
 Return the cell from which the cheapest route enters a cell. Following these cells backwards leads to a seed.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.

     Returns:
 The index of the previous cell, `size_t.max` if the route is unknown, or the cell itself for a seed.
+/
    size_t predecessorOf(size_t target) const nothrow @nogc {return search.predecessorOf(target);}
/++
 Write the cheapest route from a seed to a cell as a list of pixel indices.
 Call it first with an empty buffer to learn the length, then again with a buffer of that size. A buffer that is too short is left untouched.

     Params:
      target = Row-major pixel index (`y * width + x`) of the cell to reach.
      output = Output: the route from seed to target as row-major pixel indices, if the buffer is long enough.

     Returns:
 Number of cells on the route, or 0 when the target is not settled.
+/
    size_t pathTo(size_t target,scope size_t[] output) const nothrow @nogc {return search.pathTo(target,output);}
/++
 Return the rectangle to which the current search is limited.

     Returns:
 The search rectangle in image pixels; empty before the first `reset`.
+/
    Region2D window() const nothrow @nogc {return search.window;}
/++
 Return how many pixels of search state are reserved. This is independent of the size of the cost grid.

     Returns:
 Number of reserved search pixels.
+/
    size_t reservedPixels() const nothrow @nogc {return search.reservedPixels;}
/++
 Return how much memory the object holds: 8 bytes per pixel for the copied costs plus 19 bytes per reserved search pixel. Allocator overhead and your own path buffers are not counted.

     Returns:
 Memory in bytes.
+/
    size_t storageBytes() const nothrow @nogc {return owned.values.length*double.sizeof+search.storageBytes;}
/++
 Count the cells that the search has looked at since the last `reset`, including blocked ones. Use it to see how much work a search needed.

     Returns:
 Number of cells reached since the latest `reset`.
+/
    size_t touchedCells() const nothrow @nogc {return search.touchedCells;}
/++
 Count the cells whose cheapest cost is final since the last `reset`.

     Returns:
 Number of settled cells since the latest `reset`.
+/
    size_t settledCells() const nothrow @nogc {return search.settledCells;}
/++
 Tell whether the last `reset` had to clear all search state. Normally a `reset` only marks the old state as outdated, which is fast; after about 65,000 resets the marks wrap around and everything is cleared once.

     Returns:
 `true` when the latest `reset` cleared all reserved state.
+/
    bool epochCleared() const nothrow @nogc {return search.epochCleared;}
}

/// Searches extend across targets without allocating or restarting.
unittest
{
    import std.math : abs;
    CostPath search;
    double[9] costs=1;
    size_t[1] seeds=[0];
    search.prepare(costs[],3,3,seeds[]);
    assert(!search.advance(8,1));
    assert(search.advance(8));
    assert(abs(search.distanceTo(8)-2*sqrt(2.0))<1e-12);
    size_t[9] path;
    assert(search.pathTo(8,path[])==3 && path[0]==0 && path[2]==8);
    assert(search.predecessorOf(8)==4 && search.predecessorOf(0)==0);
    assert(search.predecessorOf(100)==size_t.max);
    assert(search.advance(2) && search.distanceTo(2)==2);
    costs[3..6]=double.infinity;
    search.prepare(costs[],3,3,seeds[],PathConnectivity.four);
    assert(!search.advance(8) && search.exhausted);
    assert(search.pathTo(8,path[])==0);
}
