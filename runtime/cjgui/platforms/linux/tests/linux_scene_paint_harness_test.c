// White-box checks for paint geometry and emitted vertices. Compile this
// translation unit against the normal sidecar archive so its private
// dependencies have the same definitions as a normal application.
#include "../native/cjgui_linux_scene_paint.c"

static int failures = 0;

static void check(int condition, const char *name) {
    printf("HARNESS %s %s\n", condition ? "PASS" : "FAIL", name);
    if (!condition) failures += 1;
}

// Barycentric sample of the emitted triangle list at a device point. Returns
// 0 when no emitted triangle covers the point.
static int harness_sample_triangle_color(const CjguiLinuxVertexBuilder *builder,
                                         double x, double y,
                                         double *r, double *g, double *b) {
    for (uint32_t i = 0u; i + 2u < builder->count; i += 3u) {
        const CjguiLinuxGpuVertex *v0 = &builder->vertices[i];
        const CjguiLinuxGpuVertex *v1 = &builder->vertices[i + 1u];
        const CjguiLinuxGpuVertex *v2 = &builder->vertices[i + 2u];
        double denominator = (v1->y - v2->y) * (v0->x - v2->x) +
                             (v2->x - v1->x) * (v0->y - v2->y);
        if (fabs(denominator) < 1e-9) continue;
        double w0 = ((v1->y - v2->y) * (x - v2->x) + (v2->x - v1->x) * (y - v2->y)) / denominator;
        double w1 = ((v2->y - v0->y) * (x - v2->x) + (v0->x - v2->x) * (y - v2->y)) / denominator;
        double w2 = 1.0 - w0 - w1;
        if (w0 < -1e-6 || w1 < -1e-6 || w2 < -1e-6) continue;
        *r = w0 * v0->r + w1 * v1->r + w2 * v2->r;
        *g = w0 * v0->g + w1 * v1->g + w2 * v2->g;
        *b = w0 * v0->b + w1 * v1->b + w2 * v2->b;
        return 1;
    }
    return 0;
}

int main(void) {
    // Gradient: normalized coordinates must subtract the node origin, and the
    // piecewise ramp must be evaluated at non-midpoint stops. The same moved
    // gradient is checked at a local point whose old absolute normalization
    // would land on the last stop.
    {
        CjguiInternalRendererComposableNode gradient;
        memset(&gradient, 0, sizeof(gradient));
        gradient.gradientPresent = 1u;
        gradient.gradientStopCount = 3u;
        gradient.gradientStartX = 0.1;
        gradient.gradientStartY = 0.1;
        gradient.gradientEndX = 0.9;
        gradient.gradientEndY = 0.9;
        gradient.gradientStop0Position = 0.2;
        gradient.gradientStop0Red = 1.0;
        gradient.gradientStop0Alpha = 1.0;
        gradient.gradientStop1Position = 0.55;
        gradient.gradientStop1Green = 1.0;
        gradient.gradientStop1Alpha = 1.0;
        gradient.gradientStop2Position = 0.85;
        gradient.gradientStop2Blue = 1.0;
        gradient.gradientStop2Alpha = 1.0;
        double t = cjgui_linux_node_gradient_parameter(&gradient, 200.0, 100.0,
                                                       100.0, 50.0, 200.0, 100.0);
        check(fabs(t - 0.5) < 1e-9, "gradient_local_origin_parameter");
        double r = 0.0, g = 0.0, b = 0.0, a = 0.0;
        cjgui_linux_node_gradient_color_at(&gradient, 0.5, &r, &g, &b, &a);
        check(fabs(r - 0.142857142857) < 1e-6 && fabs(g - 0.857142857143) < 1e-6 &&
              fabs(b) < 1e-9 && fabs(a - 1.0) < 1e-9,
              "gradient_non_midpoint_three_stop");
        gradient.gradientStopCount = 4u;
        gradient.gradientStop0Position = 0.15;
        gradient.gradientStop1Position = 0.4;
        gradient.gradientStop1Green = 1.0;
        gradient.gradientStop2Position = 0.7;
        gradient.gradientStop2Blue = 1.0;
        gradient.gradientStop3Position = 0.95;
        gradient.gradientStop3Red = 1.0;
        gradient.gradientStop3Green = 1.0;
        gradient.gradientStop3Blue = 1.0;
        cjgui_linux_node_gradient_color_at(&gradient, 0.3, &r, &g, &b, &a);
        check(fabs(r - 0.4) < 1e-6 && fabs(g - 0.6) < 1e-6 && fabs(b) < 1e-6,
              "gradient_three_of_four_stops");
        cjgui_linux_node_gradient_color_at(&gradient, 0.8, &r, &g, &b, &a);
        check(fabs(r - 0.4) < 1e-6 && fabs(g - 0.4) < 1e-6 && fabs(b - 1.0) < 1e-6,
              "gradient_fourth_stop");
    }

    // A emitted gradient triangle must be split at every interior stop; the
    // sample at x=0.35 then interpolates exactly between the 0.2 and 0.5
    // stops, unlike a single corner-coloured triangle (which would be red).
    {
        CjguiInternalRendererComposableNode node;
        memset(&node, 0, sizeof(node));
        node.width = 100;
        node.height = 100;
        node.gradientPresent = 1u;
        node.gradientStopCount = 3u;
        node.gradientStartX = 0.0;
        node.gradientStartY = 0.0;
        node.gradientEndX = 1.0;
        node.gradientEndY = 0.0;
        node.gradientStop0Position = 0.2;
        node.gradientStop0Red = 1.0;
        node.gradientStop0Alpha = 1.0;
        node.gradientStop1Position = 0.5;
        node.gradientStop1Green = 1.0;
        node.gradientStop1Alpha = 1.0;
        node.gradientStop2Position = 0.8;
        node.gradientStop2Blue = 1.0;
        node.gradientStop2Alpha = 1.0;
        CjguiLinuxPaintTransform identity;
        memset(&identity, 0, sizeof(identity));
        CjguiLinuxPoint2D triangle[3] = { { 0.0, 0.0 }, { 100.0, 0.0 }, { 0.0, 100.0 } };
        CjguiLinuxClipAperture noClip;
        memset(&noClip, 0, sizeof(noClip));
        CjguiLinuxVertexBuilder builder;
        memset(&builder, 0, sizeof(builder));
        builder.desiredSlot = UINT32_MAX;
        cjgui_linux_builder_shape_triangle(&builder, &node, &identity, triangle, 1,
                                           0.0, 0.0, 100.0, 100.0, 0.0, 0.0, 0.0, 0.0,
                                           0.0, 0.0, 100.0, 100.0, &noClip);
        check(builder.count > 0u && builder.count % 3u == 0u, "gradient_triangle_emitted");
        int spansStop = 0;
        for (uint32_t i = 0u; i + 2u < builder.count; i += 3u) {
            double minT = 1e9, maxT = -1e9;
            for (uint32_t j = 0u; j < 3u; j += 1u) {
                double value = builder.vertices[i + j].x / 100.0;
                if (value < minT) minT = value;
                if (value > maxT) maxT = value;
            }
            const double stops[3] = { 0.2, 0.5, 0.8 };
            for (uint32_t j = 0u; j < 3u; j += 1u) {
                if (minT < stops[j] - 1e-6 && maxT > stops[j] + 1e-6) spansStop = 1;
            }
        }
        check(!spansStop, "gradient_triangles_split_at_stops");
        int found = 0;
        double interpolatedRed = 0.0, interpolatedGreen = 0.0, interpolatedBlue = 0.0;
        for (uint32_t i = 0u; i + 2u < builder.count; i += 3u) {
            const CjguiLinuxGpuVertex *v0 = &builder.vertices[i];
            const CjguiLinuxGpuVertex *v1 = &builder.vertices[i + 1u];
            const CjguiLinuxGpuVertex *v2 = &builder.vertices[i + 2u];
            double denominator = (v1->y - v2->y) * (v0->x - v2->x) +
                                 (v2->x - v1->x) * (v0->y - v2->y);
            if (fabs(denominator) < 1e-9) continue;
            double w0 = ((v1->y - v2->y) * (35.0 - v2->x) + (v2->x - v1->x) * (10.0 - v2->y)) /
                        denominator;
            double w1 = ((v2->y - v0->y) * (35.0 - v2->x) + (v0->x - v2->x) * (10.0 - v2->y)) /
                        denominator;
            double w2 = 1.0 - w0 - w1;
            if (w0 < -1e-6 || w1 < -1e-6 || w2 < -1e-6) continue;
            interpolatedRed = w0 * v0->r + w1 * v1->r + w2 * v2->r;
            interpolatedGreen = w0 * v0->g + w1 * v1->g + w2 * v2->g;
            interpolatedBlue = w0 * v0->b + w1 * v1->b + w2 * v2->b;
            found = 1;
            break;
        }
        check(found && fabs(interpolatedRed - 0.5) < 1e-4 &&
              fabs(interpolatedGreen - 0.5) < 1e-4 && fabs(interpolatedBlue) < 1e-4,
              "gradient_piecewise_interpolation_exact");
        cjgui_linux_builder_release(&builder);
    }

    // Starts/ends inside the node: the raw spatial parameter must stay
    // unclamped so the flat end sections survive, and only the middle ramps.
    {
        CjguiInternalRendererComposableNode node;
        memset(&node, 0, sizeof(node));
        node.width = 100;
        node.height = 100;
        node.gradientPresent = 1u;
        node.gradientStopCount = 2u;
        node.gradientStartX = 0.25;
        node.gradientStartY = 0.0;
        node.gradientEndX = 0.75;
        node.gradientEndY = 0.0;
        node.gradientStop0Position = 0.0;
        node.gradientStop0Red = 1.0;
        node.gradientStop0Alpha = 1.0;
        node.gradientStop1Position = 1.0;
        node.gradientStop1Green = 1.0;
        node.gradientStop1Alpha = 1.0;
        double tStart = cjgui_linux_node_gradient_parameter(&node, 0.0, 50.0, 0.0, 0.0, 100.0, 100.0);
        double tEnd = cjgui_linux_node_gradient_parameter(&node, 100.0, 50.0, 0.0, 0.0, 100.0, 100.0);
        check(fabs(tStart + 0.5) < 1e-9 && fabs(tEnd - 1.5) < 1e-9,
              "gradient_parameter_not_clamped");
        CjguiLinuxPaintTransform identity;
        memset(&identity, 0, sizeof(identity));
        CjguiLinuxClipAperture noClip;
        memset(&noClip, 0, sizeof(noClip));
        CjguiLinuxVertexBuilder builder;
        memset(&builder, 0, sizeof(builder));
        builder.desiredSlot = UINT32_MAX;
        CjguiLinuxPoint2D triA[3] = { { 0.0, 0.0 }, { 100.0, 0.0 }, { 0.0, 100.0 } };
        CjguiLinuxPoint2D triB[3] = { { 100.0, 0.0 }, { 100.0, 100.0 }, { 0.0, 100.0 } };
        cjgui_linux_builder_shape_triangle(&builder, &node, &identity, triA, 1,
                                           0.0, 0.0, 100.0, 100.0, 0.0, 0.0, 0.0, 0.0,
                                           0.0, 0.0, 100.0, 100.0, &noClip);
        cjgui_linux_builder_shape_triangle(&builder, &node, &identity, triB, 1,
                                           0.0, 0.0, 100.0, 100.0, 0.0, 0.0, 0.0, 0.0,
                                           0.0, 0.0, 100.0, 100.0, &noClip);
        double r = -1.0, g = -1.0, b = -1.0;
        int gotStart = harness_sample_triangle_color(&builder, 5.0, 1.0, &r, &g, &b);
        check(gotStart && fabs(r - 1.0) < 1e-5 && fabs(g) < 1e-5,
              "gradient_left_end_flat");
        int gotBoundary = harness_sample_triangle_color(&builder, 25.0, 1.0, &r, &g, &b);
        check(gotBoundary && fabs(r - 1.0) < 1e-5 && fabs(g) < 1e-5,
              "gradient_left_boundary_flat");
        int gotMiddle = harness_sample_triangle_color(&builder, 50.0, 1.0, &r, &g, &b);
        check(gotMiddle && fabs(r - 0.5) < 1e-5 && fabs(g - 0.5) < 1e-5,
              "gradient_middle_ramp");
        int gotEndBoundary = harness_sample_triangle_color(&builder, 75.0, 1.0, &r, &g, &b);
        check(gotEndBoundary && fabs(r) < 1e-5 && fabs(g - 1.0) < 1e-5,
              "gradient_right_boundary_flat");
        int gotEnd = harness_sample_triangle_color(&builder, 95.0, 1.0, &r, &g, &b);
        check(gotEnd && fabs(r) < 1e-5 && fabs(g - 1.0) < 1e-5,
              "gradient_right_end_flat");
        cjgui_linux_builder_release(&builder);
    }

    // Radius smaller than stroke width: the inner rectangle (four points) must
    // be expanded to the outer ring's 32 phases, or the whole border vanishes.
    {
        CjguiInternalRendererComposableNode border;
        memset(&border, 0, sizeof(border));
        border.width = 100;
        border.height = 100;
        border.cornerRadius = 2.0;
        border.borderWidth = 8u;
        border.borderAlpha = 1.0;
        CjguiLinuxPaintTransform identity;
        memset(&identity, 0, sizeof(identity));
        CjguiLinuxClipAperture noClip;
        memset(&noClip, 0, sizeof(noClip));
        CjguiLinuxVertexBuilder builder;
        memset(&builder, 0, sizeof(builder));
        builder.desiredSlot = UINT32_MAX;
        cjgui_linux_builder_rounded_border(&builder, &border, &identity, 0.0, 0.0,
                                           100.0, 100.0, 8.0, 0.0, 0.0, 100.0, 100.0,
                                           &noClip);
        check(builder.count == 4u * CJGUI_LINUX_RADIUS_SEGMENTS * 2u * 3u,
              "rounded_border_thick_radius_ring_kept");
        cjgui_linux_builder_release(&builder);
    }

    // Empty rounded intersection is not an absent clip: it must stop paint,
    // while a node with no rounded ancestor stays drawable.
    {
        CjguiLinuxNodeSlot clip;
        memset(&clip, 0, sizeof(clip));
        clip.node.clipX = 0;
        clip.node.clipY = 0;
        clip.node.clipWidth = 10;
        clip.node.clipHeight = 10;
        clip.node.clipCornerRadius = 5.0;
        CjguiLinuxClipAperture aperture;
        int painted = cjgui_linux_slot_clip_aperture(&clip, 1.0, 20.0, 20.0, 30.0, 30.0,
                                                     &aperture);
        check(painted == 0 && aperture.empty == 1 && aperture.active == 0,
              "rounded_clip_empty_is_terminal");
        clip.node.clipCornerRadius = 0.0;
        painted = cjgui_linux_slot_clip_aperture(&clip, 1.0, 20.0, 20.0, 30.0, 30.0,
                                                 &aperture);
        check(painted == 0 && aperture.empty == 0 && aperture.active == 0,
              "rounded_clip_absent_is_not_empty");
    }

    printf("HARNESS RESULT %s failures=%d\n", failures == 0 ? "PASS" : "FAIL", failures);
    return failures == 0 ? 0 : 1;
}
