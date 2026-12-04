module materialization_positive;
import imagery.io;
import imagery.result : Result;
import imagery.materialization;
import imageio : ImageRegion;
import color : Bt601Video;
import raster : RasterLease;

alias Spec=ValidatedMaterializationSpec!(YCbCrModel!(Bt601Video,0,1,2),
    BilinearUpsampling,LinearFloatOutput!float);

@safe Result!(OwnedRgbMaterialization!float, ImageMaterializationError) owned(scope ImageRegion image)
{
    return tryMaterializeRgbOwned!Spec(image:image,maxResultBytes:1024);
}

@safe Result!(void, ImageMaterializationError) nativeBorrow(scope ImageRegion image)
{
    return visitNativePlanes(image:image,consumer:(scope const ImageRegion source) @safe {
        return source.planes.length!=0 && source.planes[0].data.length!=0;
    });
}

@safe RgbFloatRasterResult floatRaster(scope ImageRegion image)
{
    return materializeRgbFloatRaster!Spec(image:image,maxResultBytes:1024);
}

alias ByteSpec=ValidatedMaterializationSpec!(YCbCrModel!(Bt601Video,0,1,2),
    BilinearUpsampling,ClippedUbyteOutput);
@safe Result!(RasterLease!ubyte, ImageMaterializationError) byteRaster(scope ImageRegion image)
{
    return materializeRgbUbyteRaster!ByteSpec(image:image,maxResultBytes:1024);
}

static assert(ImageMaterializationResult.init.isEmpty && RgbMaterializationResult!float.init.isEmpty);
