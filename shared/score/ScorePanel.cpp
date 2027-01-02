#include "ScorePanel.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace {
using Bytes = std::vector<uint8_t>;
constexpr int radius = 8;
constexpr int window = scorePanelWindow;

struct Point { float x, y; };
struct Match { Point p, q; };
struct Warp {
    float a = 1, b = 0, c = 0, d = 1, tx = 0, ty = 0;
    float bend = 0;
    Point map(Point p) const {
        return {(a+bend*p.x)*p.x + b*p.y + tx, c*p.x + d*p.y + ty};
    }
    float error(const Match &m) const {
        Point t = map(m.p);
        float x = t.x - m.q.x, y = t.y - m.q.y;
        return x*x + y*y;
    }
};

// Reject collinear samples and implausible changes of scale or angle. The
// reference is renewed rather than continuing to combine unrelated panels.
bool fit(const Match *matches, int count, Warp &t) {
    t = {};
    double x = 0, y = 0, u = 0, v = 0;
    for (int i = 0; i < count; ++i) {
        x += matches[i].p.x; y += matches[i].p.y;
        u += matches[i].q.x; v += matches[i].q.y;
    }
    x /= count; y /= count; u /= count; v /= count;
    double xx = 0, xy = 0, yy = 0, xu = 0, xv = 0, yu = 0, yv = 0;
    for (int i = 0; i < count; ++i) {
        const auto &m = matches[i];
        double px = m.p.x-x, py = m.p.y-y;
        xx += px*px; xy += px*py; yy += py*py;
        xu += px*(m.q.x-u); xv += px*(m.q.y-v);
        yu += py*(m.q.x-u); yv += py*(m.q.y-v);
    }
    double det = xx*yy-xy*xy;
    if (det < 64*(xx+yy+1)) return false;
    t.a = (xu*yy-yu*xy)/det; t.b = (yu*xx-xu*xy)/det;
    t.c = (xv*yy-yv*xy)/det; t.d = (yv*xx-xv*xy)/det;
    t.tx = u-t.a*x-t.b*y; t.ty = v-t.c*x-t.d*y;
    // On long panels the two ends can move in opposite directions relative
    // to the centre. Fit a small quadratic residual orthogonal to x, y and 1.
    if (count >= 10) {
        double xxx=0, xxy=0;
        for (int i=0; i<count; ++i) {
            double px=matches[i].p.x-x;
            xxx += px*px*px;
            xxy += px*px*(matches[i].p.y-y);
        }
        double a=(xxx*yy-xxy*xy)/det, b=(xxy*xx-xxx*xy)/det;
        double num=0, den=0;
        for (int i=0; i<count; ++i) {
            const auto &m=matches[i];
            double px=m.p.x-x;
            double r=px*px-xx/count-a*px-b*(m.p.y-y);
            num += r*(m.q.x-t.map(m.p).x);
            den += r*r;
        }
        if (den>0.1*xx*xx/count && std::abs(num)<0.00006*den) {
            t.bend=num/den;
            t.a -= t.bend*(2*x+a);
            t.b -= t.bend*b;
            t.tx += t.bend*(x*x-xx/count+a*x+b*y);
        }
    }
    return std::abs(t.a-1)<.18 && std::abs(t.d-1)<.18 &&
           std::abs(t.b)<.16 && std::abs(t.c)<.16;
}

// A similarity transform also works when the only reliable matches lie on
// one row. With enough corners we still prefer the more flexible affine fit.
bool fitSimilarity(const Match *matches, int count, Warp &t) {
    float x=0,y=0,u=0,v=0;
    for(int i=0;i<count;++i){
        x+=matches[i].p.x; y+=matches[i].p.y;
        u+=matches[i].q.x; v+=matches[i].q.y;
    }
    x/=count; y/=count; u/=count; v/=count;
    float length=0,a=0,b=0;
    for(int i=0;i<count;++i){
        float dx=matches[i].p.x-x,dy=matches[i].p.y-y;
        float du=matches[i].q.x-u,dv=matches[i].q.y-v;
        a+=dx*du+dy*dv; b+=dx*dv-dy*du;
        length+=dx*dx+dy*dy;
    }
    if(length<400)return false;
    a/=length;b/=length;
    if(std::abs(a-1)>.13f||std::abs(b)>.16f)return false;
    t={a,-b,b,a,u-a*x+b*y,v-b*x-a*y};
    return true;
}

bool consensus(const std::vector<Match> &matches, Warp &result) {
    int n = int(matches.size());
    if (n < 4) return false;
    float best = 0;
    bool uniform=false;
    for (int i=0;i<n-1;++i) for(int j=i+1;j<n;++j){
        Match pair[]={matches[i],matches[j]};
        Warp t;
        if (!fitSimilarity(pair,2,t)) continue;
        float score=0;
        for(const auto &m:matches)score+=std::max(0.f,4.f-t.error(m));
        score*=.85f;
        if(score>best){best=score;result=t;uniform=true;}
    }
    // At most 40 correspondences. Trying all triples is deterministic and cheap.
    for (int i=0; i<n-2; ++i) for (int j=i+1; j<n-1; ++j) for (int k=j+1; k<n; ++k) {
        Match triple[] = {matches[i], matches[j], matches[k]};
        Warp t;
        if (!fit(triple, 3, t)) continue;
        // Prevent a few repeated LED segments from shearing the far edge
        // into the adjacent digit.
        if (std::abs(t.b+t.c)+std::abs(t.a-t.d)>.075f) continue;
        float score = 0;
        for (const auto &m : matches) score += std::max(0.f, 4.f-t.error(m));
        if (score > best) { best = score; result = t; uniform=false; }
    }
    if (!best) return false;
    std::vector<Match> good;
    for (float limit : {4.f, 16.f, 4.f, 2.25f}) {
        good.clear();
        for (const auto &m : matches) if (result.error(m) < limit) good.push_back(m);
        if (good.size() < 4 || int(good.size())*3 < n ||
            !(uniform ? fitSimilarity : fit)(good.data(), int(good.size()), result)) return false;
    }
    return true;
}

struct Tracker {
    int w, h;
    Bytes reference, gray;
    std::vector<Point> features;
    Warp motion;

    Tracker(int width, int height) : w(width), h(height), gray(w*h) {}

    // Seek corners in a grid so an isolated high-contrast logo cannot dominate.
    void acquire() {
        features.clear();
        motion = {};
        reference = gray;
        // Keep cells roughly 3:2. Tall cells on a wider camera crop can
        // suppress the printed details between the top and bottom panel edges.
        constexpr int columns = 8;
        int rows = std::clamp(int(std::round(1.5 * columns * h / w)), 3, 5);
        for (int row=0; row<rows; ++row) for (int col=0; col<columns; ++col) {
            float best = 2500;
            Point p{};
            for (int y=std::max(radius,row*h/rows); y<std::min(h-radius,(row+1)*h/rows); y+=4)
                for (int x=std::max(radius,col*w/columns); x<std::min(w-radius,(col+1)*w/columns); x+=4) {
                    int xx=0, xy=0, yy=0;
                    for (int j=-4; j<=4; j+=2) for (int i=-4; i<=4; i+=2) {
                        auto q = &gray[(y+j)*w+x+i];
                        int dx = q[1]-q[-1], dy = q[w]-q[-w];
                        xx+=dx*dx; yy+=dy*dy; xy+=dx*dy;
                    }
                    float score = (float(xx)*yy-float(xy)*xy)/(xx+yy+1);

                    if (score > best) { best=score; p={float(x),float(y)}; }
                }
            if (best > 2500) features.push_back(p);
        }
    }

    // Zero-mean normalized correlation, independent of exposure changes.
    float correlation(Point ref, int x, int y, int step) const {
        if (x<radius || y<radius || x>=w-radius || y>=h-radius) return -1;
        const auto *a = reference.data()+int(ref.y)*w+int(ref.x);
        const auto *b = gray.data()+y*w+x;
        int s=0, t=0, ss=0, tt=0, st=0, n=0;
        for (int j=-radius; j<=radius; j+=step) for (int i=-radius; i<=radius; i+=step) {
            int u=a[j*w+i], v=b[j*w+i];
            s+=u; t+=v; ss+=u*u; tt+=v*v; st+=u*v; ++n;
        }
        double v1=double(ss)*n-double(s)*s, v2=double(tt)*n-double(t)*t;
        return float((double(st)*n-double(s)*t)/std::sqrt(v1*v2+1));
    }

    // With few printed features, a repeated segment can look like the best
    // corner match. Check how much of the current red light falls on recently
    // lit pixels under each transform before accepting a large movement.
    int overlap(const uint8_t *src,int stride,const std::vector<uint16_t> &recent,
                const Warp &warp) const {
        int total=0;
        for (int y=h/8;y<h*7/8;y+=2) for (int x=0;x<w;x+=2) {
            if (!(recent[y*w+x]&127)) continue;
            Point q=warp.map({float(x),float(y)});
            int i=int(q.x+.5f), j=int(q.y+.5f);
            if (i<0 || i>=w || j<0 || j>=h) continue;
            auto pixel=src+j*stride+4*i;
            total+=std::max(0,pixel[0]-std::max(pixel[1],pixel[2])-36);
        }
        return total;
    }

    bool track(const uint8_t *src,int stride,const std::vector<uint16_t> *recent) {
        std::vector<Match> matches;
        for (Point p : features) {
            Point q = motion.map(p);
            int x = int(std::round(q.x)), y = int(std::round(q.y));
            float best = -1;
            for (int step : {2,1}) {
                int cx=x, cy=y, range=step==2 ? 16 : 2;
                best = -1;
                for (int j=cy-range; j<=cy+range; j+=step)
                    for (int i=cx-range; i<=cx+range; i+=step) {
                        float s = correlation(p,i,j,step);
                        if (s>best) { best=s; x=i; y=j; }
                    }
            }
            if (best<.72f || x<=radius || y<=radius || x>=w-radius-1 || y>=h-radius-1) continue;
            auto subpixel = [&](int dx,int dy) {
                float a=correlation(p,x-dx,y-dy,1), b=correlation(p,x+dx,y+dy,1);
                return std::clamp((b-a)/std::max(.0001f,4*best-2*a-2*b),-.5f,.5f);
            };
            matches.push_back({p,{x+subpixel(1,0),y+subpixel(0,1)}});
        }
        Warp next;
        if (matches.size()*3 < features.size() || !consensus(matches,next)) return false;
        Point center{w*.5f,h*.5f}, t=next.map(center);
        if (std::abs(t.x-center.x)>w*.16f || std::abs(t.y-center.y)>h*.35f) return false;
        // Don't mix widely separated panel images when the camera jumps.
        float jump=0;
        for (float x : {w*.15f,w*.85f}) {
            Point q{x,h*.5f};
            Point a=next.map(q), b=motion.map(q);
            jump=std::max(jump,std::hypot(a.x-b.x,a.y-b.y));
        }
        if (recent && jump>2.f) {
            int previous=overlap(src,stride,*recent,motion);
            if (previous>1500 && previous>1.12f*overlap(src,stride,*recent,next)) return true;
        }
        if (jump>w*.018f) return false;
        motion=next;
        return true;
    }
};

struct PanelBackground {
    int blueCast=0;
    int green=0;
};

// A blue reflection can cover just one end of the glass, or part of a digit.
// Sample the unlit background down each column, excluding warm LED pixels.
std::vector<PanelBackground> panelBackground(const uint8_t *src,int w,int h,int stride) {
    std::vector<PanelBackground> columns(w);
    for (int x=0;x<w;++x) {
        int blue=0,green=0,count=0;
        for (int y=h/6;y<h*5/6;y+=4) {
            auto p=src+size_t(y)*stride+4*x;
            if (p[2]<=p[0]) continue;
            blue+=p[2];
            green+=p[1];
            ++count;
        }
        // Require background in at least a third of the samples and allow
        // for the slight blue tint of an unlit display.
        if (count>=h/18)
            columns[x]={std::clamp((blue-green)/count-12,0,64),std::min(144,green/count)};
    }
    // A vertical LED stroke can hide the background directly underneath it.
    // Borrow the strongest nearby estimate within roughly one stroke width.
    auto background=columns;
    int reach=std::max(1,h/45);
    for (int x=0;x<w;++x)
        for (int i=std::max(0,x-reach);i<=std::min(w-1,x+reach);++i)
            if (columns[i].blueCast>background[x].blueCast) background[x]=columns[i];
    return background;
}

// Compensate only in columns where unlit pixels show a blue reflection.
// Pink REX segments can have B >= R but still stand out strongly in R - G.
// Bound the boost by both that contrast and the local strength of the cast.
int rexContrast(const uint8_t *pixel,int red,int cast) {
    if (!cast) return red;
    int contrast=pixel[0]-pixel[1];
    int reflected=std::min({3*contrast,contrast+cast,red+3*cast,255});
    return std::max(red,reflected);
}

void sample(const uint8_t *src, int stride, Point p, uint8_t *out) {
    int x=int(p.x), y=int(p.y);
    float dx=p.x-x, dy=p.y-y;
    auto a=src+y*stride+4*x;
    auto b=a+stride;
    for (int i=0;i<3;++i) {
        float l=a[i]+dx*(a[i+4]-a[i]), r=b[i]+dx*(b[i+4]-b[i]);
        out[i]=uint8_t(l+dy*(r-l)+.5f);
    }
    out[3]=255;
}
} // namespace

struct ScorePanel {
    Tracker tracker;
    bool rex, check=false;
    int count=0, slot=0;
    Bytes history[window];
    std::vector<uint16_t> redHistory;
    ScorePanel(int w,int h,bool isRex) : tracker(w,h), rex(isRex), redHistory(w*h) {}
};

ScorePanel *scorePanelCreate(int w,int h,int rex) {
    if (w<64 || h<48 || w>4096 || h>4096 || w*h>2097152) return nullptr;
    return new ScorePanel(w,h,rex!=0);
}

void scorePanelDestroy(ScorePanel *p) { delete p; }

int scorePanelPush(ScorePanel *p,const uint8_t *src,int stride,uint8_t *aligned,uint8_t *out) {
    if (!p || !src || !out || stride<4*p->tracker.w) return -1;
    auto &tracker=p->tracker;
    int w=tracker.w, h=tracker.h, green=0;
    for (int y=0;y<h;++y) for (int x=0;x<w;++x) {
        auto pixel=src+y*stride+x*4;
        // The dimmest channel suppresses time-varying red and green LEDs.
        tracker.gray[y*w+x]=std::min({pixel[0],pixel[1],pixel[2]});
        if (p->rex && x<w/3 && pixel[1]>std::max(pixel[0],pixel[2])+65) ++green;
    }
    bool check=green>std::max(10,w*h/10000);
    if (tracker.features.empty() || !tracker.track(src,stride,p->rex && p->count>=3 ? &p->redHistory : nullptr)) {
        tracker.acquire();
        p->count=0;
    }
    if (check!=p->check) {
        p->count=0;
        p->check=check;
    }
    if (p->count==0) {
        p->slot=0;
        std::fill(p->redHistory.begin(),p->redHistory.end(),0);
    }
    if (tracker.features.size()<4) {
        for (int y=0;y<h;++y) {
            if (aligned) std::memcpy(aligned+4*y*w,src+stride*y,4*w);
            std::memcpy(out+4*y*w,src+stride*y,4*w);
        }
        return 0;
    }

    std::vector<PanelBackground> background;
    if (p->rex) background=panelBackground(src,w,h,stride);
    auto &frame=p->history[p->slot];
    frame.resize(w*h*4);
    p->count=std::min(p->count+1,window);
    p->slot=(p->slot+1)%window;
    for (int y=0;y<h;++y) for (int x=0;x<w;++x) {
        int pos=4*(y*w+x);
        auto dst=frame.data()+pos;
        auto &recent=p->redHistory[pos/4];
        recent=(recent<<1)&((1<<window)-1);
        Point q=tracker.motion.map({float(x),float(y)});
        if (q.x<0 || q.y<0 || q.x>=w-1 || q.y>=h-1) {
            std::memset(dst,0,4);
            std::memset(out+pos,0,3);
            out[pos+3]=255;
            continue;
        }
        sample(src,stride,q,dst);
        // Keep the two strongest red observations, not independent RGB maxima.
        // A single reflection cannot burn a whole digit into the composite.
        // Yellow cores on the Chinese panel saturate R and G together. Rank
        // them above their darker pure-red halos, while rejecting green LEDs.
        int contrast=std::max(0,dst[0]-dst[2]);
        // Use the source column before warping. A pink stroke discarded
        // here would be missing from the composite between LED flashes.
        if (p->rex) contrast=rexContrast(dst,contrast,background[int(q.x)].blueCast);
        int red=std::max(0,contrast-12);
        dst[3]=dst[0]>=dst[1] && red>16 ? uint8_t((red+dst[0]+dst[1])/3) : 0;
        if (dst[3]) recent|=1;
        if (!recent) {
            std::memcpy(out+pos,dst,3);
            out[pos+3]=255;
            continue;
        }
        const uint8_t *first=dst, *second=nullptr;
        for (int k=0;k<p->count;++k) {
            auto s=p->history[k].data()+pos;
            if (s==dst) continue;
            if (s[3]>first[3]) { second=first; first=s; }
            else if (!second || s[3]>second[3]) second=s;
        }
        if (!second) second=first;
        // A display scanned by a second screen may light a stroke only once
        // per window. Preserve that peak when it is strongly chromatic.
        int alpha=std::min(64,(first[3]+second[3])/2);
        int peak = first[0] - std::max(first[1], first[2]);
        int boost = std::clamp(peak - 48, 0, std::min(40,alpha)) * (first[3]-second[3]) / std::max(1,int(first[3]));
        for (int c=0;c<3;++c)
            out[pos+c]=uint8_t(((128-2*alpha)*dst[c]+(alpha+boost)*first[c]+(alpha-boost)*second[c]+64)/128);
        out[pos+3]=255;
    }
    if (aligned) {
        std::memcpy(aligned,frame.data(),frame.size());
        for (int i=3;i<w*h*4;i+=4) aligned[i]=255;
    }
    return p->count;
}

// Search zones in the corrected strip, independent of camera orientation.
ScorePanelRect scorePanelGuide(int rex, int seat) {
    constexpr ScorePanelRect rexZones[] = {
        {.32f,.51f,.36f,.30f}, {.68f,.30f,.31f,.40f},
        {.32f,.19f,.36f,.32f}, {.01f,.30f,.31f,.40f}
    };
    // The right-hand score sits on the lower row, just below and to the
    // left of TOTAL SCORE. Keep that upper readout out of the seat search.
    constexpr ScorePanelRect chinaZones[] = {
        {.39f,.49f,.22f,.31f}, {.61f,.48f,.38f,.32f},
        {.34f,.14f,.32f,.35f}, {.01f,.37f,.33f,.43f}
    };
    if (seat<0 || seat>=4) return {};
    return (rex ? rexZones : chinaZones)[seat];
}

namespace {
struct Glyph {
    int left, top, right, bottom; // inclusive
    int width() const { return right-left+1; }
    int height() const { return bottom-top+1; }
    float midY() const { return (top+bottom+1)*.5f; }
    void include(int x,int y) {
        left=std::min(left,x); top=std::min(top,y);
        right=std::max(right,x); bottom=std::max(bottom,y);
    }
};

// Sample the seven strokes clockwise from the top, then the middle bar.
// A narrow 1 and the horizontal minus sign don't span a whole digit cell.
int digit(const Glyph &g, const Bytes &mask, int w,bool rex) {
    if (g.width()>g.height()*2) return -2;
    // A slightly defocused 1 can be nearly half as wide as it is tall.
    // Check its fill before testing seven strokes on the narrow box.
    if (g.width()<g.height()*(rex?.47f:.65f)) {
        int lit=0, horizontal=0;
        for(int y=g.top;y<=g.bottom;y++) {
            int row=0;
            for(int x=g.left;x<=g.right;x++) row+=mask[y*w+x]!=0;
            lit+=row;
            horizontal=std::max(horizontal,row);
        }
        if (horizontal<g.height()*(rex?.31f:.36f) || lit*10>=g.width()*g.height()*(rex?6:7)) return 1;
    }
    if (g.width()>g.height()*1.19f) return -1;
    // A 7's unlit left side can make the lower stroke look like a bottom bar.
    int lowerLeft=0;
    for (int y=g.top+g.height()/3;y<=g.bottom;++y)
        for (int x=g.left;x<g.left+g.width()/3;++x) lowerLeft += mask[y*w+x]!=0;
    if (lowerLeft<g.height()/3) return 7;
    constexpr Point taps[]={{.50,.10},{.82,.27},{.82,.73},{.50,.90},
                            {.18,.73},{.18,.27},{.50,.50}};
    int bits=0;
    for (int i=0; i<7; ++i) {
        int x=g.left+int(g.width()*(taps[i].x+(.5f-taps[i].y)*.14f));
        int y=g.top+int(g.height()*taps[i].y);
        int radius=std::max(1,g.height()/15), lit=0;
        for (int j=y-radius;j<=y+radius;++j) for (int k=x-radius;k<=x+radius;++k)
            if (k>=g.left && k<=g.right && j>=g.top && j<=g.bottom && mask[j*w+k]) ++lit;
        if (lit*3>=(2*radius+1)*(2*radius+1)) bits|=1<<i;
    }
    constexpr int digits[]={0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f};
    for (int i=0;i<10;++i) if (bits==digits[i]) return i;
    return -1;
}

// Each connected red component is a potential digit. Keep the mask intact
// for the segment probes and mark visited pixels with a second nonzero value.
std::vector<Glyph> components(Bytes &mask,int w,int h) {
    std::vector<Glyph> parts;
    std::vector<int> queue;
    for (int i=0;i<w*h;++i) {
        if (mask[i]!=1) continue;
        Glyph g{i%w,i/w,i%w,i/w};
        queue.clear();
        queue.push_back(i);
        mask[i]=2;
        for (size_t n=0;n<queue.size();++n) {
            int x=queue[n]%w, y=queue[n]/w;
            g.include(x,y);
            int gap=std::clamp(h/45,1,7);
            for (int j=std::max(0,y-gap); j<=std::min(h-1,y+gap); ++j) {
                for (int k=std::max(0,x-1); k<=std::min(w-1,x+1); ++k) {
                    if (k!=x && std::abs(j-y)>1) continue;
                    if (mask[j*w+k]!=1) continue;
                    queue.push_back(j*w+k);
                    mask[j*w+k]=2;
                }
            }
        }
        if (g.left==0 || g.right==w-1 || g.top==0 || g.bottom==h-1) continue;
        if (g.height()>h*.35f || g.width()>h*.3f || queue.size()<10) continue;
        if (g.height()>=std::max(9,h/23) || (g.width()>=h/25 && g.width()>2*g.height()))
            parts.push_back(g);
    }
    std::sort(parts.begin(),parts.end(),[](Glyph a,Glyph b){ return a.left<b.left; });
    return parts;
}

void readAtThreshold(Bytes mask,int threshold,int w,int h,bool rex,ScorePanelReading *out) {
    for (auto &v:mask) v=v>=threshold;
    auto parts=components(mask,w,h);
    if (parts.size()>64) return;
    bool taken[64]={};
    std::vector<ScorePanelReading> middle;
    for (size_t i=0;i<parts.size();++i) {
        if (taken[i]) continue;
        Glyph box=parts[i], last=box;
        int value=0, count=0;
        bool negative=false, valid=true;
        for (size_t j=i;j<parts.size();++j) {
            if (taken[j]) continue;
            const Glyph &g=parts[j];
            int height=std::max(g.height(),last.height());
            if (j!=i && (g.left<=last.right || g.left-last.right>height*(rex ? 1.45f : .9f)
                    || std::abs(last.midY()-g.midY())>height*.38f)) continue;
            taken[j]=true;
            last=g;
            box.include(g.left,g.top);
            box.include(g.right,g.bottom);
            int d=digit(g,mask,w,rex);
            if (d==-2 && j==i) { negative=true; continue; }
            if (d<0 || ++count>4) valid=false;
            if (valid) value=10*value+d;
        }
        if (!valid || !count || (rex && count+int(negative)!=4) || value>2099) continue;
        ScorePanelRect rect{float(box.left)/w,float(box.top)/h,float(box.width())/w,float(box.height())/h};
        float x=rect.x+.5f*rect.width, y=rect.y+.5f*rect.height;
        for (int seat=0;seat<4;++seat) {
            auto guide=scorePanelGuide(rex,seat);
            if (x<guide.x || x>=guide.x+guide.width || y<guide.y || y>=guide.y+guide.height) continue;
            if (seat==0 || seat==2) middle.push_back({rect,negative ? -value : value});
            if (rect.width>out[seat].rect.width) out[seat]={rect,negative ? -value : value};
            break;
        }
    }
    // Both middle scores can land on the same side of the strip's midpoint.
    // Their vertical order is stable even when the camera moves up or down.
    if (middle.size()==2) {
        auto top=middle[0], bottom=middle[1];
        if (top.rect.y>bottom.rect.y) std::swap(top,bottom);
        if (top.rect.y+top.rect.height*.8f<bottom.rect.y) {
            out[2]=top;
            out[0]=bottom;
        }
    }
}

void equalize(Bytes &mask,int w,int h,int peak){
    // Equalize the locally available red / gold contrast on both ends of a panel.
    std::vector<int> col(w);
    for(int y=h/6;y<h*5/6;y++) for(int x=0;x<w;x++){
        col[x]=std::max(col[x],int(mask[y*w+x]));
    }
    int radius=std::max(2,w/60);
    std::vector<float> gain(w);
    for(int x=0;x<w;x++){
        int local=*std::max_element(col.begin()+std::max(0,x-radius),col.begin()+std::min(w,x+radius+1));
        gain[x]=std::clamp(float(peak)/std::max(1,local),.88f,1.65f);
    }
    for(int y=0;y<h;y++)for(int x=0;x<w;x++)mask[y*w+x]=std::min(255,int(mask[y*w+x]*gain[x]+.5f));
}

// Locate the score groups before decoding. The two outer groups define a
// horizontal axis. Trim peripheral reflections and, on the Chinese display,
// stop at the gap separating a side score from the central pair. REX shows
// four cells per score, so a fixed fraction of lit pixels is more reliable.
Warp rectify(Bytes &mask, const Bytes &lights,int w,int h,int peak,bool rex) {
    int hist[4096]={}, total=0;
    int floor=peak*(rex?50:58)/100;
    for (int y=0;y<h;y++) for(int x=0;x<w;x++){
        if (lights[y*w+x]>=floor) {hist[x]++;total++;}
    }
    if(total<96)return {};
    Point sides[2]={};
    for(int i=0;i<2;i++){
        int count=0,trim=total/(rex?16:28);
        int last=0;
        for(int j=0;j<w && (!rex || count<total*.15f);j++){
            int x=i?w-1-j:j;
            if(!hist[x])continue;
            if(trim>=hist[x]){ trim-=hist[x];continue; }
            if (!rex && count>total/50 && j-last>w*.06f) break;
            last=j;
            trim=0;
            for(int y=0;y<h;y++)if(lights[y*w+x]>=floor){
                sides[i].x+=x;sides[i].y+=y;count++;
            }
        }
        if (count<12) return {};
        sides[i].x/=count;sides[i].y/=count;
    }
    float dx=sides[1].x-sides[0].x,dy=sides[1].y-sides[0].y;
    // On the Chinese panel both side scores are on the lower row.
    float x=(sides[0].x+sides[1].x)/2+(rex?0:dy*.107f);
    float y=(sides[0].y+sides[1].y)/2-(rex?0:dx*.107f);
    if(dx<.28f*w||std::abs(dy)>.65f*dx) return {};
    float scale=w*(rex?.55f:.52f);
    Warp pose;
    pose.a=pose.d=dx/scale;pose.b=-(pose.c=dy/scale);
    pose.tx=x-.5f*(pose.a*w+pose.b*h);
    pose.ty=y-.5f*(pose.c*w+pose.d*h);
    Bytes rectified(w*h);
    for(int j=0;j<h;j++)for(int i=0;i<w;i++){
        auto p=pose.map({float(i),float(j)});
        if(p.x<0||p.x>=w-1||p.y<0||p.y>=h-1)continue;
        int px=int(p.x),py=int(p.y);
        float fx=p.x-px,fy=p.y-py;
        auto q=&mask[py*w+px];
        float a=q[0]+fx*(q[1]-q[0]),b=q[w]+fx*(q[w+1]-q[w]);
        rectified[j*w+i]=uint8_t(a+fy*(b-a)+.5f);
    }
    mask.swap(rectified);
    return pose;
}
void unproject(ScorePanelRect &r,const Warp &pose,int w,int h){
    float left=1,top=1,right=0,bottom=0;
    for(float x:{r.x,r.x+r.width})for(float y:{r.y,r.y+r.height}){
        auto p=pose.map({x*w,y*h});
        left=std::min(left,p.x/w);right=std::max(right,p.x/w);
        top=std::min(top,p.y/h);bottom=std::max(bottom,p.y/h);
    }
    left=std::max(0.f,left); right=std::min(1.f,right);
    top=std::max(0.f,top); bottom=std::min(1.f,bottom);
    r={left,top,std::max(0.f,right-left),std::max(0.f,bottom-top)};
}
} // namespace

void scorePanelRead(const uint8_t *src,int w,int h,int stride,int rex,ScorePanelReading *out) {
    if (!out) return;
    std::fill_n(out,4,ScorePanelReading{});
    if (!src || w<64 || h<48 || w>4096 || h>4096 || w*h>2097152 || stride<w*4) return;
    Bytes mask(w*h),lights(w*h);
    auto background=panelBackground(src,w,h,stride);
    int histogram[256]={};
    for (int y=0; y<h; ++y) for (int x=0; x<w; ++x) {
        auto p=src+size_t(y)*stride+4*x;
        int red=p[0]>=p[1] ? std::max(0,p[0]-p[2]) : 0;
        // REX uses red LEDs. A yellow object just beyond the score must
        // not become a fifth digit. Chinese displays have yellow cores.
        if (rex) {
            if (2*(p[0]-p[1])<red) red=0;
            else red=rexContrast(p,red,background[x].blueCast);
        } else if (red) {
            auto bg=background[x];
            int gold=(red+3*std::clamp(p[1]-p[2],0,red))/4;
            // Under a blue cast, even a lit core can have G <= B. Look for
            // bright red and green relative to the background instead. Keep
            // red dominance to reject white labels, and reject dark red halos.
            int reflected=std::min({2*red, p[0]-bg.green-16, p[1]-bg.green+32, 5*bg.blueCast});
            red=std::max(gold,reflected);
        }
        mask[y*w+x]=uint8_t(red);
        // Restrict the REX pose estimate to the central band so peripheral
        // lights cannot steer the axis. All pixels remain available for OCR.
        if (!rex || (y>=h/5 && y<h*4/5)) {
            ++histogram[red];
            lights[y*w+x]=rex ? red : std::min(red,std::max(0,2*(p[1]-p[2]+background[x].blueCast)));
        }
    }
    // Use a bright percentile rather than a single hot pixel. The Chinese
    // display has bright yellow cores with a red halo between adjacent digits.
    int peak=255, target=std::max(8,w*h/500);
    while (peak>0 && (target-=histogram[peak])>0) --peak;
    if (peak<45) return;

    auto pose=rectify(mask,lights,w,h,peak,rex);
    if(!rex && peak<210)equalize(mask,w,h,peak);
    constexpr int rexLevels[]={63,56,48,72,50,38,78};
    constexpr int chinaLevels[]={52,42,38,62,32,47,57};
    const int *levels=rex ? rexLevels : chinaLevels;
    ScorePanelReading trials[7][4]{};
    for (int i=0;i<7;++i)
        readAtThreshold(mask,std::max(32,peak*levels[i]/100),w,h,rex,trials[i]);
    for (int seat=0;seat<4;++seat) {
        // A high threshold may drop a leading or trailing digit. Prefer full
        // width readings and count these trials as one camera observation.
        float widest=0;
        for(const auto &trial:trials) widest=std::max(widest,trial[seat].rect.width);
        int best=0;
        bool conflict=false;
        for (const auto &trial:trials) {
            const auto &r=trial[seat];
            if (!r.rect.width || r.rect.width < widest*.81f) continue;
            int votes=0;
            for (const auto &other:trials)
                if (other[seat].rect.width && other[seat].units==r.units) ++votes;
            if (votes>best) {
                best=votes;
                out[seat]=r;
                conflict=false;
            } else if (votes==best && out[seat].units!=r.units) {
                conflict=true;
            }
        }
        if (conflict) out[seat]={};
        if (out[seat].rect.width) unproject(out[seat].rect,pose,w,h);
    }
}
