module ufcs_status_chain;
import imagery : gaussianBlur,medianBlur;
@safe void invalid() {
 float[] input=[0,0,1,1],blurred=new float[4],output=new float[4];
 auto result=input.gaussianBlur(2,2,1.0f,blurred).medianBlur(2,2,output);
}
