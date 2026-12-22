#include "bg_job.h"
#include "bg_order.h"

namespace bg_order {
bool available() { return supported(); }

bool pair_search(const uint8_t* dist, uint16_t* out) {
    constexpr int beam = 4;
    return layer(dist, out, beam) &&
           layer(dist + 4096*4096, out + 4096, beam);
}
}
