module matching_workspace_copy;
import imagery.matching.sift;
@safe void forbidden() { SiftWorkspace first; auto second=first; }
