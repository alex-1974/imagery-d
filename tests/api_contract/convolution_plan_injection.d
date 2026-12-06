module convolution_plan_injection;
import imagery.convolution;
@safe void forbidden(){auto p=ConvolutionPlan(null,1,1,0,0,KernelOperation.correlation,false,false);}
