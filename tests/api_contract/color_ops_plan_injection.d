module color_ops_plan_injection;
import imagery.color_ops;
@safe void forbidden()
{auto plan=LutPlan([0.,1.].idup,2,1,LutOptions.init);}
