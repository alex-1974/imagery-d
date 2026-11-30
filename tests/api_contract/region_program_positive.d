module region_program_positive;
import imagery.analysis.color_slic;
import imagery.analysis.region_graph;
import imagery.analysis.feature_components;
import imagery.result : Result;

@safe Result!(RegionGraph,RegionGraphError) build(RegionGraphRequest request,LabelReader labels,
    ComponentReader input)
{
    return tryBuildRegionGraph(request:request,labels:labels,input:input);
}
@safe Result!(RegionGraph,RegionGraphError) merge(ref const RegionGraph source,scope const RegionMerge[] merges,
    RegionGraphRequest request)
{
    return tryMergeRegionGraph(source:source,merges:merges,request:request);
}
@safe Result!(ColorSlicSegmentation,ColorSlicError) segment(ColorSlicRequest request,ComponentReader input,
    ComponentStore assignmentStore,ComponentTransaction transaction,
    out ColorSlicMetrics metrics)
{
    return tryColorSlic(request:request,input:input,assignmentStore:assignmentStore,
        transaction:transaction,metrics:metrics);
}
@safe nothrow @nogc bool query(ref const RegionGraph graph,uint id)
{
    RegionDescriptor region;uint current;
    return graph.tryRegion(id,region)&&graph.tryResolveLabel(id,current)&&graph.neighbors(id).length!=0;
}
