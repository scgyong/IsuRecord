// Test the same capture, stabilization and recognition code as the apps.
// Input is RGBA from the requested clips. Only the fixture runner knows their scores.
#include "ScorePanel.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
using Bytes=std::vector<uint8_t>;
constexpr int W=800,H=320;
struct Pose {float scale, angle, depth;};
struct Test {
    bool rex;
    int width, height;
    std::vector<Bytes> frames;
    void project(int index, Pose pose, Bytes &dst) const {
        const auto &src=frames[index];
        float angle=(pose.angle+.45f*std::sin(index*.26f))*.017453293f;
        float c=std::cos(angle),s=std::sin(angle);
        float scale=W*pose.scale/1000.f;
        float cx=rex?500:829,cy=rex?100:191;
        float tx=W*.5f+3*std::sin(index*.23f),ty=H*.5f+2*std::cos(index*.31f);
        for (int y=0;y<H;++y) for (int x=0;x<W;++x){
            float dx=(x-tx)/scale,dy=(y-ty)/scale;
            float u=dx*c+dy*s,v=dy*c-dx*s;
            float d=1-pose.depth*u/500;
            u=cx+u/d; v=cy+v/d;
            uint8_t *p=&dst[4*(y*W+x)];
            if(u<0||u>=width-1||v<0||v>=height-1){p[0]=p[1]=p[2]=6;p[3]=255;continue;}
            int i=int(u), j=int(v);
            float a=u-i,b=v-j;
            auto q=&src[4*(j*width+i)];
            for (int k=0;k<3;k++){
                float top=q[k]*(1-a)+q[4+k]*a;
                float bottom=q[4*width+k]*(1-a)+q[4*width+4+k]*a;
                p[k]=uint8_t(top*(1-b)+bottom*b+.5f);
            }
            p[3]=255;
        }
    }
    bool run(Pose pose) const {
        auto panel=scorePanelCreate(W,H,rex);
        Bytes input(W*H*4),out(input.size());
        int warm=0, pass=0, before=0,after=0,wrong=0,missing[4]={},inBounds=1;
        int consecutive=0,maxBefore=0,maxAfter=0;
        for(int i=0;i<(int)frames.size();i++){
            project(i,pose,input);
            int count=scorePanelPush(panel,input.data(),W*4,nullptr,out.data());
            ScorePanelReading scores[4]={};
            if(count==scorePanelWindow)scorePanelRead(out.data(),W,H,W*4,rex,scores);
            int truth[]={rex?80:48,rex?369:270,rex?(i>=31?217:212):130,rex?334:151};
            bool ready=count==scorePanelWindow;
            bool target=i>=scorePanelWindow-1 && (!rex || i<31 || i>=31+scorePanelWindow-1);
            int all=0;
            for(int j=0;j<4;j++){
                int val=scores[j].rect.width?scores[j].units:-9999;
                if(target && ready){
                    if(val==-9999)missing[j]++;
                    else if(val!=truth[j])wrong++;
                }
                all+=val==truth[j];
                auto r=scores[j].rect;
                if(r.width && !(r.x>=0 && r.y>=0 && r.height>0 &&
                                r.x+r.width<=1.00001f && r.y+r.height<=1.00001f)) inBounds=0;
            }
            if(target&&ready)warm++;
            if(target&&all==4){
                ++pass;
                if(rex&&i>=43){after++;maxAfter=std::max(maxAfter,++consecutive);}
                else {before++;maxBefore=std::max(maxBefore,++consecutive);}
            }else consecutive=0;
        }
        // Report every miss. The regression check measures acquisition in each
        // time interval, including the changing far score on the REX display.
        bool ok=inBounds && maxBefore>=4 && (!rex || maxAfter>=4);
        printf("%s %2.0f%% %+3.0f° depth %+.2f  ready %2d  four correct %2d (%2d+%2d)  "
               "wrong seats %2d  missing seats %2d %2d %2d %2d  best run %d/%d  %s\n",
               rex?"REX  ":"China",pose.scale*100,pose.angle,pose.depth,warm,pass,before,after,
               wrong,missing[0],missing[1],missing[2],missing[3],maxBefore,maxAfter,ok?"PASS":"FAIL");
        fflush(stdout);
        scorePanelDestroy(panel);
        return ok;
    }
};
int main(int argc,char** argv){
    if(argc<2)return 1;
    bool rex=!strcmp(argv[1],"rex");
    Test fixture{rex,rex?1000:1536,rex?200:406,{}};
    Bytes b(fixture.width*fixture.height*4);
    while(fread(b.data(),1,b.size(),stdin)==b.size())fixture.frames.push_back(b);
    if(fixture.frames.size()!=(rex?53:66))return 2;
    bool ok=true;
    for(float scale:{.55f,.72f,.90f}){
        for(float angle:{0.f,12.f,-12.f}) ok &= fixture.run({scale,angle,0});
        ok &= fixture.run({scale,6,.14f});
        ok &= fixture.run({scale,-6,-.14f});
    }
    return ok ? 0 : 1;
}
