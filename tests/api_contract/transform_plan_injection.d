module transform_plan_injection;
import imagery.transform;
import raster : Region2D;
void main() { auto forbidden = WarpPlan([1.,0,0,0,1,0,0,0,1],ImageHomography.init,Region2D(0,0,3,3),WarpGrid(3,3)); }
