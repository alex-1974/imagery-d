// Copyright 2026 Alexander Bernardi. MIT; OpenCV remains an external dependency.
#include <opencv2/core.hpp>
#include <opencv2/core/version.hpp>
#include <opencv2/features2d.hpp>
#include <algorithm>
#include <cmath>
#include <cstddef>
#include <new>
#include <vector>

#if CV_VERSION_MAJOR != 4 || CV_VERSION_MINOR < 6
#error "imagery-d SIFT adapter admits OpenCV 4.x, at least 4.6"
#endif

struct ImageryKeypoint { double x, y, sigma, orientation, response; };
static_assert(sizeof(ImageryKeypoint)==5*sizeof(double), "D/C keypoint layout");

extern "C" unsigned imagery_sift_version() noexcept {
    return CV_VERSION_MAJOR*10000 + CV_VERSION_MINOR*100 + CV_VERSION_REVISION;
}

// Borrow validated, contiguous caller buffers synchronously; never retain them.
// No C++ exception crosses C ABI. Limits cover bridge output, not native pyramids.
extern "C" int imagery_sift_extract(const unsigned char* pixels, int width, int height,
    std::size_t capacity, ImageryKeypoint* output, float* descriptors,
    std::size_t* written) noexcept {
    if (!pixels || !output || !descriptors || !written || width<8 || height<8 ||
        width>16384 || height>16384 || !capacity || capacity>4096) return 1;
    *written=0;
    try {
        const cv::Mat input(height,width,CV_8UC1,const_cast<unsigned char*>(pixels));
        auto detector=cv::SIFT::create(static_cast<int>(capacity),3,.04,10,1.6);
        std::vector<cv::KeyPoint> points;
        cv::Mat values;
        detector->detectAndCompute(input,cv::noArray(),points,values);
        if (points.empty()) return 0;
        if (values.type()!=CV_32F || values.cols!=128 ||
            values.rows!=static_cast<int>(points.size())) return 2;
        std::vector<std::size_t> order(points.size());
        for(std::size_t i=0;i<order.size();++i)order[i]=i;
        // All tie keys explicit. Native exact duplicates remain identical descriptors.
        std::stable_sort(order.begin(),order.end(),[&](std::size_t a,std::size_t b){
            const auto &x=points[a],&y=points[b];
            if(x.response!=y.response)return x.response>y.response;
            if(x.pt.y!=y.pt.y)return x.pt.y<y.pt.y;
            if(x.pt.x!=y.pt.x)return x.pt.x<y.pt.x;
            if(x.size!=y.size)return x.size<y.size;
            return x.angle<y.angle;
        });
        const auto count=std::min(capacity,order.size());
        constexpr double pi=3.14159265358979323846;
        for(std::size_t i=0;i<count;++i){
            const auto row=order[i]; const auto &p=points[row];
            output[i]={p.pt.x,p.pt.y,p.size*.5,p.angle*pi/180.,p.response};
            // OpenCV uses scaled/rounded SIFT bins. Publish explicit unit-L2 floats.
            const float* d=values.ptr<float>(static_cast<int>(row));
            double norm=0;for(int k=0;k<128;++k)norm+=double(d[k])*d[k];
            if(!std::isfinite(norm)||norm<=0)return 2;
            norm=std::sqrt(norm);
            for(int k=0;k<128;++k)descriptors[i*128+k]=float(d[k]/norm);
        }
        *written=count;return 0;
    }catch(const std::bad_alloc&){return 3;}
     catch(const cv::Exception&){return 2;}
     catch(...){return 2;}
}
