#import "../cjgui_macos_vector_geometry.h"

#include <stdio.h>
#include <string.h>

static int failures;

#define CHECK(condition, label) do { \
    BOOL passed = (condition); \
    fprintf(stderr, "vector_asset case=%s result=%s\n", label, passed ? "PASS" : "FAIL"); \
    if (!passed) failures++; \
} while (0)

int main(void) {
    @autoreleasepool {
        CjguiInternalComposableVectorGeometry geometry = {0};
        NSString *value = @"cg1;3;120;80;3;2;3;0.92;0.12;0.18;0.82;0.10;0.68;0.94;1;60;40;34;24;1;60;40";
        CHECK(CjguiParseComposableVectorGeometry(value, &geometry), "bounded_ellipse_declaration");
        CJGuiInternalVectorAsset *cpu = CjguiPrepareComposableVectorAsset(geometry);
        CHECK(cpu && cpu.triangleByteCount > 0 && !cpu.vertexBuffer && cpu.vertexCount == 0,
              "cpu_geometry_starts_without_gpu_residency");
        CjguiInternalComposableVectorGeometry paint = geometry;
        paint.fillRed = 0.1;
        paint.strokeAlpha = 0.25;
        CHECK(CjguiComposableVectorAssetMatchesGeometry(cpu, paint), "paint_only_reuses_topology");
        paint.strokeWidth = 4;
        CHECK(!CjguiComposableVectorAssetMatchesGeometry(cpu, paint), "same_count_different_geometry_rejected");

        id<MTLDevice> device = MTLCreateSystemDefaultDevice();
        CHECK(device != nil, "real_metal_device");
        if (!device) return 1;
        CHECK(CjguiUploadComposableVectorAsset(cpu, nil) == nil && !cpu.vertexBuffer,
              "missing_device_keeps_cpu_generation");
        CJGuiInternalVectorAsset *gpu = CjguiUploadComposableVectorAsset(cpu, device);
        CHECK(gpu && gpu != cpu && gpu.vertexBuffer && !cpu.vertexBuffer,
              "gpu_upload_cannot_mutate_shared_cpu_generation");
        CHECK(gpu.vertexCount == 384 && gpu.vertexByteCount == 384 * 16 &&
              gpu.vertexBuffer.length == gpu.vertexByteCount && gpu.triangleByteCount == cpu.triangleByteCount,
              "unchanged_triangle_and_vertex_wire_size");
        CHECK(CjguiUploadComposableVectorAsset(gpu, device) == gpu, "resident_generation_reused");

        CJGuiInternalVectorAsset *successor = CjguiUploadComposableVectorAsset(CjguiPrepareComposableVectorAsset(paint), device);
        CHECK(successor && successor.vertexCount == gpu.vertexCount && successor.vertexBuffer != gpu.vertexBuffer,
              "replacement_gets_a_distinct_buffer_with_same_vertex_count");
        CHECK(gpu.vertexBuffer && successor.vertexBuffer && gpu.vertexBuffer.contents && successor.vertexBuffer.contents &&
              memcmp(gpu.vertexBuffer.contents, successor.vertexBuffer.contents, gpu.vertexByteCount) != 0 &&
              CjguiComposableVectorAssetMatchesGeometry(gpu, geometry) &&
              !CjguiComposableVectorAssetMatchesGeometry(gpu, paint),
              "older_residency_keeps_its_geometry_and_contents");
    }
    return failures ? 1 : 0;
}
