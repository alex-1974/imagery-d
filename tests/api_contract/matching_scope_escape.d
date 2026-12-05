module matching_scope_escape;
import imagery.matching.features;
@safe immutable(LocalKeypoint)[] forbidden(scope LocalFeatures features)
{ return features.points; }
