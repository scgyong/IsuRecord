#include "ScorePanel.h"
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <vector>

// Only the input crop, playback range and export framing are fixture-specific.
// Tracking and temporal correction receive just one RGBA frame at a time.
int main(int argc, char **argv) {
    if (argc != 4) return 2;
    bool rex = !std::strcmp(argv[1],"rex");
    int w = rex ? 856 : 1536, h = rex ? 190 : 406;
    int height = rex ? 200 : 260;
    FILE *stabilized=std::fopen(argv[2],"wb"), *corrected=std::fopen(argv[3],"wb");
    auto panel=scorePanelCreate(w,h,rex);
    if (!panel || !stabilized || !corrected) return 2;
    std::vector<uint8_t> src(w*h*4), aligned(src.size()), fused(src.size()), pixels(1000*height*3);
    auto write = [&](const std::vector<uint8_t> &frame, FILE *file) {
        for (int j=0;j<height;++j) for (int i=0;i<1000;++i) {
            double u=i/999., v=j/double(height-1);
            double x=rex ? 193+466*u+2*v : 329+1000*u;
            double y=rex ? 91-33*u+98*v+5*(1-2*v)*std::pow(2*u-1,2)
                         : 72-18*u+257*v;
            int ix=int(x), iy=int(y);
            double dx=x-ix, dy=y-iy;
            for (int c=0;c<3;++c) {
                auto p=frame.data()+4*(iy*w+ix)+c;
                double top=p[0]*(1-dx)+p[4]*dx, bottom=p[4*w]*(1-dx)+p[4*w+4]*dx;
                pixels[3*(j*1000+i)+c]=uint8_t(top*(1-dy)+bottom*dy+.5);
            }
        }
        return std::fwrite(pixels.data(),1,pixels.size(),file)==pixels.size();
    };
    int index=0;
    using Clock=std::chrono::steady_clock;
    while (std::fread(src.data(),1,src.size(),stdin)==src.size()) {
        auto start=Clock::now();
        int count=scorePanelPush(panel,src.data(),w*4,aligned.data(),fused.data());
        double ms=std::chrono::duration<double,std::milli>(Clock::now()-start).count();
        std::printf("%d %d %.3f\n",index++,count,ms);
        if (count<0 || !write(aligned,stabilized) || !write(fused,corrected)) return 1;
    }
    scorePanelDestroy(panel);
    if (std::fclose(stabilized) || std::fclose(corrected) || std::ferror(stdin)) return 1;
    return index > 0 ? 0 : 1;
}
