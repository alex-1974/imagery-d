module resize_plan_injection;
import imagery.resize;
@safe void forbidden(){auto plan=ResizePlan(null,null,null,null,ResizePlanRequest.init,1);}
