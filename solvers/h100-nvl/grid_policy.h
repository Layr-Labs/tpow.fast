// Modified from #208 on 2026-12-18 for the split-release selector.
#pragma once
namespace grid_policy {
inline bool prefer_split(const float (&ms)[2][4]) {
    for (int i=0;i<4;i+=2) {
        const float ref=ms[0][i]+ms[0][i+1], alt=ms[1][i]+ms[1][i+1];
        if (!(ref>0 && alt>0 && alt<0.99f*ref)) return false;
    }
    return true;
}
}
