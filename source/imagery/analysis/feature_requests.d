/++
Share overlapping feature requests while controlling their priority and
cancellation. Submit work through `FeatureRequests` and let the caller advance
it cooperatively. Subscribers receive one complete requested result, even when
evaluation uses smaller internal tiles.
+/
module imagery.analysis.feature_requests;

import imagery.analysis.feature_regions : Engine, Feature, MemoryMetrics, Sink, Source,
    TileIdentity, Value, Provenance, describeTileKernel, FeatureConfiguration;
import imagery.analysis.feature_parameters : isTileFeatureParameter;
import raster.region : Region2D;

@safe:

/++
 Prioritize cooperative tile work; `.init` selects background.
+/
enum RequestPriority {
    /++ Queue behind visible-priority requests. +/
    background,
    /++ Prefer this subscriber’s visible-region work. +/
    visible }
/++
 Receive a request Exception synchronously during pump. The callback may retain the exception; it must not reenter pump.
+/
alias RequestFailure = void delegate(Exception) @safe;

/// Submit and pump from one event loop. Multiple subscribers can be pending
/// for the same tile. Source reads and callbacks run synchronously on the pump.
final class FeatureRequests
{
    private struct Job
    {
        bool active;
        TileIdentity key;
        Source source;
        ulong order;
        FeatureConfiguration configuration;
    }

    private struct Subscriber
    {
        ulong token;
        size_t job;
        RequestPriority priority;
        Sink success;
        RequestFailure failure;
    }

    /++
     Maximum number of pending distinct tile jobs.
    +/
    enum maxJobs = 32;
    /++
     Maximum number of pending independently cancellable subscribers.
    +/
    enum maxSubscribers = 128;
    /++
     Largest submitted tile width/height in pixels.
    +/
    enum maxTileEdge = 256;
    /++
     Logical cache reservation limit in bytes.
    +/
    enum cacheBudgetBytes = 16 * 1024 * 1024;

    private Job[maxJobs] jobs;
    private Subscriber[maxSubscribers] subscribers;
    private Engine engine;
    private ulong sequence;
    private bool pumping;
    private size_t executedCount;

    /++
 Count how many tile jobs have been computed. Two requests for the same tile share one job, so this can be smaller than the number of requests.

     Returns:
 Number of distinct jobs computed, regardless of how many subscribers each had.
+/
    size_t executed() const { return executedCount; }
    /++
     Snapshot of the queue’s underlying engine storage/work counters.

     Returns:
     Snapshot of logical memory and work counters.
    +/
    MemoryMetrics metrics() const { return engine.metrics; }

/++
 Ask for one image tile of up to 256 × 256 pixels to be analyzed, using default settings of the feature.
 The tile is not computed now. It is queued and computed later by `pump`. Requests for the same tile and feature share one job, and each requester still gets its own callback. If the queue is full, the call returns 0 and you may try again later.
 Throws an `Exception` for an invalid source, region, callback or feature, before anything is queued.

          Params:
           source = Pixel provider of the image to process, with its identity and revision. See `Source`.
           region = Tile to compute, in source pixels; at most 256 × 256.
           feature = Which measurement to compute, for example `gradient` or `ridge`.
           priority = `visible` for tiles that the user is looking at, `background` for everything else. Visible requests are computed first.
           success = Callback that receives the finished tile. The data is borrowed; copy it to keep it.
           failure = Callback that receives the `Exception` if the tile cannot be computed.

          Returns:
 A cancellable token (not 0) for this request, or 0 when the queue is full.


     Throws:
     Exception for invalid source identity, region, callbacks, feature or parameters before queue mutation. A full queue is reported by token zero, not an exception.
+/
    ulong submit(Source source, Region2D region, Feature feature,
        RequestPriority priority, Sink success, RequestFailure failure)
    {
        return submitConfigured(source,region,feature,FeatureConfiguration.init,priority,success,failure);
    }

/++
 Ask for one image tile to be analyzed with settings of your own, such as a window radius or a line width.
 It works like the version without parameters. The settings are copied and checked at once. Requests with equal settings, including settings that spell out the defaults, share one job; different settings never do. CLAHE has its own interface and cannot be requested here. The requester always gets the complete tile, even if the engine computes it in smaller pieces to save memory.
 Throws an `Exception` for an invalid source, region, callback, feature or setting, before anything is queued.

          Params:
           source = Pixel provider of the image to process, with its identity and revision. See `Source`.
           region = Tile to compute, in source pixels; at most 256 × 256.
           feature = Which measurement to compute, for example `gradient` or `ridge`.
           parameters = Settings for this feature, such as `LocalStatisticsParams` or `RidgeParams`; see their types for units and ranges.
           priority = `visible` for tiles that the user is looking at, `background` for everything else. Visible requests are computed first.
           success = Callback that receives the finished tile. The data is borrowed; copy it to keep it.
           failure = Callback that receives the `Exception` if the tile cannot be computed.

          Returns:
 A cancellable token (not 0) for this request, or 0 when the queue is full.


     Throws:
     Exception for invalid source identity, region, callbacks, feature or parameters before queue mutation. A full queue is reported by token zero, not an exception.
+/
    ulong submit(P)(Source source,Region2D region,Feature feature,P parameters,
        RequestPriority priority,Sink success,RequestFailure failure)
    if(isTileFeatureParameter!P)
    {
        const configuration=FeatureConfiguration.create(feature,parameters);
        return submitConfigured(source,region,feature,configuration,priority,success,failure);
    }

    private ulong submitConfigured(Source source,Region2D region,Feature feature,
        FeatureConfiguration configuration,RequestPriority priority,Sink success,RequestFailure failure)
    {
        const descriptor = describeTileKernel(feature);
        if (!source.identity.length || !source.revision.length || source.read is null ||
            success is null || failure is null || region.empty ||
            region.width > maxTileEdge || region.height > maxTileEdge ||
            region.x > source.width || region.width > source.width - region.x ||
            region.y > source.height || region.height > source.height - region.y ||
            (!source.rgb && descriptor.rgbOnly) ||
            (priority != RequestPriority.visible && priority != RequestPriority.background) ||
            sequence == ulong.max)
            throw new Exception("Invalid feature tile request");

        size_t slot = subscribers.length;
        foreach (i, ref subscriber; subscribers)
            if (subscriber.token == 0)
            {
                slot = i;
                break;
            }
        if (slot == subscribers.length)
            return 0;

        const key = configuration.identity(source,region,feature);
        size_t job = jobs.length, free = jobs.length;
        foreach (i, ref candidate; jobs)
        {
            if (candidate.active && candidate.key == key)
            {
                job = i;
                break;
            }
            if (!candidate.active && (!pumping || i != running) && free == jobs.length)
                free = i;
        }
        if (job == jobs.length)
        {
            if (free == jobs.length)
                return 0;
            job = free;
            jobs[job] = Job(true, key, source, sequence + 1,configuration);
        }
        const token = ++sequence;
        subscribers[slot] = Subscriber(token, job, priority, success, failure);
        return token;
    }

/++
 Withdraw a request that has not been answered yet. A tile that nobody waits for any more is removed from the queue.

     Params:
      token = Token that `submit` returned. 0 never refers to a request.

     Returns:
 `true` if a waiting request was withdrawn; `false` for 0, an unknown token, or one that is already done.
+/
    bool cancel(ulong token)
    {
        if (token == 0)
            return false;
        foreach (ref subscriber; subscribers)
            if (subscriber.token == token)
            {
                const job = subscriber.job;
                subscriber = Subscriber.init;
                foreach (ref other; subscribers)
                    if (other.token && other.job == job)
                        return true;
                if (!pumping || job != running)
                    jobs[job] = Job.init;
                return true;
            }
        return false;
    }

    private size_t running;

/++
 Compute one queued tile and deliver it to everybody who asked for it. Visible requests go first, then the others in the order of arrival.
 Call it again and again from your event loop, for example once per frame, so that the work stays in small steps. Reading the source and the callbacks run inside this call. Do not call `pump` from a callback.
 Throws an `Exception` if the queue is already being pumped.

     Returns:
 `true` if a tile was computed; `false` if no job was waiting.


     Throws:
     Exception for The feature queue is already pumping.
+/
    bool pump()
    {
        if (pumping)
            throw new Exception("The feature queue is already pumping");
        size_t selected = jobs.length;
        RequestPriority priority;
        foreach (ref subscriber; subscribers)
            if (subscriber.token &&
                (selected == jobs.length || subscriber.priority > priority ||
                (subscriber.priority == priority && jobs[subscriber.job].order < jobs[selected].order)))
            {
                selected = subscriber.job;
                priority = subscriber.priority;
            }
        if (selected == jobs.length)
            return false;

        const job = jobs[selected];
        pumping = true;
        running = selected;
        scope (exit)
        {
            jobs[selected] = Job.init;
            pumping = false;
        }
        const edge = job.key.tile.width > job.key.tile.height ?
            job.key.tile.width : job.key.tile.height;
        // A large halo may make Engine emit several smaller processing tiles.
        // Subscribers still receive their complete bounded request exactly once.
        auto output=new Value[job.key.tile.width*job.key.tile.height];
        Provenance origin;
        Exception failure;
        ++executedCount;
        try
            job.configuration.run(engine,job.source, job.key.tile, job.key.feature, edge,
                (Region2D tile, scope const(Value)[] values, Provenance provenance) {
                    foreach(y;0..tile.height) {
                        const start=(tile.y-job.key.tile.y+y)*job.key.tile.width+tile.x-job.key.tile.x;
                        output[start..start+tile.width]=values[y*tile.width..(y+1)*tile.width];
                    }
                    origin = provenance;
                    origin.extent=job.key.tile;
                });
        catch (Exception error)
            failure = error;

        // Retire the job before calling subscribers. Reentrant submissions
        // cannot join an already completed result.
        jobs[selected].active = false;
        scope (exit)
            foreach (ref subscriber; subscribers)
                if (subscriber.token && subscriber.job == selected)
                    subscriber = Subscriber.init;
        Exception callbackFailure;
        foreach (ref subscriber; subscribers)
            if (subscriber.token && subscriber.job == selected)
            {
                auto callback = subscriber;
                subscriber = Subscriber.init;
                try
                {
                    if (failure is null)
                        callback.success(job.key.tile, output, origin);
                    else
                        callback.failure(failure);
                }
                catch (Exception error)
                    if (callbackFailure is null)
                        callbackFailure = error;
            }
        if (callbackFailure !is null)
            throw callbackFailure;
        return true;
    }
}

/// Submit configured statistics and publish the complete requested tile once.
unittest
{
    import imagery.analysis.feature_parameters : LocalStatisticsParams;
    import imagery.analysis.feature_regions : Sample;
    Source source;
    source.identity="queue-example";source.revision="1";source.grid="pixels";
    source.band="scalar";source.unit="1";source.width=source.height=8;
    source.read=(Region2D r,scope Sample[] values) {
        foreach(ref value;values)value=Sample(1,[0,0,0],true);
    };
    auto queue=new FeatureRequests;size_t samples;
    const token=queue.submit(source,Region2D(0,0,8,8),Feature.localStatistics,
        LocalStatisticsParams(1,5),RequestPriority.visible,
        (Region2D r,scope const(Value)[] values,Provenance origin){samples+=values.length;},
        (Exception error){throw error;});
    assert(token!=0 && queue.pump() && samples==64 && !queue.pump());
}
