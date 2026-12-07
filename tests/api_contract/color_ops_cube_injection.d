module color_ops_cube_injection;
import imagery.color_ops;
@safe void forbidden()
{auto plan=ColorLutPlan([0.,1.].idup,2,ColorTransfer.linear);}
