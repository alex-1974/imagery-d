module ufcs_positive;

import imagery;
import raster : RasterView, RasterLease, Region2D;
import std.meta : AliasSeq;

// Root exports: dense arrays remain the subject; output arrays stay explicit.
@safe void dense(scope const(float)[] source, ref float[] a, ref float[] b,
    ref ubyte[] mask, ref uint[] labels)
{
    auto g1 = gaussianBlur(source,2,2,1,a);
    auto g2 = source.gaussianBlur(2,2,1,b);
    auto m = source.medianBlur(2,2,a);
    auto s = source.sobel(2,2,a,b);
    auto l = source.laplacian(2,2,a);
    auto c = source.canny(2,2,.1f,.2f,mask);
    auto f = source.floodFill(2,2,0,0,.1f,mask);
    auto d = mask.dilate(2,2,1,mask);
    auto e = mask.erode(2,2,1,mask);
    auto o = mask.opening(2,2,1,mask);
    auto close = mask.closing(2,2,1,mask);
    auto cc = mask.tryConnectedComponents(2,2,labels);
    auto n = source.normalizedDifference(source,.01f,a);
    auto named = gaussianBlur(src:source,width:2,height:2,sigma:1,dst:b);
}

// Relevant qualifiers, template deduction/explicit arguments and masked overloads.
@safe void rasterTone()
{
    static foreach (T; AliasSeq!(ubyte,ushort,float))
    {{
        auto source = RasterView!T.init;
        auto mask = RasterView!ubyte.init;
        bool[] affected = [true];
        const roi = Region2D(0,0,1,1);
        const settings = Levels(0,1,1,0,1);
        auto ordinary = tryLevelsOwned(source,roi,affected,settings,4);
        auto inferred = source.tryLevelsOwned(roi,affected,settings,4);
        auto explicitType = source.tryLevelsOwned!T(roi,affected,settings,mask,4);
        auto brightness = source.tryBrightnessContrastOwned(roi,affected,BrightnessContrast(0,0),4);
        auto brightnessMask = source.tryBrightnessContrastOwned(roi,affected,BrightnessContrast(0,0),mask,4);
        auto exposureResult = source.tryExposureOwned(roi,affected,Exposure(0),4);
        auto exposureMask = source.tryExposureOwned(roi,affected,Exposure(0),mask,4);
        CurvePoint[] curve = [CurvePoint(0,0),CurvePoint(1,1)];
        auto curvesResult = source.tryCurvesOwned(roi,affected,curve,4);
        auto curvesMask = source.tryCurvesOwned(roi,affected,curve,mask,4);
    }}
}

@safe void histograms(scope RasterView!ubyte rgb,scope RasterView!ubyte mask,
    const ref RgbHistogram256 histogram,const ref RgbHistogram256 reference)
{
    auto plain = rgb.tryRgbHistogram256(Region2D(0,0,1,1));
    auto selected = rgb.tryRgbHistogram256(Region2D(0,0,1,1),mask);
    auto valid = rgb.tryRgbHistogram256WithValidity(Region2D(0,0,1,1),mask);
    auto cumulative = histogram.tryRgbCumulativeCounts();
    auto percentile = histogram.tryRgbPercentile(50);
    auto stretch = histogram.tryRgbPercentileStretchLut(1,99);
    auto equalize = histogram.tryRgbEqualizationLut();
    auto match = histogram.tryRgbHistogramMatchingLut(reference);
    auto luminance = rgb.tryRgbLuminanceStretchOwned(Region2D(0,0,1,1),1,99,12);
    auto luminanceMask = rgb.tryRgbLuminanceStretchOwned!false(Region2D(0,0,1,1),1,99,mask,12);
}

// Scalar functions retain their documented attributes and explicit output values.
@safe pure nothrow @nogc void scalar()
{
    double output;
    const a = 0.25.tryExposure(Exposure(1),output);
    CurvePoint[2] points = [CurvePoint(0,0),CurvePoint(1,1)];
    const b = 0.25.tryCurve(points[],output);
    RgbaNormalized result;
    const c = RgbaNormalized(0,0,0,1).trySourceOver(RgbaNormalized(1,1,1,1),
        AlphaAssociation.straight,result);
    const d = 0.25.blendChannel(.75,BlendMode.multiply);
}

@safe void policies(scope const OverviewLevel[] levels,scope const SourceQuality[] quality,
    scope const QualityContributor[] contributors,scope double[] weights)
{
    auto level = levels.trySelectOverviewLevel(2,2);
    auto source = quality.trySelectSourceQuality();
    const normalized = contributors.tryQualityWeights(weights);
}

@safe void rasterComposition(scope RasterView!ubyte source,scope RasterView!ubyte destination,
    scope RasterView!ubyte mask,scope const DecodedRgbaTile[] tiles)
{
    const roi = Region2D(0,0,1,1);
    auto over = source.tryRgbaSourceOverOwned(destination,roi,AlphaAssociation.straight,4);
    auto mode = source.tryRgbaSourceOverOwnedMode(destination,roi,AlphaAssociation.straight,BlendMode.screen,4);
    auto valid = source.tryRgbaSourceOverOwnedValidity(destination,mask,mask,roi,
        AlphaAssociation.straight,BlendMode.normal,4);
    auto overlap = source.tryBlendLinearSrgbOverlapOwned(destination,mask,roi,3);
    auto mapped = tiles.tryMapNearestRgbaTilesOwned(1,1,RgbaAlphaAssociation.straight,roi,1,1,4);
}

@safe void directAnalysis()
{
    import imagery.analysis.colour_indices : rgbIndices,RgbIndexDomain;
    import imagery.analysis.quality : tryRegionQuality;
    import imagery.analysis.raster_adapters : tryReadPlane,tryReadValidity;
    import imagery.analysis.structure_tensor;
    import imagery.analysis.hessian_lines;
    ubyte[3] rgb=[1,2,3];
    auto indices=rgb.rgbIndices(RgbIndexDomain.encoded);
    float[] input=new float[64],strength=new float[64],orientation=new float[64],scale=new float[64];
    double[] scratch=new double[64]; ubyte[] valid=new ubyte[64];
    auto quality=input.tryRegionQuality(8,8,scratch);
    TensorWorkspace tensor;
    input.structureTensor(8,8,StructureTensorParams.init,tensor,orientation,strength,scale,valid);
    HessianLineWorkspace hessian; double[] sigmas=[1.0];
    input.hessianLineResponse(8,8,sigmas,HessianLineParams.init,hessian,strength,orientation,scale,valid);
    auto view=RasterView!float.init;
    auto copied=view.tryReadPlane(0,Region2D(0,0,8,8),input);
    auto validity=RasterView!ubyte.init.tryReadValidity(Region2D(0,0,8,8),valid);
}

@safe void sourcesAndEngine()
{
    import imagery.analysis.feature_regions;
    import imagery.analysis.feature_overviews;
    import imagery.analysis.feature_segmentation;
    import imagery.analysis.feature_evidence;
    import imagery.analysis.feature_components;
    Source source;
    Engine engine;
    const roi=Region2D(0,0,8,8);
    engine.runFeatureView(source,roi,[Feature.gradient],8,
        (Region2D tile,scope const(Value)[] values,Provenance origin) @safe {});
    Source[] levels=[source];
    auto overview=levels.selectFeatureOverview(8,8);
    auto resampled=source.resampleFeatureSource(4,4,1,FeatureResampling.areaScalar);
    auto components=source.imageComponents();
    auto canny=source.cannyComponents(.1,.2);
    SpectralBand first,second;
    first.spectralRegions(second,roi,SpectralFeature.difference,8,
        (Region2D r,scope const(SpectralValue)[] values,SpectralProvenance origin) @safe {});
    auto evidence=ComponentStatistics.init.regionEvidence();
}

@safe void regionsAndMosaics()
{
    import imagery.analysis.feature_components;
    import imagery.analysis.color_slic;
    import imagery.analysis.region_graph;
    import imagery.mosaic.multiresolution;
    RegionGraphRequest request; LabelReader labels; ComponentReader input;
    auto graph=request.tryBuildRegionGraph(labels,input);
    RegionGraph original; RegionMerge[] merges;
    auto merged=original.tryMergeRegionGraph(merges,request);
    ColorSlicRequest slic; ComponentStore store; ComponentTransaction transaction; ColorSlicMetrics metrics;
    auto segmented=slic.tryColorSlic(input,store,transaction,metrics);
    const roi=Region2D(0,0,8,8);
    auto components=roi.tryLabelComponentsTransactional(input,transaction,ComponentPolicy.init,64,8,65536);
    roi.traceLabelLines(labels,2,(LineSegment line) @safe {});
    MosaicSource[] sources; MosaicRequest mosaic; MosaicMetrics receipt;
    auto assembled=sources.tryAssembleMosaicOwned(mosaic,receipt);
}

@safe void execution()
{
    import imagery.analysis.execution;
    const region=Roi(0,0,8,8);
    auto expanded=region.expand(Halo(1,1,1,1),8,8);
    const inside=region.contains(8,8);
    void delegate(Tile) @safe nothrow emit=(Tile tile) @safe nothrow {};
    emit.foreachTile(8,8,4,4,Halo.init);
}
