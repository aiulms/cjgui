#pragma once

#include "cjgui_linux_scene_geometry.h"
#include "cjgui_linux_vector_hit.h"

// 三角形输出：坐标已按接受节点矩形映射到节点本地像素，颜色取自填充或描边。
// 顶点提交与裁切留在场景绘制侧，几何计算不直接依赖构建器。
typedef void (*CjguiLinuxVectorTriangleSink)(void *context, const CjguiLinuxPoint2D local[3],
                                             double red, double green, double blue, double alpha);

// CPU 三角形化：填充三角形与描边段/连接/端帽先在 viewBox 空间生成，再按接受
// 矩形映射，非均匀缩放同样拉伸描边。连接语义与
// native/cjgui_macos_vector_geometry.m 相同：ROUND 弧段、MITER 外侧交点
// （超过 4 倍半线宽回退为斜切）、其余按 BEVEL。
__attribute__((visibility("hidden")))
void cjgui_linux_vector_paint_graphic(const CjguiLinuxVectorGeometry *geometry,
                                      double left, double top, double width, double height,
                                      CjguiLinuxVectorTriangleSink sink, void *context);
