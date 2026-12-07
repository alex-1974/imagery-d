/++
Smooth an image while choosing how much edge detail to retain. Start with
`gaussianBlur` for general smoothing or `bilateralFilter` and `guidedFilter`
for edge-aware filtering. These names are also available through `import
imagery;`.

Reference:
$(UL
$(LI $(LINK2 primitives/gaussianBlur.html, gaussianBlur): Gaussian smoothing.)
$(LI $(LINK2 primitives/medianBlur.html, medianBlur): isolated bright/dark noise.)
$(LI $(LINK2 primitives/bilateralFilter.html, bilateralFilter): spatial/range edge-aware smoothing.)
$(LI $(LINK2 primitives/guidedFilter.html, guidedFilter): smoothing guided by another image.)
)
+/
module imagery.analysis.filters;

public import imagery.analysis.primitives :
    gaussianBlur, medianBlur, bilateralFilter, guidedFilter;

