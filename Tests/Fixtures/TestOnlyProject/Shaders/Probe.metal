#include <metal_stdlib>
using namespace metal;

kernel void appKernel(device float *data [[buffer(0)]], uint id [[thread_position_in_grid]]) {
    data[id] = 1.0;
}

kernel void sharedKernel(device float *data [[buffer(0)]], uint id [[thread_position_in_grid]]) {
    data[id] = 2.0;
}

kernel void testKernel(device float *data [[buffer(0)]], uint id [[thread_position_in_grid]]) {
    data[id] = 3.0;
}
