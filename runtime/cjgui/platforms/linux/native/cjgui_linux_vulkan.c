// runtime/cjgui/platforms/linux/native/cjgui_linux_vulkan.c
//
// Linux/Vulkan 绘制后端（窄平台实现）。契约见 cjgui_linux_vulkan.h。
//
// 本层只做"三角形 -> 像素 -> 屏幕"：instance / physical device / device / surface /
// swapchain / render pass / 管线 / 顶点缓冲 / 字形图集纹理 / present。不认识场景树，
// 不做布局、命中测试、文字整形。
//
// 与探针代码的关键区别（正式实现的前提）：
//
//  1. 在途帧固定 2，每个 slot 各自持有 command buffer / VkFence / image-available
//     信号量：这三者都在"该 slot 的 fence 收到信号并被重新武装"的同一时点回收。
//     present 等待的 render-finished 信号量按"交换链图像"分配（环长 = imageCount，
//     随交换链重建一起回收）：presentation engine 对它的 wait 要到该图像被重新
//     acquire 才算结束，若也按帧号复用，就可能在一个仍被交换链引用的 VkSemaphore
//     上再次 signal（VUID-vkQueueSubmit-pSignalSemaphores-00067 一类约束）。按图像
//     分配是唯一既复用又不与 present 生命期冲突的环形方案。
//
//  2. 图集上传：持久映射 staging + 每 slot 一个 fence 回收，fence 未回收才由 CPU
//     等待；上传自己提交并自带 pipeline barrier，帧中途不做 vkQueueWaitIdle /
//     vkDeviceWaitIdle。
//
//  3. 交换链生命周期显式：OUT_OF_DATE / SUBOPTIMAL 都触发以 oldSwapchain 重建；
//     新链（swapchain / imageView / framebuffer / present 信号量）建成后才销毁旧对象；
//     render pass 与管线在图集和 format 不变时跨重建存活（viewport/scissor 走
//     dynamic state，所以尺寸变化不需要新管线）。
//
//  4. 重建前只"排空队列"，不 vkDeviceWaitIdle：先等全部在途帧 fence，再提交一个空
//     command buffer 并用自持 fence 等它返回——队列序上早于它的 present 至此都已
//     执行完，旧链不再被引用。vkDeviceWaitIdle 只在销毁序列里调用一次。
//
// 线程约定：所有函数只在渲染会话所属线程调用，内部不加锁。
//
// 依赖：libvulkan + X11/xcb（含 VK_KHR_xcb_surface / VK_KHR_xlib_surface），
// 不引入任何外部 GUI 框架。

#define VK_USE_PLATFORM_XCB_KHR 1
#define VK_USE_PLATFORM_XLIB_KHR 1

#include "cjgui_linux_vulkan.h"
#include "cjgui_linux_vulkan_device.h"
#include "cjgui_linux_vulkan_pipeline.h"
#include "cjgui_linux_vulkan_upload.h"

#include <vulkan/vulkan.h>
#include <X11/Xlib.h>
#include <xcb/xcb.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <stdint.h>
#include <sys/mman.h>

// ---------------------------------------------------------------------------
// 编译期常量
// ---------------------------------------------------------------------------

#define CJGUI_VK_IN_FLIGHT 2u        // 在途帧数（契约要求固定 2）
#define CJGUI_VK_IMAGE_SLOTS CJGUI_LINUX_GPU_IMAGE_SLOTS
#define CJGUI_VK_IMAGE_DESCRIPTOR_SETS 64u
#define CJGUI_VK_VERTEX_MIN_BYTES (256u * 1024u)
#define CJGUI_VK_PUSH_BYTES 16u      // vec2 viewport + float textured + float pad

// 图集里保留给"实心几何白色纹素"的左上角方块（与 cjgui_linux_text.h 一致）。
#define CJGUI_VK_WHITE_TEXEL_SIDE 2

typedef struct CjguiVkPushConstants {
    float viewportWidth;   // 绘制区像素宽
    float viewportHeight;  // 绘制区像素高
    float textured;        // 1 = 采样图集，0 = 只用顶点色
    float pad;
} CjguiVkPushConstants;

typedef struct CjguiVkDrawRange {
    uint32_t firstVertex;
    uint32_t vertexCount;
    float textured;
    // VK_NULL_HANDLE = 字形图集或组离屏目标（按段类型解析）；否则为本 draw 专用的图片采样描述集。
    VkDescriptorSet descriptor;
    uint32_t imageSlot;    // UINT32_MAX = 非图片槽
    uint32_t sourceGroup;  // UINT32_MAX = 真实绘制；否则为被合成组的索引
    uint32_t passGroup;    // UINT32_MAX = 场景 pass；否则为绘制所在的组索引
} CjguiVkDrawRange;

// 组透明度离屏目标：每个在途 slot、每个嵌套层一份，尺寸与交换链一致。
// 同层目标在录制时按深度用于当前活跃组，后序兄弟组会重新清空复用。
typedef struct CjguiVkGroupTarget {
    VkImage image;
    VkDeviceMemory memory;
    VkImageView view;
    VkFramebuffer framebuffer;
    VkDescriptorSet descriptor;
    uint32_t width;
    uint32_t height;
    int valid;
} CjguiVkGroupTarget;

// 一个在途帧 slot：命令缓冲 / fence / image-available 信号量同一时点回收。
typedef struct CjguiVkFrame {
    VkCommandBuffer cmd;
    VkFence fence;
    VkSemaphore imageAvailable;
    int fencePending;              // 已提交且 fence 尚未回收
    int hasSubmitted;              // 本 slot 至少提交过一次
    uint64_t submittedSerial;      // 该次提交对应的 frameSerial
    int hasCompleted;              // submittedSerial 的 fence 已实际等到
    uint64_t completedSerial;      // 已由真实 fence 证明完成的提交序号

    VkBuffer vertexBuffer;         // host-visible，持久映射，按需增长
    VkDeviceMemory vertexMemory;
    void *vertexMapped;
    int vertexCoherent;
    VkDeviceSize vertexBytes;

    CjguiLinuxGpuVertex *cpuVerts; // 本帧 CPU 侧顶点（end_frame 时一次性写入）
    uint32_t cpuCapacity;
    uint32_t vertexCount;

    CjguiVkDrawRange *draws;       // 本帧绘制序列（按调用顺序）
    uint32_t drawCapacity;
    uint32_t drawCount;

    uint32_t *layerParents;        // 本帧组结构（按先序索引）
    uint32_t *layerDepths;         // 由父链推导的嵌套深度
    uint32_t layerCapacity;
    uint32_t layerCount;
} CjguiVkFrame;

// 一个已上传的图片纹理代。staging 在它自己的上传提交完成后即可单独释放；
// image/view/descriptor 要等最后一次实际绘制提交完成。旧代进入 retire 链后
// 只有上传与最后使用都有具体提交证明才释放。
typedef struct CjguiVkImageTexture {
    VkImage image;
    VkDeviceMemory memory;
    VkImageView view;
    VkDescriptorSet descriptor;
    VkBuffer staging;
    VkDeviceMemory stagingMemory;
    void *stagingMapped;
    VkDeviceSize stagingBytes;
    uint32_t width;
    uint32_t height;
    uint32_t uploadSlot;
    uint64_t uploadSerial;
    uint32_t lastUseSlot;
    uint64_t lastUseSerial;
    int hasLastUse;
    struct CjguiVkImageTexture *nextRetired;
} CjguiVkImageTexture;

typedef struct CjguiVkSwapchain {
    VkSwapchainKHR handle;
    VkFormat format;
    VkColorSpaceKHR colorSpace;
    VkPresentModeKHR presentMode;
    VkExtent2D extent;
    uint32_t imageCount;
    VkImage *images;
    VkImageView *views;
    VkFramebuffer *framebuffers;
    VkSemaphore *renderFinished;   // 每张图像一个（present 等待的那个）
} CjguiVkSwapchain;

struct CjguiLinuxGpu {
    CjguiLinuxWindow *window;

    VkInstance instance;
    VkSurfaceKHR surface;
    const char *surfaceKind;       // "xcb" / "xlib"（诊断用）

    VkPhysicalDevice physicalDevice;
    VkDevice device;
    VkQueue queue;
    uint32_t queueFamily;

    CjguiVkSwapchain swapchain;
    int swapchainUsable;

    VkRenderPass renderPass;
    // 同一批 attachment 的 LOAD 变体：分层绘制时场景 pass 会被子组打断，
    // 恢复时不能清屏。与 renderPass 兼容，管线可共用。
    VkRenderPass renderPassLoad;
    VkFormat renderPassFormat;
    VkPipelineLayout pipelineLayout;
    VkPipeline pipeline;
    int pipelineFormatValid;

    // effectGroup 有效组透明度：离屏目标 + 合成管线。
    VkRenderPass groupRenderPassClear;
    VkRenderPass groupRenderPassLoad;
    VkPipeline compositePipeline;
    VkDescriptorPool groupDescriptorPool;
    CjguiVkGroupTarget groupTargets[CJGUI_VK_IN_FLIGHT][CJGUI_LINUX_GPU_GROUP_LEVELS];

    VkDescriptorSetLayout descriptorSetLayout;
    VkDescriptorPool descriptorPool;
    VkDescriptorSet descriptorSets[CJGUI_VK_IN_FLIGHT];
    VkDescriptorPool imageDescriptorPool;

    CjguiVkImageTexture *imageSlots[CJGUI_VK_IMAGE_SLOTS];
    CjguiVkImageTexture *retiredImages;
    uint64_t imageRetireCount;
    uint64_t imageReclaimCount;
    uint64_t lastReclaimSerial;
    uint64_t imageStagingBytes;
    uint64_t imageStagingReleaseCount;

    VkSampler sampler;
    VkImage atlasImage;
    VkDeviceMemory atlasMemory;
    VkImageView atlasView;
    // 图集当前布局。所有上传都在同一条队列上按提交顺序转换，因此软件跟踪即可；
    // 第一次上传必须从 UNDEFINED 起转（不能假设它已经是 SHADER_READ_ONLY）。
    VkImageLayout atlasLayout;

    VkCommandPool commandPool;
    CjguiVkFrame frames[CJGUI_VK_IN_FLIGHT];
    CjguiVkUploadRing uploadRing;  // 图集与图片共享上传序号及 slot 生命周期

    VkCommandBuffer drainCmd;
    VkFence drainFence;

    uint32_t logicalWidth;
    uint32_t logicalHeight;
    double windowScale;

    uint64_t frameSerial;          // begin_frame 次数（用于 slot 轮转）
    uint64_t presentCount;         // 成功 vkQueuePresentKHR 次数（ABI trace 收尾报告）
    uint64_t frameIndex;           // 成功 present 的次数
    int frameActive;
    uint32_t currentSlot;
    uint32_t currentImage;
    float clearColor[4];
};

// CPU 顶点数组走带尾页保护的匿名映射，而不是 malloc：越过数据末端的写入会立刻
// SIGSEGV。这只证明当前布局下该次运行没有触发该保护，**不**证明原 malloc 布局
// 中的堆损坏已经归因：glibc 的 (!prev) 既可能来自本数组的重复释放/越界，也可能
// 来自相邻 chunk 的其它生命周期问题。brk 探针只排除了 top-chunk 裁剪，不能推出
// “数组本身无越界”。该映射暂按缓解措施保留，根因结论须由专门反例给出
// （2026-10-22）。
static void *cjgui_vk_vertex_map(size_t bytes)
{
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) page = 4096;
    size_t dataLen = ((bytes + (size_t)page - 1u) / (size_t)page) * (size_t)page;
    size_t total = dataLen + (size_t)page;
    void *base = mmap(NULL, total, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (base == MAP_FAILED) return NULL;
    // 数据末端紧贴保护页：向右对齐，任何越过 bytes 的写入都落在 PROT_NONE 上。
    void *data = (char *)base + (dataLen - bytes);
    if (mprotect((char *)base + dataLen, (size_t)page, PROT_NONE) != 0) {
        munmap(base, total);
        return NULL;
    }
    return data;
}

static void cjgui_vk_vertex_unmap(void *data, size_t bytes)
{
    if (data == NULL || bytes == 0u) return;
    long page = sysconf(_SC_PAGESIZE);
    if (page <= 0) page = 4096;
    size_t dataLen = ((bytes + (size_t)page - 1u) / (size_t)page) * (size_t)page;
    munmap((char *)data - (dataLen - bytes), dataLen + (size_t)page);
}

// ---------------------------------------------------------------------------
// 诊断 / 错误
// ---------------------------------------------------------------------------

static const char *cjgui_vk_result_name(VkResult r)
{
    switch (r) {
        case VK_SUCCESS: return "VK_SUCCESS";
        case VK_NOT_READY: return "VK_NOT_READY";
        case VK_TIMEOUT: return "VK_TIMEOUT";
        case VK_EVENT_SET: return "VK_EVENT_SET";
        case VK_EVENT_RESET: return "VK_EVENT_RESET";
        case VK_INCOMPLETE: return "VK_INCOMPLETE";
        case VK_ERROR_OUT_OF_HOST_MEMORY: return "VK_ERROR_OUT_OF_HOST_MEMORY";
        case VK_ERROR_OUT_OF_DEVICE_MEMORY: return "VK_ERROR_OUT_OF_DEVICE_MEMORY";
        case VK_ERROR_INITIALIZATION_FAILED: return "VK_ERROR_INITIALIZATION_FAILED";
        case VK_ERROR_DEVICE_LOST: return "VK_ERROR_DEVICE_LOST";
        case VK_ERROR_MEMORY_MAP_FAILED: return "VK_ERROR_MEMORY_MAP_FAILED";
        case VK_ERROR_LAYER_NOT_PRESENT: return "VK_ERROR_LAYER_NOT_PRESENT";
        case VK_ERROR_EXTENSION_NOT_PRESENT: return "VK_ERROR_EXTENSION_NOT_PRESENT";
        case VK_ERROR_FEATURE_NOT_PRESENT: return "VK_ERROR_FEATURE_NOT_PRESENT";
        case VK_ERROR_INCOMPATIBLE_DRIVER: return "VK_ERROR_INCOMPATIBLE_DRIVER";
        case VK_ERROR_TOO_MANY_OBJECTS: return "VK_ERROR_TOO_MANY_OBJECTS";
        case VK_ERROR_FORMAT_NOT_SUPPORTED: return "VK_ERROR_FORMAT_NOT_SUPPORTED";
        case VK_ERROR_SURFACE_LOST_KHR: return "VK_ERROR_SURFACE_LOST_KHR";
        case VK_ERROR_NATIVE_WINDOW_IN_USE_KHR: return "VK_ERROR_NATIVE_WINDOW_IN_USE_KHR";
        case VK_SUBOPTIMAL_KHR: return "VK_SUBOPTIMAL_KHR";
        case VK_ERROR_OUT_OF_DATE_KHR: return "VK_ERROR_OUT_OF_DATE_KHR";
        case VK_ERROR_INCOMPATIBLE_DISPLAY_KHR: return "VK_ERROR_INCOMPATIBLE_DISPLAY_KHR";
        case VK_ERROR_VALIDATION_FAILED_EXT: return "VK_ERROR_VALIDATION_FAILED_EXT";
        case VK_ERROR_UNKNOWN: return "VK_ERROR_UNKNOWN";
        default: return "VK_RESULT_OTHER";
    }
}

static const char *cjgui_vk_present_mode_name(VkPresentModeKHR m)
{
    switch (m) {
        case VK_PRESENT_MODE_IMMEDIATE_KHR: return "IMMEDIATE";
        case VK_PRESENT_MODE_MAILBOX_KHR: return "MAILBOX";
        case VK_PRESENT_MODE_FIFO_KHR: return "FIFO";
        case VK_PRESENT_MODE_FIFO_RELAXED_KHR: return "FIFO_RELAXED";
        case VK_PRESENT_MODE_SHARED_DEMAND_REFRESH_KHR: return "SHARED_DEMAND_REFRESH";
        case VK_PRESENT_MODE_SHARED_CONTINUOUS_REFRESH_KHR: return "SHARED_CONTINUOUS_REFRESH";
        default: return "UNKNOWN";
    }
}

int cjgui_vk_fail(const char *what, VkResult r, int status)
{
    fprintf(stderr, "cjgui_linux_vulkan: %s failed: %s (%d)\n", what, cjgui_vk_result_name(r), (int)r);
    return status;
}

static void cjgui_vk_note(const char *what, const char *detail)
{
    fprintf(stderr, "cjgui_linux_vulkan: %s: %s\n", what, detail);
}

// ---------------------------------------------------------------------------
// 小工具
// ---------------------------------------------------------------------------

static uint32_t cjgui_vk_clamp_u32(uint32_t v, uint32_t lo, uint32_t hi)
{
    if (v < lo) return lo;
    if (v > hi) return hi;
    return v;
}

static int cjgui_vk_find_memory_type(CjguiLinuxGpu *gpu, uint32_t typeBits,
                                     VkMemoryPropertyFlags required,
                                     VkMemoryPropertyFlags preferred,
                                     uint32_t *outIndex)
{
    VkPhysicalDeviceMemoryProperties props;
    vkGetPhysicalDeviceMemoryProperties(gpu->physicalDevice, &props);
    for (uint32_t pass = 0; pass < 2; ++pass) {
        for (uint32_t i = 0; i < props.memoryTypeCount; ++i) {
            if ((typeBits & (1u << i)) == 0u) continue;
            VkMemoryPropertyFlags f = props.memoryTypes[i].propertyFlags;
            if ((f & required) != required) continue;
            if (pass == 0 && preferred != 0u && (f & preferred) != preferred) continue;
            *outIndex = i;
            return 0;
        }
    }
    fprintf(stderr,
            "cjgui_linux_vulkan: no usable memory type (bits=0x%x required=0x%x preferred=0x%x)\n",
            typeBits, (unsigned)required, (unsigned)preferred);
    return -1;
}

void cjgui_vk_flush_range(VkDevice device, VkDeviceMemory memory, VkDeviceSize offset,
                                 VkDeviceSize size, int coherent)
{
    if (coherent) return;
    VkMappedMemoryRange range;
    memset(&range, 0, sizeof range);
    range.sType = VK_STRUCTURE_TYPE_MAPPED_MEMORY_RANGE;
    range.memory = memory;
    range.offset = offset;
    range.size = size;
    VkResult r = vkFlushMappedMemoryRanges(device, 1, &range);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkFlushMappedMemoryRanges", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
}

// 创建持久映射的 host-visible buffer。返回 status。
static int cjgui_vk_create_mapped_buffer(CjguiLinuxGpu *gpu, VkDeviceSize size, VkBufferUsageFlags usage,
                                         const char *what, VkBuffer *outBuffer, VkDeviceMemory *outMemory,
                                         void **outMapped, int *outCoherent)
{
    VkBufferCreateInfo bci;
    memset(&bci, 0, sizeof bci);
    bci.sType = VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO;
    bci.size = size;
    bci.usage = usage;
    bci.sharingMode = VK_SHARING_MODE_EXCLUSIVE;

    VkResult r = vkCreateBuffer(gpu->device, &bci, NULL, outBuffer);
    if (r != VK_SUCCESS) return cjgui_vk_fail(what, r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkMemoryRequirements req;
    vkGetBufferMemoryRequirements(gpu->device, *outBuffer, &req);

    uint32_t typeIndex = 0;
    if (cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT,
                                  VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, &typeIndex) != 0) {
        vkDestroyBuffer(gpu->device, *outBuffer, NULL);
        *outBuffer = VK_NULL_HANDLE;
        return CJGUI_LINUX_GPU_DEVICE_FAILED;
    }

    VkPhysicalDeviceMemoryProperties props;
    vkGetPhysicalDeviceMemoryProperties(gpu->physicalDevice, &props);
    *outCoherent = (props.memoryTypes[typeIndex].propertyFlags & VK_MEMORY_PROPERTY_HOST_COHERENT_BIT) != 0u;

    VkMemoryAllocateInfo mai;
    memset(&mai, 0, sizeof mai);
    mai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = typeIndex;
    r = vkAllocateMemory(gpu->device, &mai, NULL, outMemory);
    if (r != VK_SUCCESS) {
        vkDestroyBuffer(gpu->device, *outBuffer, NULL);
        *outBuffer = VK_NULL_HANDLE;
        return cjgui_vk_fail("vkAllocateMemory(buffer)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }

    r = vkBindBufferMemory(gpu->device, *outBuffer, *outMemory, 0);
    if (r != VK_SUCCESS) {
        vkDestroyBuffer(gpu->device, *outBuffer, NULL);
        vkFreeMemory(gpu->device, *outMemory, NULL);
        *outBuffer = VK_NULL_HANDLE;
        *outMemory = VK_NULL_HANDLE;
        return cjgui_vk_fail("vkBindBufferMemory", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }

    r = vkMapMemory(gpu->device, *outMemory, 0, VK_WHOLE_SIZE, 0, outMapped);
    if (r != VK_SUCCESS) {
        vkDestroyBuffer(gpu->device, *outBuffer, NULL);
        vkFreeMemory(gpu->device, *outMemory, NULL);
        *outBuffer = VK_NULL_HANDLE;
        *outMemory = VK_NULL_HANDLE;
        return cjgui_vk_fail("vkMapMemory", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
    return CJGUI_LINUX_GPU_OK;
}

static void cjgui_vk_destroy_mapped_buffer(CjguiLinuxGpu *gpu, VkBuffer *buffer,
                                           VkDeviceMemory *memory, void **mapped)
{
    if (*mapped != NULL && *memory != VK_NULL_HANDLE) {
        vkUnmapMemory(gpu->device, *memory);
        *mapped = NULL;
    }
    if (*buffer != VK_NULL_HANDLE) {
        vkDestroyBuffer(gpu->device, *buffer, NULL);
        *buffer = VK_NULL_HANDLE;
    }
    if (*memory != VK_NULL_HANDLE) {
        vkFreeMemory(gpu->device, *memory, NULL);
        *memory = VK_NULL_HANDLE;
    }
}

static int cjgui_vk_alloc_command_buffer(CjguiLinuxGpu *gpu, VkCommandBuffer *out)
{
    VkCommandBufferAllocateInfo ai;
    memset(&ai, 0, sizeof ai);
    ai.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO;
    ai.commandPool = gpu->commandPool;
    ai.level = VK_COMMAND_BUFFER_LEVEL_PRIMARY;
    ai.commandBufferCount = 1;
    VkResult r = vkAllocateCommandBuffers(gpu->device, &ai, out);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkAllocateCommandBuffers", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

// ---------------------------------------------------------------------------
// 交换链
// ---------------------------------------------------------------------------

static uint32_t cjgui_vk_format_score(VkFormat f)
{
    switch (f) {
        case VK_FORMAT_B8G8R8A8_UNORM: return 1;   // 首选：无隐式 sRGB 转换
        case VK_FORMAT_B8G8R8A8_SRGB: return 2;
        case VK_FORMAT_R8G8B8A8_UNORM: return 3;
        case VK_FORMAT_R8G8B8A8_SRGB: return 4;
        case VK_FORMAT_A8B8G8R8_UNORM_PACK32: return 5;
        case VK_FORMAT_A8B8G8R8_SRGB_PACK32: return 6;
        default: return 100;
    }
}

static int cjgui_vk_pick_surface_format(CjguiLinuxGpu *gpu, VkSurfaceFormatKHR *out)
{
    uint32_t count = 0;
    VkResult r = vkGetPhysicalDeviceSurfaceFormatsKHR(gpu->physicalDevice, gpu->surface, &count, NULL);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkGetPhysicalDeviceSurfaceFormatsKHR(count)", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
    if (count == 0u) {
        fprintf(stderr, "cjgui_linux_vulkan: surface reports no formats\n");
        return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
    }
    VkSurfaceFormatKHR *list = (VkSurfaceFormatKHR *)malloc(sizeof(VkSurfaceFormatKHR) * count);
    if (list == NULL) {
        fprintf(stderr, "cjgui_linux_vulkan: out of memory reading surface formats\n");
        return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
    }
    r = vkGetPhysicalDeviceSurfaceFormatsKHR(gpu->physicalDevice, gpu->surface, &count, list);
    if (r != VK_SUCCESS) {
        free(list);
        return cjgui_vk_fail("vkGetPhysicalDeviceSurfaceFormatsKHR(list)", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
    }

    // 规范：只返回一个 VK_FORMAT_UNDEFINED 表示实现无偏好，按 B8G8R8A8_UNORM 处理。
    if (count == 1u && list[0].format == VK_FORMAT_UNDEFINED) {
        out->format = VK_FORMAT_B8G8R8A8_UNORM;
        out->colorSpace = list[0].colorSpace;
        free(list);
        return CJGUI_LINUX_GPU_OK;
    }

    uint32_t best = UINT32_MAX;
    uint32_t bestScore = UINT32_MAX;
    for (uint32_t i = 0; i < count; ++i) {
        if (list[i].format == VK_FORMAT_UNDEFINED) continue;
        uint32_t score = cjgui_vk_format_score(list[i].format);
        if (score < bestScore) {
            bestScore = score;
            best = i;
        }
    }
    if (best == UINT32_MAX) {
        free(list);
        fprintf(stderr, "cjgui_linux_vulkan: surface offers no usable format (all UNDEFINED)\n");
        return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
    }
    *out = list[best];
    free(list);
    return CJGUI_LINUX_GPU_OK;
}

static VkPresentModeKHR cjgui_vk_pick_present_mode(const VkPresentModeKHR *modes, uint32_t count)
{
    // 偏好顺序：MAILBOX（无撕裂且不依赖 vblank 节流）→ IMMEDIATE（X11 上可用，
    // 不能假设 FIFO 的 vblank 节流）→ FIFO_RELAXED → FIFO（规范保证恒存在）。
    static const VkPresentModeKHR preference[] = {
        VK_PRESENT_MODE_MAILBOX_KHR,
        VK_PRESENT_MODE_IMMEDIATE_KHR,
        VK_PRESENT_MODE_FIFO_RELAXED_KHR,
        VK_PRESENT_MODE_FIFO_KHR
    };
    for (size_t p = 0; p < sizeof(preference) / sizeof(preference[0]); ++p) {
        for (uint32_t i = 0; i < count; ++i) {
            if (modes[i] == preference[p]) return modes[i];
        }
    }
    return VK_PRESENT_MODE_FIFO_KHR;
}

static VkCompositeAlphaFlagBitsKHR cjgui_vk_pick_composite_alpha(VkCompositeAlphaFlagsKHR supported)
{
    static const VkCompositeAlphaFlagBitsKHR preference[] = {
        VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR,
        VK_COMPOSITE_ALPHA_INHERIT_BIT_KHR,
        VK_COMPOSITE_ALPHA_PRE_MULTIPLIED_BIT_KHR,
        VK_COMPOSITE_ALPHA_POST_MULTIPLIED_BIT_KHR
    };
    for (size_t p = 0; p < sizeof(preference) / sizeof(preference[0]); ++p) {
        if ((supported & preference[p]) != 0u) return preference[p];
    }
    return VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
}

// 定义在文件后部的组透明度资源清理（交换链 format 变化与销毁时需要）。
static void cjgui_vk_group_targets_dispose(CjguiLinuxGpu *gpu);
static void cjgui_vk_group_pipeline_dispose(CjguiLinuxGpu *gpu);
static void cjgui_vk_group_dispose_all(CjguiLinuxGpu *gpu);

static void cjgui_vk_swapchain_dispose(CjguiLinuxGpu *gpu, CjguiVkSwapchain *sc)
{
    if (sc->framebuffers != NULL) {
        for (uint32_t i = 0; i < sc->imageCount; ++i) {
            if (sc->framebuffers[i] != VK_NULL_HANDLE) {
                vkDestroyFramebuffer(gpu->device, sc->framebuffers[i], NULL);
            }
        }
    }
    if (sc->views != NULL) {
        for (uint32_t i = 0; i < sc->imageCount; ++i) {
            if (sc->views[i] != VK_NULL_HANDLE) {
                vkDestroyImageView(gpu->device, sc->views[i], NULL);
            }
        }
    }
    if (sc->renderFinished != NULL) {
        for (uint32_t i = 0; i < sc->imageCount; ++i) {
            if (sc->renderFinished[i] != VK_NULL_HANDLE) {
                vkDestroySemaphore(gpu->device, sc->renderFinished[i], NULL);
            }
        }
    }
    if (sc->handle != VK_NULL_HANDLE) {
        vkDestroySwapchainKHR(gpu->device, sc->handle, NULL);
    }
    free(sc->framebuffers);
    free(sc->views);
    free(sc->images);
    free(sc->renderFinished);
    memset(sc, 0, sizeof *sc);
}

// 建立新链（含 imageView / framebuffer / present 信号量），不触碰旧对象。
// oldHandle 仅作为 VK_KHR_swapchain 的 oldSwapchain 传入。
static int cjgui_vk_swapchain_build(CjguiLinuxGpu *gpu, VkSwapchainKHR oldHandle,
                                    const CjguiVkSwapchain *previous, CjguiVkSwapchain *out,
                                    uint32_t wantWidth, uint32_t wantHeight)
{
    VkSurfaceCapabilitiesKHR caps;
    VkResult r = vkGetPhysicalDeviceSurfaceCapabilitiesKHR(gpu->physicalDevice, gpu->surface, &caps);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkGetPhysicalDeviceSurfaceCapabilitiesKHR", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);

    VkSurfaceFormatKHR format;
    memset(&format, 0, sizeof format);
    format.format = VK_FORMAT_UNDEFINED;
    format.colorSpace = VK_COLOR_SPACE_SRGB_NONLINEAR_KHR;
    int st = cjgui_vk_pick_surface_format(gpu, &format);
    if (st != CJGUI_LINUX_GPU_OK) return st;
    // 重建时优先沿用已选 format，避免 render pass / 管线跟着重建。
    if (previous != NULL && previous->format != VK_FORMAT_UNDEFINED) {
        uint32_t count = 0;
        if (vkGetPhysicalDeviceSurfaceFormatsKHR(gpu->physicalDevice, gpu->surface, &count, NULL) == VK_SUCCESS && count > 0u) {
            VkSurfaceFormatKHR *list = (VkSurfaceFormatKHR *)malloc(sizeof(VkSurfaceFormatKHR) * count);
            if (list != NULL) {
                if (vkGetPhysicalDeviceSurfaceFormatsKHR(gpu->physicalDevice, gpu->surface, &count, list) == VK_SUCCESS) {
                    for (uint32_t i = 0; i < count; ++i) {
                        if (list[i].format == previous->format && list[i].colorSpace == previous->colorSpace) {
                            format = list[i];
                            break;
                        }
                    }
                }
                free(list);
            }
        }
    }

    uint32_t modeCount = 0;
    if (vkGetPhysicalDeviceSurfacePresentModesKHR(gpu->physicalDevice, gpu->surface, &modeCount, NULL) != VK_SUCCESS) {
        fprintf(stderr, "cjgui_linux_vulkan: vkGetPhysicalDeviceSurfacePresentModesKHR(count) failed\n");
        return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
    }
    VkPresentModeKHR presentMode = VK_PRESENT_MODE_FIFO_KHR;
    if (modeCount > 0u) {
        VkPresentModeKHR *modes = (VkPresentModeKHR *)malloc(sizeof(VkPresentModeKHR) * modeCount);
        if (modes == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: out of memory reading present modes\n");
            return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
        }
        if (vkGetPhysicalDeviceSurfacePresentModesKHR(gpu->physicalDevice, gpu->surface, &modeCount, modes) == VK_SUCCESS) {
            presentMode = cjgui_vk_pick_present_mode(modes, modeCount);
        }
        free(modes);
    }

    // X11 下 currentExtent 有定义，必须采用；未定义（0xFFFFFFFF）时才按请求尺寸夹取。
    VkExtent2D extent;
    if (caps.currentExtent.width != 0xFFFFFFFFu) {
        extent = caps.currentExtent;
    } else {
        extent.width = cjgui_vk_clamp_u32(wantWidth, caps.minImageExtent.width, caps.maxImageExtent.width);
        extent.height = cjgui_vk_clamp_u32(wantHeight, caps.minImageExtent.height, caps.maxImageExtent.height);
    }
    if (extent.width == 0u || extent.height == 0u) {
        fprintf(stderr, "cjgui_linux_vulkan: surface extent is %ux%u (window not drawable yet)\n",
                extent.width, extent.height);
        return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
    }

    // render pass / 管线：format 不变则复用，跨重建存活。组离屏 pass 与合成管线
    // 绑定同一 format，format 变化时一起重建。
    if (gpu->renderPass != VK_NULL_HANDLE && gpu->renderPassFormat != format.format) {
        if (gpu->pipeline != VK_NULL_HANDLE) {
            vkDestroyPipeline(gpu->device, gpu->pipeline, NULL);
            gpu->pipeline = VK_NULL_HANDLE;
        }
        cjgui_vk_group_dispose_all(gpu);
        if (gpu->renderPassLoad != VK_NULL_HANDLE) {
            vkDestroyRenderPass(gpu->device, gpu->renderPassLoad, NULL);
            gpu->renderPassLoad = VK_NULL_HANDLE;
        }
        vkDestroyRenderPass(gpu->device, gpu->renderPass, NULL);
        gpu->renderPass = VK_NULL_HANDLE;
    }
    if (gpu->renderPass == VK_NULL_HANDLE) {
        int passStatus = cjgui_vk_create_color_render_pass(gpu->device, format.format,
            VK_IMAGE_LAYOUT_UNDEFINED, VK_ATTACHMENT_LOAD_OP_CLEAR,
            VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, &gpu->renderPass);
        if (passStatus != CJGUI_LINUX_GPU_OK) return passStatus;
        passStatus = cjgui_vk_create_color_render_pass(gpu->device, format.format,
            VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, VK_ATTACHMENT_LOAD_OP_LOAD,
            VK_IMAGE_LAYOUT_PRESENT_SRC_KHR, &gpu->renderPassLoad);
        if (passStatus != CJGUI_LINUX_GPU_OK) {
            vkDestroyRenderPass(gpu->device, gpu->renderPass, NULL);
            gpu->renderPass = VK_NULL_HANDLE;
            return passStatus;
        }
        passStatus = cjgui_vk_create_color_render_pass(gpu->device, format.format,
            VK_IMAGE_LAYOUT_UNDEFINED, VK_ATTACHMENT_LOAD_OP_CLEAR,
            VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, &gpu->groupRenderPassClear);
        if (passStatus != CJGUI_LINUX_GPU_OK) {
            vkDestroyRenderPass(gpu->device, gpu->renderPassLoad, NULL);
            gpu->renderPassLoad = VK_NULL_HANDLE;
            vkDestroyRenderPass(gpu->device, gpu->renderPass, NULL);
            gpu->renderPass = VK_NULL_HANDLE;
            return passStatus;
        }
        passStatus = cjgui_vk_create_color_render_pass(gpu->device, format.format,
            VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, VK_ATTACHMENT_LOAD_OP_LOAD,
            VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL, &gpu->groupRenderPassLoad);
        if (passStatus != CJGUI_LINUX_GPU_OK) {
            vkDestroyRenderPass(gpu->device, gpu->groupRenderPassClear, NULL);
            gpu->groupRenderPassClear = VK_NULL_HANDLE;
            vkDestroyRenderPass(gpu->device, gpu->renderPassLoad, NULL);
            gpu->renderPassLoad = VK_NULL_HANDLE;
            vkDestroyRenderPass(gpu->device, gpu->renderPass, NULL);
            gpu->renderPass = VK_NULL_HANDLE;
            return passStatus;
        }
        gpu->renderPassFormat = format.format;
    }
    // 交换链尺寸变化时组目标需要按新尺寸重建（旧目标在重建前已经排空）。
    for (uint32_t slot = 0; slot < CJGUI_VK_IN_FLIGHT; ++slot) {
        for (uint32_t level = 0; level < CJGUI_LINUX_GPU_GROUP_LEVELS; ++level) {
            CjguiVkGroupTarget *target = &gpu->groupTargets[slot][level];
            if (target->valid && (target->width != extent.width || target->height != extent.height)) {
                if (gpu->device != VK_NULL_HANDLE) {
                    if (target->framebuffer != VK_NULL_HANDLE) vkDestroyFramebuffer(gpu->device, target->framebuffer, NULL);
                    if (target->descriptor != VK_NULL_HANDLE && gpu->groupDescriptorPool != VK_NULL_HANDLE)
                        vkFreeDescriptorSets(gpu->device, gpu->groupDescriptorPool, 1, &target->descriptor);
                    if (target->view != VK_NULL_HANDLE) vkDestroyImageView(gpu->device, target->view, NULL);
                    if (target->image != VK_NULL_HANDLE) vkDestroyImage(gpu->device, target->image, NULL);
                    if (target->memory != VK_NULL_HANDLE) vkFreeMemory(gpu->device, target->memory, NULL);
                }
                memset(target, 0, sizeof *target);
            }
        }
    }

    uint32_t imageCount = caps.minImageCount + 1u;
    if (caps.maxImageCount > 0u && imageCount > caps.maxImageCount) imageCount = caps.maxImageCount;

    VkSwapchainCreateInfoKHR sci;
    memset(&sci, 0, sizeof sci);
    sci.sType = VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR;
    sci.surface = gpu->surface;
    sci.minImageCount = imageCount;
    sci.imageFormat = format.format;
    sci.imageColorSpace = format.colorSpace;
    sci.imageExtent = extent;
    sci.imageArrayLayers = 1;
    sci.imageUsage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT;
    sci.imageSharingMode = VK_SHARING_MODE_EXCLUSIVE;
    sci.queueFamilyIndexCount = 0;
    sci.pQueueFamilyIndices = NULL;
    sci.preTransform = caps.currentTransform;
    sci.compositeAlpha = cjgui_vk_pick_composite_alpha(caps.supportedCompositeAlpha);
    sci.presentMode = presentMode;
    sci.clipped = VK_TRUE;
    sci.oldSwapchain = oldHandle;

    VkSwapchainKHR handle = VK_NULL_HANDLE;
    r = vkCreateSwapchainKHR(gpu->device, &sci, NULL, &handle);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateSwapchainKHR", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);

    uint32_t actualCount = 0;
    r = vkGetSwapchainImagesKHR(gpu->device, handle, &actualCount, NULL);
    if (r != VK_SUCCESS || actualCount == 0u) {
        if (r == VK_SUCCESS) r = VK_ERROR_INITIALIZATION_FAILED;
        vkDestroySwapchainKHR(gpu->device, handle, NULL);
        return cjgui_vk_fail("vkGetSwapchainImagesKHR(count)", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
    }

    VkImage *images = (VkImage *)calloc(actualCount, sizeof(VkImage));
    VkImageView *views = (VkImageView *)calloc(actualCount, sizeof(VkImageView));
    VkFramebuffer *framebuffers = (VkFramebuffer *)calloc(actualCount, sizeof(VkFramebuffer));
    VkSemaphore *renderFinished = (VkSemaphore *)calloc(actualCount, sizeof(VkSemaphore));
    if (images == NULL || views == NULL || framebuffers == NULL || renderFinished == NULL) {
        free(images); free(views); free(framebuffers); free(renderFinished);
        vkDestroySwapchainKHR(gpu->device, handle, NULL);
        fprintf(stderr, "cjgui_linux_vulkan: out of memory allocating swapchain arrays\n");
        return CJGUI_LINUX_GPU_SWAPCHAIN_FAILED;
    }

    r = vkGetSwapchainImagesKHR(gpu->device, handle, &actualCount, images);
    if (r != VK_SUCCESS) {
        free(images); free(views); free(framebuffers); free(renderFinished);
        vkDestroySwapchainKHR(gpu->device, handle, NULL);
        return cjgui_vk_fail("vkGetSwapchainImagesKHR(list)", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
    }

    for (uint32_t i = 0; i < actualCount; ++i) {
        VkImageViewCreateInfo vci;
        memset(&vci, 0, sizeof vci);
        vci.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
        vci.image = images[i];
        vci.viewType = VK_IMAGE_VIEW_TYPE_2D;
        vci.format = format.format;
        vci.components.r = VK_COMPONENT_SWIZZLE_IDENTITY;
        vci.components.g = VK_COMPONENT_SWIZZLE_IDENTITY;
        vci.components.b = VK_COMPONENT_SWIZZLE_IDENTITY;
        vci.components.a = VK_COMPONENT_SWIZZLE_IDENTITY;
        vci.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
        vci.subresourceRange.baseMipLevel = 0;
        vci.subresourceRange.levelCount = 1;
        vci.subresourceRange.baseArrayLayer = 0;
        vci.subresourceRange.layerCount = 1;
        r = vkCreateImageView(gpu->device, &vci, NULL, &views[i]);
        if (r != VK_SUCCESS) {
            out->handle = handle; out->imageCount = actualCount; out->images = images; out->views = views;
            out->framebuffers = framebuffers; out->renderFinished = renderFinished;
            cjgui_vk_swapchain_dispose(gpu, out);
            return cjgui_vk_fail("vkCreateImageView(swapchain)", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
        }

        VkFramebufferCreateInfo fci;
        memset(&fci, 0, sizeof fci);
        fci.sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
        fci.renderPass = gpu->renderPass;
        fci.attachmentCount = 1;
        fci.pAttachments = &views[i];
        fci.width = extent.width;
        fci.height = extent.height;
        fci.layers = 1;
        r = vkCreateFramebuffer(gpu->device, &fci, NULL, &framebuffers[i]);
        if (r != VK_SUCCESS) {
            out->handle = handle; out->imageCount = actualCount; out->images = images; out->views = views;
            out->framebuffers = framebuffers; out->renderFinished = renderFinished;
            cjgui_vk_swapchain_dispose(gpu, out);
            return cjgui_vk_fail("vkCreateFramebuffer", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
        }

        VkSemaphoreCreateInfo semci;
        memset(&semci, 0, sizeof semci);
        semci.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
        r = vkCreateSemaphore(gpu->device, &semci, NULL, &renderFinished[i]);
        if (r != VK_SUCCESS) {
            out->handle = handle; out->imageCount = actualCount; out->images = images; out->views = views;
            out->framebuffers = framebuffers; out->renderFinished = renderFinished;
            cjgui_vk_swapchain_dispose(gpu, out);
            return cjgui_vk_fail("vkCreateSemaphore(renderFinished)", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
        }
    }

    out->handle = handle;
    out->format = format.format;
    out->colorSpace = format.colorSpace;
    out->presentMode = presentMode;
    out->extent = extent;
    out->imageCount = actualCount;
    out->images = images;
    out->views = views;
    out->framebuffers = framebuffers;
    out->renderFinished = renderFinished;
    return CJGUI_LINUX_GPU_OK;
}

// 等待全部在途帧，再提交一个空 command buffer 并等它返回：队列序上早于它的
// present 至此都已执行完，旧链不再被引用。不使用 vkDeviceWaitIdle。
static int cjgui_vk_drain_queue(CjguiLinuxGpu *gpu)
{
    for (uint32_t i = 0; i < CJGUI_VK_IN_FLIGHT; ++i) {
        CjguiVkFrame *f = &gpu->frames[i];
        if (!f->fencePending) continue;
        VkResult r = vkWaitForFences(gpu->device, 1, &f->fence, VK_TRUE, UINT64_MAX);
        if (r != VK_SUCCESS) return cjgui_vk_fail("vkWaitForFences(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        r = vkResetFences(gpu->device, 1, &f->fence);
        if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetFences(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        f->fencePending = 0;
        f->hasCompleted = f->hasSubmitted;
        f->completedSerial = f->submittedSerial;
    }

    if (gpu->drainCmd == VK_NULL_HANDLE || gpu->drainFence == VK_NULL_HANDLE) {
        return CJGUI_LINUX_GPU_OK;
    }

    VkResult r = vkResetCommandBuffer(gpu->drainCmd, 0);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetCommandBuffer(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    VkCommandBufferBeginInfo bi;
    memset(&bi, 0, sizeof bi);
    bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    r = vkBeginCommandBuffer(gpu->drainCmd, &bi);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkBeginCommandBuffer(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    r = vkEndCommandBuffer(gpu->drainCmd);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkEndCommandBuffer(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkSubmitInfo si;
    memset(&si, 0, sizeof si);
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &gpu->drainCmd;

    r = vkResetFences(gpu->device, 1, &gpu->drainFence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetFences(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    r = vkQueueSubmit(gpu->queue, 1, &si, gpu->drainFence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkQueueSubmit(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    r = vkWaitForFences(gpu->device, 1, &gpu->drainFence, VK_TRUE, UINT64_MAX);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkWaitForFences(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

static int cjgui_vk_rebuild_swapchain(CjguiLinuxGpu *gpu, uint32_t wantWidth, uint32_t wantHeight)
{
    if (gpu->device == VK_NULL_HANDLE || gpu->surface == VK_NULL_HANDLE) {
        return CJGUI_LINUX_GPU_INVALID;
    }
    int st = cjgui_vk_drain_queue(gpu);
    if (st != CJGUI_LINUX_GPU_OK) {
        gpu->swapchainUsable = 0;
        return st;
    }

    CjguiVkSwapchain fresh;
    memset(&fresh, 0, sizeof fresh);
    VkSwapchainKHR oldHandle = gpu->swapchainUsable ? gpu->swapchain.handle : VK_NULL_HANDLE;
    st = cjgui_vk_swapchain_build(gpu, oldHandle, &gpu->swapchain, &fresh, wantWidth, wantHeight);
    if (st != CJGUI_LINUX_GPU_OK) {
        // 旧链已 retired：保留句柄（销毁时统一释放），但标记为不可用，允许再次重建。
        gpu->swapchainUsable = 0;
        return st;
    }

    // 新链（含 imageView / framebuffer / present 信号量）已建成，才销毁旧对象。
    cjgui_vk_swapchain_dispose(gpu, &gpu->swapchain);
    gpu->swapchain = fresh;
    gpu->swapchainUsable = 1;
    return CJGUI_LINUX_GPU_OK;
}

// ---------------------------------------------------------------------------
// 管线资源
// ---------------------------------------------------------------------------

static int cjgui_vk_create_pipeline(CjguiLinuxGpu *gpu)
{
    if (gpu->renderPass == VK_NULL_HANDLE || gpu->pipelineLayout == VK_NULL_HANDLE) {
        return CJGUI_LINUX_GPU_PIPELINE_FAILED;
    }
    int status = cjgui_vk_build_graphics_pipeline(gpu->device, gpu->pipelineLayout, gpu->renderPass, 0, &gpu->pipeline);
    if (status == CJGUI_LINUX_GPU_OK) gpu->pipelineFormatValid = 1;
    return status;
}

// ---------------------------------------------------------------------------
// 图集
// ---------------------------------------------------------------------------

static int cjgui_vk_create_atlas(CjguiLinuxGpu *gpu)
{
    VkImageCreateInfo ici;
    memset(&ici, 0, sizeof ici);
    ici.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
    ici.imageType = VK_IMAGE_TYPE_2D;
    ici.format = VK_FORMAT_R8G8B8A8_UNORM;
    ici.extent.width = CJGUI_LINUX_ATLAS_SIDE;
    ici.extent.height = CJGUI_LINUX_ATLAS_SIDE;
    ici.extent.depth = 1;
    ici.mipLevels = 1;
    ici.arrayLayers = 1;
    ici.samples = VK_SAMPLE_COUNT_1_BIT;
    ici.tiling = VK_IMAGE_TILING_OPTIMAL;
    ici.usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
    ici.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    ici.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    VkResult r = vkCreateImage(gpu->device, &ici, NULL, &gpu->atlasImage);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateImage(atlas)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    gpu->atlasLayout = VK_IMAGE_LAYOUT_UNDEFINED;

    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(gpu->device, gpu->atlasImage, &req);
    uint32_t typeIndex = 0;
    if (cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT, 0u, &typeIndex) != 0) {
        if (cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, 0u, 0u, &typeIndex) != 0) {
            return CJGUI_LINUX_GPU_DEVICE_FAILED;
        }
    }
    VkMemoryAllocateInfo mai;
    memset(&mai, 0, sizeof mai);
    mai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = typeIndex;
    r = vkAllocateMemory(gpu->device, &mai, NULL, &gpu->atlasMemory);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkAllocateMemory(atlas)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    r = vkBindImageMemory(gpu->device, gpu->atlasImage, gpu->atlasMemory, 0);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkBindImageMemory(atlas)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkImageViewCreateInfo vci;
    memset(&vci, 0, sizeof vci);
    vci.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
    vci.image = gpu->atlasImage;
    vci.viewType = VK_IMAGE_VIEW_TYPE_2D;
    vci.format = VK_FORMAT_R8G8B8A8_UNORM;
    vci.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    vci.subresourceRange.levelCount = 1;
    vci.subresourceRange.layerCount = 1;
    r = vkCreateImageView(gpu->device, &vci, NULL, &gpu->atlasView);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateImageView(atlas)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkSamplerCreateInfo sci;
    memset(&sci, 0, sizeof sci);
    sci.sType = VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO;
    sci.magFilter = VK_FILTER_LINEAR;
    sci.minFilter = VK_FILTER_LINEAR;
    sci.mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST;
    sci.addressModeU = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    sci.addressModeV = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    sci.addressModeW = VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    sci.mipLodBias = 0.0f;
    sci.anisotropyEnable = VK_FALSE;
    sci.compareEnable = VK_FALSE;
    sci.minLod = 0.0f;
    sci.maxLod = 0.0f;
    sci.borderColor = VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK;
    sci.unnormalizedCoordinates = VK_FALSE;
    r = vkCreateSampler(gpu->device, &sci, NULL, &gpu->sampler);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateSampler", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

// 上传一段 RGBA 到图集。内部给 upload slot 用，也可被 upload 2x2 白纹素调用。

// 回收上传与最后使用都有具体提交证明的图片纹理代。维护点只轮询真实 fence，
// 不等待设备，也不依赖额外绘制帧。
static void cjgui_vk_reclaim_images(CjguiLinuxGpu *gpu);
static void cjgui_vk_image_texture_destroy(CjguiLinuxGpu *gpu, CjguiVkImageTexture *texture);
static int cjgui_vk_image_trace_enabled(void);
static void cjgui_vk_release_texture_staging(CjguiLinuxGpu *gpu,
                                             CjguiVkImageTexture *texture);
void cjgui_linux_gpu_pump_image_resources(CjguiLinuxGpu *gpu);
static int cjgui_vk_texture_upload_complete(const CjguiLinuxGpu *gpu,
                                             const CjguiVkImageTexture *texture);

// ---------------------------------------------------------------------------
// 顶点缓冲
// ---------------------------------------------------------------------------

static int cjgui_vk_ensure_vertex_capacity(CjguiLinuxGpu *gpu, CjguiVkFrame *f, VkDeviceSize needBytes)
{
    if (f->vertexBuffer != VK_NULL_HANDLE && f->vertexBytes >= needBytes) return CJGUI_LINUX_GPU_OK;

    VkDeviceSize want = f->vertexBytes > 0 ? f->vertexBytes : CJGUI_VK_VERTEX_MIN_BYTES;
    while (want < needBytes) want *= 2u;

    cjgui_vk_destroy_mapped_buffer(gpu, &f->vertexBuffer, &f->vertexMemory, &f->vertexMapped);
    f->vertexBytes = 0;
    int st = cjgui_vk_create_mapped_buffer(gpu, want, VK_BUFFER_USAGE_VERTEX_BUFFER_BIT, "vkCreateBuffer(vertex)",
                                           &f->vertexBuffer, &f->vertexMemory, &f->vertexMapped,
                                           &f->vertexCoherent);
    if (st != CJGUI_LINUX_GPU_OK) return st;
    f->vertexBytes = want;
    return CJGUI_LINUX_GPU_OK;
}

// ---------------------------------------------------------------------------
// create / destroy
// ---------------------------------------------------------------------------

static int cjgui_vk_create_frame_resources(CjguiLinuxGpu *gpu)
{
    VkCommandPoolCreateInfo pci;
    memset(&pci, 0, sizeof pci);
    pci.sType = VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO;
    pci.flags = VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT;
    pci.queueFamilyIndex = gpu->queueFamily;
    VkResult r = vkCreateCommandPool(gpu->device, &pci, NULL, &gpu->commandPool);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateCommandPool", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    if (cjgui_vk_alloc_command_buffer(gpu, &gpu->drainCmd) != CJGUI_LINUX_GPU_OK) return CJGUI_LINUX_GPU_DEVICE_FAILED;
    VkFenceCreateInfo fci;
    memset(&fci, 0, sizeof fci);
    fci.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
    r = vkCreateFence(gpu->device, &fci, NULL, &gpu->drainFence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateFence(drain)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    for (uint32_t i = 0; i < CJGUI_VK_IN_FLIGHT; ++i) {
        CjguiVkFrame *f = &gpu->frames[i];
        if (cjgui_vk_alloc_command_buffer(gpu, &f->cmd) != CJGUI_LINUX_GPU_OK) return CJGUI_LINUX_GPU_DEVICE_FAILED;
        // fence 创建为已触发态：第一次 begin_frame 不必区分"从未提交"。
        VkFenceCreateInfo efci;
        memset(&efci, 0, sizeof efci);
        efci.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        efci.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        r = vkCreateFence(gpu->device, &efci, NULL, &f->fence);
        if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateFence(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        f->fencePending = 0;

        VkSemaphoreCreateInfo sci;
        memset(&sci, 0, sizeof sci);
        sci.sType = VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO;
        r = vkCreateSemaphore(gpu->device, &sci, NULL, &f->imageAvailable);
        if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateSemaphore(imageAvailable)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }

    for (uint32_t i = 0; i < CJGUI_VK_UPLOAD_SLOTS; ++i) {
        CjguiVkUpload *u = &gpu->uploadRing.slots[i];
        if (cjgui_vk_alloc_command_buffer(gpu, &u->cmd) != CJGUI_LINUX_GPU_OK) return CJGUI_LINUX_GPU_DEVICE_FAILED;
        VkFenceCreateInfo efci;
        memset(&efci, 0, sizeof efci);
        efci.sType = VK_STRUCTURE_TYPE_FENCE_CREATE_INFO;
        efci.flags = VK_FENCE_CREATE_SIGNALED_BIT;
        r = vkCreateFence(gpu->device, &efci, NULL, &u->fence);
        if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateFence(upload)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        u->fencePending = 0;

        VkDeviceSize bytes = (VkDeviceSize)CJGUI_LINUX_ATLAS_SIDE * CJGUI_LINUX_ATLAS_SIDE * 4u;
        int st = cjgui_vk_create_mapped_buffer(gpu, bytes, VK_BUFFER_USAGE_TRANSFER_SRC_BIT, "vkCreateBuffer(staging)",
                                               &u->staging, &u->stagingMemory, &u->mapped, &u->coherent);
        if (st != CJGUI_LINUX_GPU_OK) return st;
        u->bytes = bytes;
    }
    return CJGUI_LINUX_GPU_OK;
}

static int cjgui_vk_create_descriptor_sets(CjguiLinuxGpu *gpu)
{
    VkDescriptorPoolSize size;
    memset(&size, 0, sizeof size);
    size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    size.descriptorCount = CJGUI_VK_IN_FLIGHT;

    VkDescriptorPoolCreateInfo pci;
    memset(&pci, 0, sizeof pci);
    pci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    pci.maxSets = CJGUI_VK_IN_FLIGHT;
    pci.poolSizeCount = 1;
    pci.pPoolSizes = &size;
    VkResult r = vkCreateDescriptorPool(gpu->device, &pci, NULL, &gpu->descriptorPool);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateDescriptorPool", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);

    VkDescriptorSetLayout layouts[CJGUI_VK_IN_FLIGHT];
    for (uint32_t i = 0; i < CJGUI_VK_IN_FLIGHT; ++i) layouts[i] = gpu->descriptorSetLayout;

    VkDescriptorSetAllocateInfo ai;
    memset(&ai, 0, sizeof ai);
    ai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    ai.descriptorPool = gpu->descriptorPool;
    ai.descriptorSetCount = CJGUI_VK_IN_FLIGHT;
    ai.pSetLayouts = layouts;
    r = vkAllocateDescriptorSets(gpu->device, &ai, gpu->descriptorSets);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkAllocateDescriptorSets", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);

    for (uint32_t i = 0; i < CJGUI_VK_IN_FLIGHT; ++i) {
        VkDescriptorImageInfo image;
        memset(&image, 0, sizeof image);
        image.sampler = gpu->sampler;
        image.imageView = gpu->atlasView;
        image.imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;

        VkWriteDescriptorSet write;
        memset(&write, 0, sizeof write);
        write.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
        write.dstSet = gpu->descriptorSets[i];
        write.dstBinding = 0;
        write.dstArrayElement = 0;
        write.descriptorCount = 1;
        write.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
        write.pImageInfo = &image;
        vkUpdateDescriptorSets(gpu->device, 1, &write, 0, NULL);
    }

    // 图片采样描述集按纹理代分配；允许显式释放，使旧代能在对应 fence
    // 完成后归还池，而不是无限增长或提前复用正在被在途帧读取的集合。
    VkDescriptorPoolSize imageSize;
    memset(&imageSize, 0, sizeof imageSize);
    imageSize.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    imageSize.descriptorCount = CJGUI_VK_IMAGE_DESCRIPTOR_SETS;

    VkDescriptorPoolCreateInfo imagePci;
    memset(&imagePci, 0, sizeof imagePci);
    imagePci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    imagePci.flags = VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT;
    imagePci.maxSets = CJGUI_VK_IMAGE_DESCRIPTOR_SETS;
    imagePci.poolSizeCount = 1;
    imagePci.pPoolSizes = &imageSize;
    r = vkCreateDescriptorPool(gpu->device, &imagePci, NULL, &gpu->imageDescriptorPool);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateDescriptorPool(image)", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

// 销毁已经建立的全部对象。可安全用于半成品（调用方保证 device 可能为 NULL）。
static void cjgui_vk_teardown(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return;
    if (getenv("CJGUI_LINUX_ABI_TRACE")) {
        fprintf(stderr, "CJGUI_VK_TEARDOWN gpu=%p f0=%p/%u f1=%p/%u draws0=%p draws1=%p\n",
                (void *)gpu, (void *)gpu->frames[0].cpuVerts, gpu->frames[0].cpuCapacity,
                (void *)gpu->frames[1].cpuVerts, gpu->frames[1].cpuCapacity,
                (void *)gpu->frames[0].draws, (void *)gpu->frames[1].draws);
        fflush(stderr);
    }

    if (gpu->device != VK_NULL_HANDLE) {
        // 契约：vkDeviceWaitIdle 只在销毁序列里调用一次。
        VkResult r = vkDeviceWaitIdle(gpu->device);
        if (r != VK_SUCCESS) cjgui_vk_fail("vkDeviceWaitIdle", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
    cjgui_vk_group_dispose_all(gpu);
    if (getenv("CJGUI_LINUX_ABI_TRACE")) {
        fprintf(stderr, "CJGUI_VK_PRESENT gpu=%p presents=%llu\n", (void *)gpu,
                (unsigned long long)gpu->presentCount);
        fflush(stderr);
    }
    if (cjgui_vk_image_trace_enabled()) {
        fprintf(stderr,
                "CJGUI_LINUX_GPU image_usage active_bytes=%llu retired_bytes=%llu "
                "staging_bytes=%llu retire_count=%llu reclaim_count=%llu staging_releases=%llu\n",
                (unsigned long long)cjgui_linux_gpu_image_texture_bytes(gpu),
                (unsigned long long)cjgui_linux_gpu_image_retired_bytes(gpu),
                (unsigned long long)cjgui_linux_gpu_image_staging_bytes(gpu),
                (unsigned long long)cjgui_linux_gpu_image_retire_count(gpu),
                (unsigned long long)cjgui_linux_gpu_image_reclaim_count(gpu),
                (unsigned long long)cjgui_linux_gpu_image_staging_release_count(gpu));
    }

    if (gpu->device != VK_NULL_HANDLE) {
        cjgui_vk_swapchain_dispose(gpu, &gpu->swapchain);

        for (uint32_t i = 0; i < CJGUI_VK_IN_FLIGHT; ++i) {
            CjguiVkFrame *f = &gpu->frames[i];
            cjgui_vk_destroy_mapped_buffer(gpu, &f->vertexBuffer, &f->vertexMemory, &f->vertexMapped);
            if (f->imageAvailable != VK_NULL_HANDLE) vkDestroySemaphore(gpu->device, f->imageAvailable, NULL);
            if (f->fence != VK_NULL_HANDLE) vkDestroyFence(gpu->device, f->fence, NULL);
            cjgui_vk_vertex_unmap(f->cpuVerts, sizeof(CjguiLinuxGpuVertex) * (size_t)f->cpuCapacity);
            f->cpuVerts = NULL;
            f->cpuCapacity = 0u;
            free(f->draws);
            f->draws = NULL;
        }
        for (uint32_t i = 0; i < CJGUI_VK_UPLOAD_SLOTS; ++i) {
            CjguiVkUpload *u = &gpu->uploadRing.slots[i];
            cjgui_vk_destroy_mapped_buffer(gpu, &u->staging, &u->stagingMemory, &u->mapped);
            if (u->fence != VK_NULL_HANDLE) vkDestroyFence(gpu->device, u->fence, NULL);
        }
        if (gpu->drainFence != VK_NULL_HANDLE) vkDestroyFence(gpu->device, gpu->drainFence, NULL);
        for (uint32_t i = 0; i < CJGUI_VK_IMAGE_SLOTS; ++i) {
            if (gpu->imageSlots[i] != NULL) {
                cjgui_vk_image_texture_destroy(gpu, gpu->imageSlots[i]);
                gpu->imageSlots[i] = NULL;
            }
        }
        while (gpu->retiredImages != NULL) {
            CjguiVkImageTexture *texture = gpu->retiredImages;
            gpu->retiredImages = texture->nextRetired;
            cjgui_vk_image_texture_destroy(gpu, texture);
        }
        if (gpu->imageDescriptorPool != VK_NULL_HANDLE) {
            vkDestroyDescriptorPool(gpu->device, gpu->imageDescriptorPool, NULL);
            gpu->imageDescriptorPool = VK_NULL_HANDLE;
        }
        if (gpu->pipeline != VK_NULL_HANDLE) vkDestroyPipeline(gpu->device, gpu->pipeline, NULL);
        if (gpu->pipelineLayout != VK_NULL_HANDLE) vkDestroyPipelineLayout(gpu->device, gpu->pipelineLayout, NULL);
        if (gpu->descriptorPool != VK_NULL_HANDLE) vkDestroyDescriptorPool(gpu->device, gpu->descriptorPool, NULL);
        if (gpu->descriptorSetLayout != VK_NULL_HANDLE) vkDestroyDescriptorSetLayout(gpu->device, gpu->descriptorSetLayout, NULL);
        if (gpu->sampler != VK_NULL_HANDLE) vkDestroySampler(gpu->device, gpu->sampler, NULL);
        if (gpu->atlasView != VK_NULL_HANDLE) vkDestroyImageView(gpu->device, gpu->atlasView, NULL);
        if (gpu->atlasImage != VK_NULL_HANDLE) vkDestroyImage(gpu->device, gpu->atlasImage, NULL);
        if (gpu->atlasMemory != VK_NULL_HANDLE) vkFreeMemory(gpu->device, gpu->atlasMemory, NULL);
        if (gpu->renderPass != VK_NULL_HANDLE) vkDestroyRenderPass(gpu->device, gpu->renderPass, NULL);
        if (gpu->commandPool != VK_NULL_HANDLE) vkDestroyCommandPool(gpu->device, gpu->commandPool, NULL);
        vkDestroyDevice(gpu->device, NULL);
        gpu->device = VK_NULL_HANDLE;
    }
    if (gpu->surface != VK_NULL_HANDLE && gpu->instance != VK_NULL_HANDLE) {
        vkDestroySurfaceKHR(gpu->instance, gpu->surface, NULL);
        gpu->surface = VK_NULL_HANDLE;
    }
    if (gpu->instance != VK_NULL_HANDLE) {
        vkDestroyInstance(gpu->instance, NULL);
        gpu->instance = VK_NULL_HANDLE;
    }
}

CjguiLinuxGpu *cjgui_linux_gpu_create(CjguiLinuxWindow *window, int *outStatus)
{
    if (outStatus != NULL) *outStatus = CJGUI_LINUX_GPU_INVALID;
    if (window == NULL) {
        fprintf(stderr, "cjgui_linux_vulkan: create called without a window\n");
        return NULL;
    }

    CjguiLinuxGpu *gpu = (CjguiLinuxGpu *)calloc(1, sizeof(CjguiLinuxGpu));
    if (gpu == NULL) {
        fprintf(stderr, "cjgui_linux_vulkan: out of memory allocating backend state\n");
        if (outStatus != NULL) *outStatus = CJGUI_LINUX_GPU_INVALID;
        return NULL;
    }
    gpu->window = window;
    gpu->windowScale = 1.0;

    void *display = NULL;
    void *connection = NULL;
    unsigned long windowId = 0;
    int screen = 0;
    int nativeStatus = cjgui_linux_window_native(window, &display, &windowId, &screen, &connection);
    if (nativeStatus != 0 || display == NULL || windowId == 0ul) {
        fprintf(stderr, "cjgui_linux_vulkan: cjgui_linux_window_native failed (status=%d)\n", nativeStatus);
        if (outStatus != NULL) *outStatus = CJGUI_LINUX_GPU_SURFACE_FAILED;
        free(gpu);
        return NULL;
    }

    // 优先 xcb（窗口模块给了连接句柄就用它），否则退回 xlib——两者都只需要
    // Display*/XID，扩展缺失时自动降级，不做静默失败。
    int useXcb = connection != NULL;
    (void)screen;

    int status = cjgui_vk_create_instance(useXcb, &gpu->instance, &gpu->surfaceKind);
    if (status != CJGUI_LINUX_GPU_OK && useXcb) {
        cjgui_vk_note("surface", "xcb connection present but VK_KHR_xcb_surface unavailable; falling back to xlib");
        cjgui_vk_teardown(gpu);
        memset(&gpu->swapchain, 0, sizeof gpu->swapchain);
        status = cjgui_vk_create_instance(0, &gpu->instance, &gpu->surfaceKind);
    }
    if (status != CJGUI_LINUX_GPU_OK) {
        cjgui_vk_teardown(gpu);
        free(gpu);
        if (outStatus != NULL) *outStatus = status;
        return NULL;
    }

    status = cjgui_vk_create_surface(gpu->instance, gpu->surfaceKind, display, windowId, connection, &gpu->surface);
    if (status != CJGUI_LINUX_GPU_OK) {
        cjgui_vk_teardown(gpu);
        free(gpu);
        if (outStatus != NULL) *outStatus = status;
        return NULL;
    }

    status = cjgui_vk_pick_physical_device(gpu->instance, gpu->surface, &gpu->physicalDevice, &gpu->queueFamily);
    if (status != CJGUI_LINUX_GPU_OK) {
        cjgui_vk_teardown(gpu);
        free(gpu);
        if (outStatus != NULL) *outStatus = status;
        return NULL;
    }
    status = cjgui_vk_create_device(gpu->physicalDevice, gpu->queueFamily, &gpu->device, &gpu->queue);
    if (status != CJGUI_LINUX_GPU_OK) {
        cjgui_vk_teardown(gpu);
        free(gpu);
        if (outStatus != NULL) *outStatus = status;
        return NULL;
    }

    // 逻辑尺寸 / 缩放：窗口模块是唯一权威。
    uint32_t logicalWidth = 0;
    uint32_t logicalHeight = 0;
    int resized = 0;
    if (cjgui_linux_window_size(window, &logicalWidth, &logicalHeight, &resized) != 0 || logicalWidth == 0u ||
        logicalHeight == 0u) {
        logicalWidth = 1u;
        logicalHeight = 1u;
    }
    double scale = cjgui_linux_window_scale(window);
    gpu->windowScale = scale > 0.0 ? scale : 1.0;
    gpu->logicalWidth = logicalWidth;
    gpu->logicalHeight = logicalHeight;

    status = cjgui_vk_create_frame_resources(gpu);
    if (status != CJGUI_LINUX_GPU_OK) goto fail;
    status = cjgui_vk_create_atlas(gpu);
    if (status != CJGUI_LINUX_GPU_OK) goto fail;
    status = cjgui_vk_create_descriptor_layout(gpu->device, &gpu->descriptorSetLayout, &gpu->pipelineLayout);
    if (status != CJGUI_LINUX_GPU_OK) goto fail;
    status = cjgui_vk_create_descriptor_sets(gpu);
    if (status != CJGUI_LINUX_GPU_OK) goto fail;

    {
        uint32_t wantWidth = (uint32_t)((double)gpu->logicalWidth * gpu->windowScale);
        uint32_t wantHeight = (uint32_t)((double)gpu->logicalHeight * gpu->windowScale);
        status = cjgui_vk_rebuild_swapchain(gpu, wantWidth, wantHeight);
        if (status != CJGUI_LINUX_GPU_OK) goto fail;
    }

    status = cjgui_vk_create_pipeline(gpu);
    if (status != CJGUI_LINUX_GPU_OK) goto fail;

    // 图集初始化：清零 + 写左上角保留的 2x2 白色纹素（实心几何依赖它）。
    {
        uint32_t side = CJGUI_LINUX_ATLAS_SIDE;
        uint8_t *blank = (uint8_t *)calloc((size_t)side * side * 4u, 1u);
        if (blank == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: out of memory initializing atlas\n");
            status = CJGUI_LINUX_GPU_DEVICE_FAILED;
            goto fail;
        }
        status = cjgui_vk_atlas_upload(gpu->device, gpu->queue, gpu->atlasImage, &gpu->atlasLayout, &gpu->uploadRing, 0, 0, (int)side, (int)side, blank);
        free(blank);
        if (status != CJGUI_LINUX_GPU_OK) goto fail;

        uint8_t white[CJGUI_VK_WHITE_TEXEL_SIDE * CJGUI_VK_WHITE_TEXEL_SIDE * 4];
        for (size_t i = 0; i < sizeof white; ++i) white[i] = 0xFFu;
        status = cjgui_vk_atlas_upload(gpu->device, gpu->queue, gpu->atlasImage, &gpu->atlasLayout, &gpu->uploadRing, 0, 0, CJGUI_VK_WHITE_TEXEL_SIDE, CJGUI_VK_WHITE_TEXEL_SIDE, white);
        if (status != CJGUI_LINUX_GPU_OK) goto fail;
    }

    {
        VkPhysicalDeviceProperties props;
        vkGetPhysicalDeviceProperties(gpu->physicalDevice, &props);
        fprintf(stderr,
                "cjgui_linux_vulkan: device=\"%s\" type=%d api=%u.%u.%u surface=%s format=%d(%s) present=%s(%d) "
                "extent=%ux%u images=%u inFlight=%u logical=%ux%u scale=%.2f\n",
                props.deviceName, (int)props.deviceType, VK_VERSION_MAJOR(props.apiVersion),
                VK_VERSION_MINOR(props.apiVersion), VK_VERSION_PATCH(props.apiVersion), gpu->surfaceKind,
                (int)gpu->swapchain.format,
                gpu->swapchain.format == VK_FORMAT_B8G8R8A8_UNORM ? "B8G8R8A8_UNORM" :
                gpu->swapchain.format == VK_FORMAT_B8G8R8A8_SRGB ? "B8G8R8A8_SRGB" :
                gpu->swapchain.format == VK_FORMAT_R8G8B8A8_UNORM ? "R8G8B8A8_UNORM" :
                gpu->swapchain.format == VK_FORMAT_R8G8B8A8_SRGB ? "R8G8B8A8_SRGB" : "other",
                cjgui_vk_present_mode_name(gpu->swapchain.presentMode), (int)gpu->swapchain.presentMode,
                gpu->swapchain.extent.width, gpu->swapchain.extent.height, gpu->swapchain.imageCount,
                CJGUI_VK_IN_FLIGHT, gpu->logicalWidth, gpu->logicalHeight, gpu->windowScale);
    }

    if (outStatus != NULL) *outStatus = CJGUI_LINUX_GPU_OK;
    return gpu;

fail:
    cjgui_vk_teardown(gpu);
    free(gpu);
    if (outStatus != NULL) *outStatus = status;
    return NULL;
}

void cjgui_linux_gpu_destroy(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return;
    if (getenv("CJGUI_LINUX_ABI_TRACE")) {
        fprintf(stderr, "CJGUI_VK_DESTROY gpu=%p\n", (void *)gpu);
        fflush(stderr);
    }
    cjgui_vk_teardown(gpu);
    free(gpu);
}

int cjgui_linux_gpu_resize(CjguiLinuxGpu *gpu, uint32_t logicalWidth, uint32_t logicalHeight)
{
    if (gpu == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (gpu->device == VK_NULL_HANDLE || gpu->surface == VK_NULL_HANDLE) return CJGUI_LINUX_GPU_INVALID;

    if (logicalWidth > 0u) gpu->logicalWidth = logicalWidth;
    if (logicalHeight > 0u) gpu->logicalHeight = logicalHeight;
    double scale = cjgui_linux_window_scale(gpu->window);
    if (scale > 0.0) gpu->windowScale = scale;

    uint32_t wantWidth = (uint32_t)((double)gpu->logicalWidth * gpu->windowScale);
    uint32_t wantHeight = (uint32_t)((double)gpu->logicalHeight * gpu->windowScale);
    return cjgui_vk_rebuild_swapchain(gpu, wantWidth, wantHeight);
}

// ---------------------------------------------------------------------------
// 帧
// ---------------------------------------------------------------------------

static void cjgui_vk_frame_reset_cpu_state(CjguiVkFrame *f)
{
    f->vertexCount = 0;
    f->drawCount = 0;
    f->layerCount = 0;
}

int cjgui_linux_gpu_begin_frame(CjguiLinuxGpu *gpu, const float clear[4])
{
    if (gpu == NULL || clear == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (gpu->frameActive) {
        fprintf(stderr, "cjgui_linux_vulkan: begin_frame called while a frame is active\n");
        return CJGUI_LINUX_GPU_INVALID;
    }
    if (!gpu->swapchainUsable || gpu->swapchain.handle == VK_NULL_HANDLE) return CJGUI_LINUX_GPU_OUT_OF_DATE;

    uint32_t slot = (uint32_t)(gpu->frameSerial % CJGUI_VK_IN_FLIGHT);
    CjguiVkFrame *f = &gpu->frames[slot];

    // 该 slot 上一次提交的 fence 在这里回收：命令缓冲 / 信号量 / 顶点缓冲同一时点可用。
    if (f->fencePending) {
        VkResult wr = vkWaitForFences(gpu->device, 1, &f->fence, VK_TRUE, UINT64_MAX);
        if (wr != VK_SUCCESS) {
            gpu->swapchainUsable = 0;
            return cjgui_vk_fail("vkWaitForFences(slot)", wr, CJGUI_LINUX_GPU_DEVICE_FAILED);
        }
        VkResult rr = vkResetFences(gpu->device, 1, &f->fence);
        if (rr != VK_SUCCESS) {
            gpu->swapchainUsable = 0;
            return cjgui_vk_fail("vkResetFences(slot)", rr, CJGUI_LINUX_GPU_DEVICE_FAILED);
        }
        f->fencePending = 0;
        // 只有这里等到 fence，才把该 slot 的提交记成“真实完成”。帧序号本身
        // 不是完成证明：上传可能在上一帧提交之后、下一帧提交之前发生。
        f->hasCompleted = f->hasSubmitted;
        f->completedSerial = f->submittedSerial;
    }

    // 统一维护图片资源：轮询各帧/上传 fence 的具体提交序号，释放已完成的
    // staging，并回收上传与最后使用都有证明的纹理代。这里不需要额外绘制帧，
    // 也不等待设备。
    cjgui_linux_gpu_pump_image_resources(gpu);

    cjgui_vk_frame_reset_cpu_state(f);

    uint32_t imageIndex = 0;
    VkResult r = vkAcquireNextImageKHR(gpu->device, gpu->swapchain.handle, UINT64_MAX, f->imageAvailable,
                                       VK_NULL_HANDLE, &imageIndex);
    if (r == VK_ERROR_OUT_OF_DATE_KHR) return CJGUI_LINUX_GPU_OUT_OF_DATE;
    if (r == VK_ERROR_SURFACE_LOST_KHR) {
        gpu->swapchainUsable = 0;
        return cjgui_vk_fail("vkAcquireNextImageKHR", r, CJGUI_LINUX_GPU_SURFACE_FAILED);
    }
    if (r != VK_SUCCESS && r != VK_SUBOPTIMAL_KHR) {
        gpu->swapchainUsable = 0;
        return cjgui_vk_fail("vkAcquireNextImageKHR", r, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
    }
    if (imageIndex >= gpu->swapchain.imageCount) {
        fprintf(stderr, "cjgui_linux_vulkan: acquired image index %u out of range (%u)\n", imageIndex,
                gpu->swapchain.imageCount);
        gpu->swapchainUsable = 0;
        return CJGUI_LINUX_GPU_INVALID;
    }

    gpu->currentSlot = slot;
    gpu->currentImage = imageIndex;
    gpu->clearColor[0] = clear[0];
    gpu->clearColor[1] = clear[1];
    gpu->clearColor[2] = clear[2];
    gpu->clearColor[3] = clear[3];
    gpu->frameActive = 1;
    return CJGUI_LINUX_GPU_OK;
}

static int cjgui_vk_draw_triangles_internal(CjguiLinuxGpu *gpu, const CjguiLinuxGpuVertex *vertices,
                                            uint32_t vertexCount, VkDescriptorSet descriptor,
                                            int forceTextured)
{
    if (gpu == NULL || vertices == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (vertexCount == 0u) return CJGUI_LINUX_GPU_OK;
    if (!gpu->frameActive) {
        fprintf(stderr, "cjgui_linux_vulkan: draw_triangles outside a frame\n");
        return CJGUI_LINUX_GPU_INVALID;
    }

    CjguiVkFrame *f = &gpu->frames[gpu->currentSlot];

    if (f->vertexCount + vertexCount > f->cpuCapacity) {
        uint32_t want = f->cpuCapacity > 0u ? f->cpuCapacity : 4096u;
        while (want < f->vertexCount + vertexCount) want *= 2u;
        size_t grownBytes = sizeof(CjguiLinuxGpuVertex) * (size_t)want;
        CjguiLinuxGpuVertex *grown = (CjguiLinuxGpuVertex *)cjgui_vk_vertex_map(grownBytes);
        if (grown == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: out of memory growing CPU vertex array (%u -> %u)\n",
                    f->cpuCapacity, want);
            gpu->swapchainUsable = 0;
            return CJGUI_LINUX_GPU_DEVICE_FAILED;
        }
        if (f->cpuVerts != NULL && f->cpuCapacity > 0u) {
            size_t oldBytes = sizeof(CjguiLinuxGpuVertex) * (size_t)f->cpuCapacity;
            memcpy(grown, f->cpuVerts, oldBytes);
            cjgui_vk_vertex_unmap(f->cpuVerts, oldBytes);
        }
        f->cpuVerts = grown;
        f->cpuCapacity = want;
    }
    memcpy(f->cpuVerts + f->vertexCount, vertices, sizeof(CjguiLinuxGpuVertex) * (size_t)vertexCount);

    // 纹理开关：几何整体指向左上角保留白色纹素时等价于"纯顶点色"，可跳过采样；
    // 契约的 draw_triangles 没有 textured 形参，所以这里按 UV 判定。
    const float whiteBound = (float)CJGUI_VK_WHITE_TEXEL_SIDE / (float)CJGUI_LINUX_ATLAS_SIDE;
    float textured = forceTextured ? 1.0f : 0.0f;
    if (descriptor == VK_NULL_HANDLE) {
        for (uint32_t i = 0; i < vertexCount; ++i) {
            const CjguiLinuxGpuVertex *v = &vertices[i];
            if (v->u > whiteBound || v->v > whiteBound) {
                textured = 1.0f;
                break;
            }
        }
    }

    if (f->drawCount > 0u) {
        CjguiVkDrawRange *last = &f->draws[f->drawCount - 1u];
        if (last->firstVertex + last->vertexCount == f->vertexCount &&
            last->descriptor == descriptor &&
            ((last->textured > 0.5f) == (textured > 0.5f))) {
            last->vertexCount += vertexCount;
            f->vertexCount += vertexCount;
            return CJGUI_LINUX_GPU_OK;
        }
    }

    if (f->drawCount + 1u > f->drawCapacity) {
        uint32_t want = f->drawCapacity > 0u ? f->drawCapacity * 2u : 64u;
        CjguiVkDrawRange *grown = (CjguiVkDrawRange *)realloc(f->draws, sizeof(CjguiVkDrawRange) * (size_t)want);
        if (grown == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: out of memory growing draw list\n");
            gpu->swapchainUsable = 0;
            return CJGUI_LINUX_GPU_DEVICE_FAILED;
        }
        f->draws = grown;
        f->drawCapacity = want;
    }
    f->draws[f->drawCount].firstVertex = f->vertexCount;
    f->draws[f->drawCount].vertexCount = vertexCount;
    f->draws[f->drawCount].textured = textured;
    f->draws[f->drawCount].descriptor = descriptor;
    f->draws[f->drawCount].imageSlot = UINT32_MAX;
    f->draws[f->drawCount].sourceGroup = UINT32_MAX;
    f->draws[f->drawCount].passGroup = UINT32_MAX;
    f->drawCount += 1u;
    f->vertexCount += vertexCount;
    return CJGUI_LINUX_GPU_OK;
}

int cjgui_linux_gpu_draw_triangles(CjguiLinuxGpu *gpu, const CjguiLinuxGpuVertex *vertices,
                                   uint32_t vertexCount)
{
    return cjgui_vk_draw_triangles_internal(gpu, vertices, vertexCount, VK_NULL_HANDLE, 0);
}

int cjgui_linux_gpu_draw_image_triangles(CjguiLinuxGpu *gpu, uint32_t slot,
                                         const CjguiLinuxGpuVertex *vertices, uint32_t vertexCount)
{
    if (gpu == NULL || slot >= CJGUI_VK_IMAGE_SLOTS) return CJGUI_LINUX_GPU_INVALID;
    CjguiVkImageTexture *texture = gpu->imageSlots[slot];
    if (texture == NULL) return CJGUI_LINUX_GPU_INVALID;
    return cjgui_vk_draw_triangles_internal(gpu, vertices, vertexCount, texture->descriptor, 1);
}


// ---------------------------------------------------------------------------
// 组透明度：离屏目标、合成管线与分层录制
// ---------------------------------------------------------------------------

static void cjgui_vk_group_target_release(CjguiLinuxGpu *gpu, CjguiVkGroupTarget *target)
{
    if (gpu == NULL || target == NULL) return;
    if (gpu->device != VK_NULL_HANDLE) {
        if (target->framebuffer != VK_NULL_HANDLE) {
            vkDestroyFramebuffer(gpu->device, target->framebuffer, NULL);
        }
        if (target->descriptor != VK_NULL_HANDLE && gpu->groupDescriptorPool != VK_NULL_HANDLE) {
            vkFreeDescriptorSets(gpu->device, gpu->groupDescriptorPool, 1, &target->descriptor);
        }
        if (target->view != VK_NULL_HANDLE) vkDestroyImageView(gpu->device, target->view, NULL);
        if (target->image != VK_NULL_HANDLE) vkDestroyImage(gpu->device, target->image, NULL);
        if (target->memory != VK_NULL_HANDLE) vkFreeMemory(gpu->device, target->memory, NULL);
    }
    memset(target, 0, sizeof *target);
}

static void cjgui_vk_group_targets_dispose(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return;
    for (uint32_t slot = 0; slot < CJGUI_VK_IN_FLIGHT; ++slot) {
        for (uint32_t level = 0; level < CJGUI_LINUX_GPU_GROUP_LEVELS; ++level) {
            cjgui_vk_group_target_release(gpu, &gpu->groupTargets[slot][level]);
        }
    }
}

static void cjgui_vk_group_pipeline_dispose(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return;
    if (gpu->device != VK_NULL_HANDLE) {
        if (gpu->compositePipeline != VK_NULL_HANDLE) {
            vkDestroyPipeline(gpu->device, gpu->compositePipeline, NULL);
        }
        if (gpu->groupRenderPassLoad != VK_NULL_HANDLE) {
            vkDestroyRenderPass(gpu->device, gpu->groupRenderPassLoad, NULL);
        }
        if (gpu->groupRenderPassClear != VK_NULL_HANDLE) {
            vkDestroyRenderPass(gpu->device, gpu->groupRenderPassClear, NULL);
        }
    }
    gpu->compositePipeline = VK_NULL_HANDLE;
    gpu->groupRenderPassLoad = VK_NULL_HANDLE;
    gpu->groupRenderPassClear = VK_NULL_HANDLE;
}

static void cjgui_vk_group_dispose_all(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return;
    cjgui_vk_group_targets_dispose(gpu);
    if (gpu->device != VK_NULL_HANDLE && gpu->groupDescriptorPool != VK_NULL_HANDLE) {
        vkDestroyDescriptorPool(gpu->device, gpu->groupDescriptorPool, NULL);
        gpu->groupDescriptorPool = VK_NULL_HANDLE;
    }
    cjgui_vk_group_pipeline_dispose(gpu);
}

static int cjgui_vk_group_ensure_composite_pipeline(CjguiLinuxGpu *gpu)
{
    if (gpu->compositePipeline != VK_NULL_HANDLE) return CJGUI_LINUX_GPU_OK;
    if (gpu->groupRenderPassClear == VK_NULL_HANDLE) return CJGUI_LINUX_GPU_PIPELINE_FAILED;
    return cjgui_vk_build_graphics_pipeline(gpu->device, gpu->pipelineLayout, gpu->groupRenderPassClear, 1, &gpu->compositePipeline);
}

static int cjgui_vk_group_ensure_descriptor_pool(CjguiLinuxGpu *gpu)
{
    if (gpu->groupDescriptorPool != VK_NULL_HANDLE) return CJGUI_LINUX_GPU_OK;
    VkDescriptorPoolSize size;
    memset(&size, 0, sizeof size);
    size.type = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    size.descriptorCount = CJGUI_VK_IN_FLIGHT * CJGUI_LINUX_GPU_GROUP_LEVELS;

    VkDescriptorPoolCreateInfo pci;
    memset(&pci, 0, sizeof pci);
    pci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO;
    pci.flags = VK_DESCRIPTOR_POOL_CREATE_FREE_DESCRIPTOR_SET_BIT;
    pci.maxSets = CJGUI_VK_IN_FLIGHT * CJGUI_LINUX_GPU_GROUP_LEVELS;
    pci.poolSizeCount = 1;
    pci.pPoolSizes = &size;
    VkResult r = vkCreateDescriptorPool(gpu->device, &pci, NULL, &gpu->groupDescriptorPool);
    if (r != VK_SUCCESS) {
        return cjgui_vk_fail("vkCreateDescriptorPool(group)", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    }
    return CJGUI_LINUX_GPU_OK;
}

static int cjgui_vk_group_ensure_target(CjguiLinuxGpu *gpu, uint32_t slot, uint32_t level)
{
    CjguiVkGroupTarget *target = &gpu->groupTargets[slot][level];
    uint32_t width = gpu->swapchain.extent.width;
    uint32_t height = gpu->swapchain.extent.height;
    if (width == 0u || height == 0u) return CJGUI_LINUX_GPU_INVALID;
    if (target->valid && target->width == width && target->height == height) return CJGUI_LINUX_GPU_OK;
    cjgui_vk_group_target_release(gpu, target);

    VkImageCreateInfo ici;
    memset(&ici, 0, sizeof ici);
    ici.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
    ici.imageType = VK_IMAGE_TYPE_2D;
    ici.format = gpu->swapchain.format;
    ici.extent.width = width;
    ici.extent.height = height;
    ici.extent.depth = 1;
    ici.mipLevels = 1;
    ici.arrayLayers = 1;
    ici.samples = VK_SAMPLE_COUNT_1_BIT;
    ici.tiling = VK_IMAGE_TILING_OPTIMAL;
    ici.usage = VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
    ici.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    ici.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    VkResult r = vkCreateImage(gpu->device, &ici, NULL, &target->image);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkCreateImage(group target)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        return CJGUI_LINUX_GPU_DEVICE_FAILED;
    }
    VkMemoryRequirements req;
    memset(&req, 0, sizeof req);
    vkGetImageMemoryRequirements(gpu->device, target->image, &req);
    VkMemoryAllocateInfo mai;
    memset(&mai, 0, sizeof mai);
    mai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    mai.allocationSize = req.size;
    // 与图集相同的回退：优先 DEVICE_LOCAL，软件实现（llvmpipe）可能只报普通类型。
    if (cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
                                   0u, &mai.memoryTypeIndex) != 0 &&
        cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, 0u, 0u, &mai.memoryTypeIndex) != 0) {
        cjgui_vk_group_target_release(gpu, target);
        return cjgui_vk_fail("find memory type(group target)", VK_ERROR_OUT_OF_DEVICE_MEMORY,
                             CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
    r = vkAllocateMemory(gpu->device, &mai, NULL, &target->memory);
    if (r != VK_SUCCESS) {
        cjgui_vk_group_target_release(gpu, target);
        return cjgui_vk_fail("vkAllocateMemory(group target)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
    r = vkBindImageMemory(gpu->device, target->image, target->memory, 0);
    if (r != VK_SUCCESS) {
        cjgui_vk_group_target_release(gpu, target);
        return cjgui_vk_fail("vkBindImageMemory(group target)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }

    VkImageViewCreateInfo vci;
    memset(&vci, 0, sizeof vci);
    vci.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
    vci.image = target->image;
    vci.viewType = VK_IMAGE_VIEW_TYPE_2D;
    vci.format = gpu->swapchain.format;
    vci.components.r = VK_COMPONENT_SWIZZLE_IDENTITY;
    vci.components.g = VK_COMPONENT_SWIZZLE_IDENTITY;
    vci.components.b = VK_COMPONENT_SWIZZLE_IDENTITY;
    vci.components.a = VK_COMPONENT_SWIZZLE_IDENTITY;
    vci.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    vci.subresourceRange.baseMipLevel = 0;
    vci.subresourceRange.levelCount = 1;
    vci.subresourceRange.baseArrayLayer = 0;
    vci.subresourceRange.layerCount = 1;
    r = vkCreateImageView(gpu->device, &vci, NULL, &target->view);
    if (r != VK_SUCCESS) {
        cjgui_vk_group_target_release(gpu, target);
        return cjgui_vk_fail("vkCreateImageView(group target)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }

    VkFramebufferCreateInfo fci;
    memset(&fci, 0, sizeof fci);
    fci.sType = VK_STRUCTURE_TYPE_FRAMEBUFFER_CREATE_INFO;
    fci.renderPass = gpu->groupRenderPassClear;
    fci.attachmentCount = 1;
    fci.pAttachments = &target->view;
    fci.width = width;
    fci.height = height;
    fci.layers = 1;
    r = vkCreateFramebuffer(gpu->device, &fci, NULL, &target->framebuffer);
    if (r != VK_SUCCESS) {
        cjgui_vk_group_target_release(gpu, target);
        return cjgui_vk_fail("vkCreateFramebuffer(group target)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }

    int poolStatus = cjgui_vk_group_ensure_descriptor_pool(gpu);
    if (poolStatus != CJGUI_LINUX_GPU_OK) {
        cjgui_vk_group_target_release(gpu, target);
        return poolStatus;
    }
    VkDescriptorSetAllocateInfo ai;
    memset(&ai, 0, sizeof ai);
    ai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    ai.descriptorPool = gpu->groupDescriptorPool;
    ai.descriptorSetCount = 1;
    ai.pSetLayouts = &gpu->descriptorSetLayout;
    r = vkAllocateDescriptorSets(gpu->device, &ai, &target->descriptor);
    if (r != VK_SUCCESS) {
        cjgui_vk_group_target_release(gpu, target);
        return cjgui_vk_fail("vkAllocateDescriptorSets(group target)", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    }
    VkDescriptorImageInfo image;
    memset(&image, 0, sizeof image);
    image.sampler = gpu->sampler;
    image.imageView = target->view;
    image.imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    VkWriteDescriptorSet write;
    memset(&write, 0, sizeof write);
    write.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    write.dstSet = target->descriptor;
    write.dstBinding = 0;
    write.dstArrayElement = 0;
    write.descriptorCount = 1;
    write.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    write.pImageInfo = &image;
    vkUpdateDescriptorSets(gpu->device, 1, &write, 0, NULL);
    target->width = width;
    target->height = height;
    target->valid = 1;
    return CJGUI_LINUX_GPU_OK;
}

int cjgui_linux_gpu_draw_segments(CjguiLinuxGpu *gpu,
                                  const CjguiLinuxGpuVertex *vertices, uint32_t vertexCount,
                                  const CjguiLinuxGpuSegment *segments, uint32_t segmentCount,
                                  const CjguiLinuxGpuGroup *groups, uint32_t groupCount)
{
    if (gpu == NULL || (vertexCount > 0u && vertices == NULL) || (segmentCount > 0u && segments == NULL) ||
        (groupCount > 0u && groups == NULL)) {
        return CJGUI_LINUX_GPU_INVALID;
    }
    if (!gpu->frameActive) {
        fprintf(stderr, "cjgui_linux_vulkan: draw_segments outside a frame\n");
        return CJGUI_LINUX_GPU_INVALID;
    }
    if (vertexCount == 0u || segmentCount == 0u) return CJGUI_LINUX_GPU_OK;
    if (groupCount > 64u) return CJGUI_LINUX_GPU_INVALID;
    CjguiVkFrame *f = &gpu->frames[gpu->currentSlot];

    // 整帧顶点数组：容量一次扩到位，避免逐段搬移。
    if (f->vertexCount + vertexCount > f->cpuCapacity) {
        uint32_t want = f->cpuCapacity > 0u ? f->cpuCapacity : 4096u;
        while (want < f->vertexCount + vertexCount) want *= 2u;
        size_t grownBytes = sizeof(CjguiLinuxGpuVertex) * (size_t)want;
        CjguiLinuxGpuVertex *grown = (CjguiLinuxGpuVertex *)cjgui_vk_vertex_map(grownBytes);
        if (grown == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: out of memory growing CPU vertex array (%u -> %u)\n",
                    f->cpuCapacity, want);
            gpu->swapchainUsable = 0;
            return CJGUI_LINUX_GPU_DEVICE_FAILED;
        }
        if (f->cpuVerts != NULL && f->cpuCapacity > 0u) {
            size_t oldBytes = sizeof(CjguiLinuxGpuVertex) * (size_t)f->cpuCapacity;
            memcpy(grown, f->cpuVerts, oldBytes);
            cjgui_vk_vertex_unmap(f->cpuVerts, oldBytes);
        }
        f->cpuVerts = grown;
        f->cpuCapacity = want;
    }
    const uint32_t vertexBase = f->vertexCount;
    memcpy(f->cpuVerts + vertexBase, vertices, sizeof(CjguiLinuxGpuVertex) * (size_t)vertexCount);

    // 组结构与深度：组按先序给出，父索引必须小于自身，否则整帧拒绝。
    if (groupCount > 0u) {
        if (groupCount > f->layerCapacity) {
            uint32_t want = f->layerCapacity > 0u ? f->layerCapacity * 2u : 8u;
            while (want < groupCount) want *= 2u;
            uint32_t *parents = (uint32_t *)realloc(f->layerParents, sizeof(uint32_t) * (size_t)want);
            if (parents == NULL) {
                fprintf(stderr, "cjgui_linux_vulkan: out of memory growing layer list\n");
                gpu->swapchainUsable = 0;
                return CJGUI_LINUX_GPU_DEVICE_FAILED;
            }
            f->layerParents = parents;
            uint32_t *depths = (uint32_t *)realloc(f->layerDepths, sizeof(uint32_t) * (size_t)want);
            if (depths == NULL) {
                fprintf(stderr, "cjgui_linux_vulkan: out of memory growing layer depth list\n");
                gpu->swapchainUsable = 0;
                return CJGUI_LINUX_GPU_DEVICE_FAILED;
            }
            f->layerDepths = depths;
            f->layerCapacity = want;
        }
        for (uint32_t g = 0u; g < groupCount; ++g) {
            uint32_t parent = groups[g].parent;
            if (parent != UINT32_MAX && parent >= g) return CJGUI_LINUX_GPU_INVALID;
            uint32_t depth = parent == UINT32_MAX ? 0u : f->layerDepths[parent] + 1u;
            f->layerParents[g] = parent;
            f->layerDepths[g] = depth;
        }
        f->layerCount = groupCount;
    } else {
        f->layerCount = 0u;
    }

    // 段表：解析纹理来源；超深组的绘制降级为内联，合成段丢弃。
    for (uint32_t i = 0u; i < segmentCount; ++i) {
        const CjguiLinuxGpuSegment *segment = &segments[i];
        if (segment->vertexCount == 0u) continue;
        if (segment->firstVertex >= vertexCount ||
            segment->vertexCount > vertexCount - segment->firstVertex) {
            return CJGUI_LINUX_GPU_INVALID;
        }
        uint32_t passGroup = segment->passGroup;
        int passClamped = 0;
        if (passGroup != UINT32_MAX) {
            if (passGroup >= f->layerCount) return CJGUI_LINUX_GPU_INVALID;
            if (f->layerDepths[passGroup] >= CJGUI_LINUX_GPU_GROUP_LEVELS) {
                passGroup = UINT32_MAX;
                passClamped = 1;
            }
        }
        uint32_t sourceGroup = UINT32_MAX;
        VkDescriptorSet descriptor = VK_NULL_HANDLE;
        int forceTextured = 0;
        if (segment->kind == 1u) {
            if (segment->imageSlot >= CJGUI_VK_IMAGE_SLOTS) return CJGUI_LINUX_GPU_INVALID;
            CjguiVkImageTexture *texture = gpu->imageSlots[segment->imageSlot];
            if (texture == NULL) continue;
            descriptor = texture->descriptor;
            forceTextured = 1;
        } else if (segment->kind == 2u) {
            if (passClamped) continue;
            if (segment->sourceGroup == UINT32_MAX || segment->sourceGroup >= f->layerCount) {
                return CJGUI_LINUX_GPU_INVALID;
            }
            if (f->layerDepths[segment->sourceGroup] >= CJGUI_LINUX_GPU_GROUP_LEVELS) return CJGUI_LINUX_GPU_INVALID;
            if (f->layerParents[segment->sourceGroup] != passGroup) return CJGUI_LINUX_GPU_INVALID;
            sourceGroup = segment->sourceGroup;
            forceTextured = 1;
        } else if (segment->kind != 0u) {
            return CJGUI_LINUX_GPU_INVALID;
        }
        float textured = 0.0f;
        if (forceTextured) {
            textured = 1.0f;
        } else if (descriptor == VK_NULL_HANDLE) {
            const float whiteBound = (float)CJGUI_VK_WHITE_TEXEL_SIDE / (float)CJGUI_LINUX_ATLAS_SIDE;
            for (uint32_t v = 0u; v < segment->vertexCount; ++v) {
                const CjguiLinuxGpuVertex *vertex = &vertices[segment->firstVertex + v];
                if (vertex->u > whiteBound || vertex->v > whiteBound) {
                    textured = 1.0f;
                    break;
                }
            }
        }
        if (f->drawCount + 1u > f->drawCapacity) {
            uint32_t want = f->drawCapacity > 0u ? f->drawCapacity * 2u : 64u;
            CjguiVkDrawRange *grown = (CjguiVkDrawRange *)realloc(f->draws,
                                                                  sizeof(CjguiVkDrawRange) * (size_t)want);
            if (grown == NULL) {
                fprintf(stderr, "cjgui_linux_vulkan: out of memory growing draw list\n");
                gpu->swapchainUsable = 0;
                return CJGUI_LINUX_GPU_DEVICE_FAILED;
            }
            f->draws = grown;
            f->drawCapacity = want;
        }
        CjguiVkDrawRange *range = &f->draws[f->drawCount];
        range->firstVertex = vertexBase + segment->firstVertex;
        range->vertexCount = segment->vertexCount;
        range->textured = textured;
        range->descriptor = descriptor;
        range->imageSlot = segment->kind == 1u ? segment->imageSlot : UINT32_MAX;
        range->sourceGroup = sourceGroup;
        range->passGroup = passGroup;
        f->drawCount += 1u;
    }
    f->vertexCount += vertexCount;
    return CJGUI_LINUX_GPU_OK;
}
static void cjgui_vk_record_set_target_state(CjguiLinuxGpu *gpu, CjguiVkFrame *f)
{
    VkViewport viewport;
    memset(&viewport, 0, sizeof viewport);
    viewport.x = 0.0f;
    viewport.y = 0.0f;
    viewport.width = (float)gpu->swapchain.extent.width;
    viewport.height = (float)gpu->swapchain.extent.height;
    viewport.minDepth = 0.0f;
    viewport.maxDepth = 1.0f;
    vkCmdSetViewport(f->cmd, 0, 1, &viewport);

    VkRect2D scissor;
    memset(&scissor, 0, sizeof scissor);
    scissor.offset.x = 0;
    scissor.offset.y = 0;
    scissor.extent = gpu->swapchain.extent;
    vkCmdSetScissor(f->cmd, 0, 1, &scissor);

    VkDeviceSize offset = 0;
    vkCmdBindVertexBuffers(f->cmd, 0, 1, &f->vertexBuffer, &offset);
}

// 每层 render pass 的公共状态：视口/裁剪/顶点缓冲要在每次 begin 之后重新设置。
static void cjgui_vk_record_push(CjguiLinuxGpu *gpu, CjguiVkFrame *f, float textured)
{
    CjguiVkPushConstants push;
    memset(&push, 0, sizeof push);
    push.viewportWidth = (float)gpu->swapchain.extent.width;
    push.viewportHeight = (float)gpu->swapchain.extent.height;
    push.textured = textured;
    vkCmdPushConstants(f->cmd, gpu->pipelineLayout,
                       VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT, 0,
                       CJGUI_VK_PUSH_BYTES, &push);
}

typedef struct CjguiVkRecordTarget {
    int offscreen;
    uint32_t level;
    VkFramebuffer framebuffer;
} CjguiVkRecordTarget;

static void cjgui_vk_record_begin_target(CjguiLinuxGpu *gpu, CjguiVkFrame *f,
                                         const CjguiVkRecordTarget *target, int clear)
{
    VkClearValue clearValue;
    memset(&clearValue, 0, sizeof clearValue);
    if (!target->offscreen) {
        clearValue.color.float32[0] = gpu->clearColor[0];
        clearValue.color.float32[1] = gpu->clearColor[1];
        clearValue.color.float32[2] = gpu->clearColor[2];
        clearValue.color.float32[3] = gpu->clearColor[3];
    }
    VkRenderPassBeginInfo rbi;
    memset(&rbi, 0, sizeof rbi);
    rbi.sType = VK_STRUCTURE_TYPE_RENDER_PASS_BEGIN_INFO;
    rbi.renderPass = target->offscreen
                         ? (clear ? gpu->groupRenderPassClear : gpu->groupRenderPassLoad)
                         : (clear ? gpu->renderPass : gpu->renderPassLoad);
    rbi.framebuffer = target->framebuffer;
    rbi.renderArea.offset.x = 0;
    rbi.renderArea.offset.y = 0;
    rbi.renderArea.extent = gpu->swapchain.extent;
    rbi.clearValueCount = 1;
    rbi.pClearValues = &clearValue;
    vkCmdBeginRenderPass(f->cmd, &rbi, VK_SUBPASS_CONTENTS_INLINE);
    cjgui_vk_record_set_target_state(gpu, f);
}

static void cjgui_vk_record_end_target(CjguiVkFrame *f)
{
    vkCmdEndRenderPass(f->cmd);
}

// 真实绘制：图集或图片槽。descriptor == VK_NULL_HANDLE 表示图集。
static void cjgui_vk_record_real_draw(CjguiLinuxGpu *gpu, CjguiVkFrame *f,
                                      const CjguiVkDrawRange *range)
{
    VkDescriptorSet descriptor = range->descriptor != VK_NULL_HANDLE
                                     ? range->descriptor
                                     : gpu->descriptorSets[gpu->currentSlot];
    vkCmdBindPipeline(f->cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, gpu->pipeline);
    vkCmdBindDescriptorSets(f->cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, gpu->pipelineLayout, 0, 1,
                            &descriptor, 0, NULL);
    cjgui_vk_record_push(gpu, f, range->textured);
    vkCmdDraw(f->cmd, range->vertexCount, 1, range->firstVertex, 0);
}

// 组合成：采样组的离屏目标，顶点色里带着该组的不透明度；预乘 over 混合。
static void cjgui_vk_record_composite_draw(CjguiLinuxGpu *gpu, CjguiVkFrame *f,
                                           const CjguiVkDrawRange *range, uint32_t sourceLevel)
{
    CjguiVkGroupTarget *target = &gpu->groupTargets[gpu->currentSlot][sourceLevel];
    vkCmdBindPipeline(f->cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, gpu->compositePipeline);
    vkCmdBindDescriptorSets(f->cmd, VK_PIPELINE_BIND_POINT_GRAPHICS, gpu->pipelineLayout, 0, 1,
                            &target->descriptor, 0, NULL);
    cjgui_vk_record_push(gpu, f, 1.0f);
    vkCmdDraw(f->cmd, range->vertexCount, 1, range->firstVertex, 0);
}

// 递归录制一层。层内遇到子组时：结束当前 pass → 先把子组整棵子树画进它自己
// 深度的离屏目标 → 用 LOAD 变体恢复当前 pass → 画合成四边形。
static void cjgui_vk_record_layer(CjguiLinuxGpu *gpu, CjguiVkFrame *f, uint32_t layerIndex,
                                  VkFramebuffer framebuffer, uint32_t level, int offscreen)
{
    CjguiVkRecordTarget target;
    target.offscreen = offscreen;
    target.level = level;
    target.framebuffer = framebuffer;
    cjgui_vk_record_begin_target(gpu, f, &target, 1);
    for (uint32_t i = 0u; i < f->drawCount; ++i) {
        CjguiVkDrawRange *range = &f->draws[i];
        if (range->passGroup != layerIndex) continue;
        if (range->sourceGroup == UINT32_MAX) {
            cjgui_vk_record_real_draw(gpu, f, range);
            continue;
        }
        uint32_t child = range->sourceGroup;
        uint32_t childLevel = f->layerDepths[child];
        CjguiVkGroupTarget *childTarget = &gpu->groupTargets[gpu->currentSlot][childLevel];
        cjgui_vk_record_end_target(f);
        cjgui_vk_record_layer(gpu, f, child, childTarget->framebuffer, childLevel, 1);
        cjgui_vk_record_begin_target(gpu, f, &target, 0);
        cjgui_vk_record_composite_draw(gpu, f, range, childLevel);
    }
    cjgui_vk_record_end_target(f);
}

static int cjgui_vk_record_frame(CjguiLinuxGpu *gpu, CjguiVkFrame *f)
{
    VkResult r = vkResetCommandBuffer(f->cmd, 0);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetCommandBuffer(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkCommandBufferBeginInfo bi;
    memset(&bi, 0, sizeof bi);
    bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    r = vkBeginCommandBuffer(f->cmd, &bi);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkBeginCommandBuffer(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    int grouped = f->layerCount > 0u && f->drawCount > 0u && f->vertexCount > 0u;
    if (grouped) {
        uint32_t maxDepth = 0u;
        for (uint32_t g = 0u; g < f->layerCount; ++g) {
            if (f->layerDepths[g] > maxDepth) maxDepth = f->layerDepths[g];
        }
        int status = cjgui_vk_group_ensure_composite_pipeline(gpu);
        if (status == CJGUI_LINUX_GPU_OK) {
            int ensurePool = cjgui_vk_group_ensure_descriptor_pool(gpu);
            if (ensurePool != CJGUI_LINUX_GPU_OK) status = ensurePool;
        }
        for (uint32_t level = 0u; status == CJGUI_LINUX_GPU_OK && level <= maxDepth; ++level) {
            status = cjgui_vk_group_ensure_target(gpu, gpu->currentSlot, level);
        }
        if (status != CJGUI_LINUX_GPU_OK) {
            // 组资源失败时不能画半帧：放弃本帧，交由上层按失败处理。
            vkEndCommandBuffer(f->cmd);
            return status;
        }
        CjguiVkRecordTarget scene;
        scene.offscreen = 0;
        scene.level = 0u;
        scene.framebuffer = gpu->swapchain.framebuffers[gpu->currentImage];
        cjgui_vk_record_layer(gpu, f, UINT32_MAX, scene.framebuffer, 0u, 0);
    } else {
        // 无组帧保持原路径：一次 clear pass 画完全部 draw。
        CjguiVkRecordTarget scene;
        scene.offscreen = 0;
        scene.level = 0u;
        scene.framebuffer = gpu->swapchain.framebuffers[gpu->currentImage];
        cjgui_vk_record_begin_target(gpu, f, &scene, 1);
        for (uint32_t i = 0u; i < f->drawCount; ++i) {
            cjgui_vk_record_real_draw(gpu, f, &f->draws[i]);
        }
        if (f->drawCount == 0u) {
            // 只清屏：begin 已经执行 clear，直接结束。
        }
        cjgui_vk_record_end_target(f);
    }

    r = vkEndCommandBuffer(f->cmd);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkEndCommandBuffer(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

// 只有提交成功的帧才把图片代记为“最后使用于该提交”。描述集与纹理代一一
// 对应；图集描述集（VK_NULL_HANDLE）不算图片使用。
static void cjgui_vk_note_frame_image_uses(CjguiLinuxGpu *gpu, CjguiVkFrame *f)
{
    for (uint32_t d = 0u; d < f->drawCount; d += 1u) {
        VkDescriptorSet descriptor = f->draws[d].descriptor;
        if (descriptor == VK_NULL_HANDLE) continue;
        for (uint32_t slot = 0u; slot < CJGUI_VK_IMAGE_SLOTS; slot += 1u) {
            CjguiVkImageTexture *texture = gpu->imageSlots[slot];
            if (texture != NULL && texture->descriptor == descriptor) {
                texture->hasLastUse = 1;
                texture->lastUseSlot = (uint32_t)(f - gpu->frames);
                texture->lastUseSerial = f->submittedSerial;
            }
        }
    }
}

static void cjgui_vk_note_active_frame_use(CjguiLinuxGpu *gpu, CjguiVkImageTexture *texture)
{
    if (!gpu->frameActive || texture == NULL) return;
    CjguiVkFrame *f = &gpu->frames[gpu->currentSlot];
    for (uint32_t d = 0u; d < f->drawCount; d += 1u) {
        if (f->draws[d].descriptor != VK_NULL_HANDLE &&
            f->draws[d].descriptor == texture->descriptor) {
            texture->hasLastUse = 1;
            texture->lastUseSlot = gpu->currentSlot;
            texture->lastUseSerial = gpu->frameSerial;
            return;
        }
    }
}

int cjgui_linux_gpu_end_frame(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (!gpu->frameActive) {
        fprintf(stderr, "cjgui_linux_vulkan: end_frame without begin_frame\n");
        return CJGUI_LINUX_GPU_INVALID;
    }

    CjguiVkFrame *f = &gpu->frames[gpu->currentSlot];
    uint32_t imageIndex = gpu->currentImage;
    gpu->frameActive = 0;

    // 顶点数据写入本 slot 的持久映射缓冲：begin_frame 已回收该 slot 的 fence，
    // 这里不会有任何在途提交还在读它。
    if (f->vertexCount > 0u) {
        VkDeviceSize need = (VkDeviceSize)f->vertexCount * sizeof(CjguiLinuxGpuVertex);
        int st = cjgui_vk_ensure_vertex_capacity(gpu, f, need);
        if (st != CJGUI_LINUX_GPU_OK) {
            gpu->swapchainUsable = 0;
            return st;
        }
        memcpy(f->vertexMapped, f->cpuVerts, (size_t)need);
        cjgui_vk_flush_range(gpu->device, f->vertexMemory, 0, need, f->vertexCoherent);
    }

    int st = cjgui_vk_record_frame(gpu, f);
    if (st != CJGUI_LINUX_GPU_OK) {
        gpu->swapchainUsable = 0;
        return st;
    }

    VkPipelineStageFlags waitStage = VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT;
    VkSubmitInfo si;
    memset(&si, 0, sizeof si);
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.waitSemaphoreCount = 1;
    si.pWaitSemaphores = &f->imageAvailable;
    si.pWaitDstStageMask = &waitStage;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &f->cmd;
    si.signalSemaphoreCount = 1;
    si.pSignalSemaphores = &gpu->swapchain.renderFinished[imageIndex];

    VkResult r = vkResetFences(gpu->device, 1, &f->fence);
    if (r != VK_SUCCESS) {
        gpu->swapchainUsable = 0;
        return cjgui_vk_fail("vkResetFences(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
    r = vkQueueSubmit(gpu->queue, 1, &si, f->fence);
    if (r != VK_SUCCESS) {
        gpu->swapchainUsable = 0;
        return cjgui_vk_fail("vkQueueSubmit(frame)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    }
    f->fencePending = 1;
    // 记录本次提交的真实序号；下一次复用该 slot 等到的 fence 完成的就是它。
    f->submittedSerial = gpu->frameSerial;
    f->hasSubmitted = 1;
    // 提交已成功，才把本帧引用的图片代绑定到这个具体序号。
    cjgui_vk_note_frame_image_uses(gpu, f);

    VkPresentInfoKHR pi;
    memset(&pi, 0, sizeof pi);
    pi.sType = VK_STRUCTURE_TYPE_PRESENT_INFO_KHR;
    pi.waitSemaphoreCount = 1;
    pi.pWaitSemaphores = &gpu->swapchain.renderFinished[imageIndex];
    pi.swapchainCount = 1;
    pi.pSwapchains = &gpu->swapchain.handle;
    pi.pImageIndices = &imageIndex;

    VkResult pr = vkQueuePresentKHR(gpu->queue, &pi);
    gpu->frameSerial += 1u;

    if (pr == VK_SUCCESS) {
        gpu->frameIndex += 1u;
        gpu->presentCount += 1u;
        return CJGUI_LINUX_GPU_OK;
    }
    if (pr == VK_SUBOPTIMAL_KHR) {
        // 本帧已经呈现，交换链需要在随后重建。
        gpu->frameIndex += 1u;
        gpu->presentCount += 1u;
        return CJGUI_LINUX_GPU_SUBOPTIMAL;
    }
    if (pr == VK_ERROR_OUT_OF_DATE_KHR) {
        gpu->swapchainUsable = 0;
        // Even when no image can be shown, WSI can enqueue the semaphore wait.
        // Complete it before rebuilding and destroying this chain's semaphores.
        VkResult idle = vkQueueWaitIdle(gpu->queue);
        if (idle != VK_SUCCESS)
            return cjgui_vk_fail("vkQueueWaitIdle(refused present)", idle, CJGUI_LINUX_GPU_DEVICE_FAILED);
        return CJGUI_LINUX_GPU_OUT_OF_DATE;
    }
    gpu->swapchainUsable = 0;
    return cjgui_vk_fail("vkQueuePresentKHR", pr, CJGUI_LINUX_GPU_SWAPCHAIN_FAILED);
}

// ---------------------------------------------------------------------------
// 图集上传
// ---------------------------------------------------------------------------

int cjgui_linux_gpu_upload_atlas(CjguiLinuxGpu *gpu, int x, int y, int width, int height,
                                 const uint8_t *rgba)
{
    if (gpu == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (gpu->device == VK_NULL_HANDLE || gpu->atlasImage == VK_NULL_HANDLE) return CJGUI_LINUX_GPU_INVALID;
    return cjgui_vk_atlas_upload(gpu->device, gpu->queue, gpu->atlasImage, &gpu->atlasLayout, &gpu->uploadRing, x, y, width, height, rgba);
}

// ---------------------------------------------------------------------------
// 图片纹理槽
// ---------------------------------------------------------------------------

static void cjgui_vk_image_texture_destroy(CjguiLinuxGpu *gpu, CjguiVkImageTexture *texture)
{
    if (gpu == NULL || texture == NULL) return;
    if (texture->descriptor != VK_NULL_HANDLE && gpu->imageDescriptorPool != VK_NULL_HANDLE) {
        (void)vkFreeDescriptorSets(gpu->device, gpu->imageDescriptorPool, 1, &texture->descriptor);
    }
    if (texture->view != VK_NULL_HANDLE) vkDestroyImageView(gpu->device, texture->view, NULL);
    if (texture->image != VK_NULL_HANDLE) vkDestroyImage(gpu->device, texture->image, NULL);
    if (texture->memory != VK_NULL_HANDLE) vkFreeMemory(gpu->device, texture->memory, NULL);
    if (texture->stagingBytes > 0u) {
        if (gpu->imageStagingBytes >= texture->stagingBytes) {
            gpu->imageStagingBytes -= texture->stagingBytes;
        }
        texture->stagingBytes = 0u;
    }
    cjgui_vk_destroy_mapped_buffer(gpu, &texture->staging, &texture->stagingMemory, &texture->stagingMapped);
    free(texture);
}

static int cjgui_vk_image_trace_enabled(void)
{
    return getenv("CJGUI_LINUX_GPU_TRACE") != NULL;
}

static void cjgui_vk_reclaim_images(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return;
    CjguiVkImageTexture **link = &gpu->retiredImages;
    while (*link != NULL) {
        CjguiVkImageTexture *texture = *link;
        // image 的 upload 若尚未由具体上传序号证明完成，不能销毁；staging
        // 也只在该证明成立后才释放。
        if (!cjgui_vk_texture_upload_complete(gpu, texture)) {
            link = &texture->nextRetired;
            continue;
        }
        // 只有实际被绘制过才需要帧完成证明；证明必须来自提交该次绘制的
        // 同一个 frame slot，并覆盖该次提交序号。slot/fence 复用后旧序号
        // 仍按已记录的 completedSerial 比较，不会把新提交当旧代的证明。
        if (texture->hasLastUse) {
            if (texture->lastUseSlot >= CJGUI_VK_IN_FLIGHT) {
                link = &texture->nextRetired;
                continue;
            }
            CjguiVkFrame *useFrame = &gpu->frames[texture->lastUseSlot];
            if (!useFrame->hasCompleted ||
                useFrame->completedSerial < texture->lastUseSerial) {
                link = &texture->nextRetired;
                continue;
            }
        }
        *link = texture->nextRetired;
        gpu->imageReclaimCount += 1u;
        gpu->lastReclaimSerial = texture->hasLastUse ? texture->lastUseSerial : 0u;
        if (cjgui_vk_image_trace_enabled()) {
            fprintf(stderr,
                    "CJGUI_LINUX_GPU reclaim_image size=%ux%u has_use=%d last_use_slot=%u "
                    "last_use_serial=%llu upload_serial=%llu\n",
                    texture->width, texture->height, texture->hasLastUse,
                    texture->lastUseSlot,
                    (unsigned long long)texture->lastUseSerial,
                    (unsigned long long)texture->uploadSerial);
        }
        cjgui_vk_image_texture_destroy(gpu, texture);
    }
}

// 图片资源维护点：只轮询真实 fence，不等待设备。上传 fence 覆盖具体上传序号；
// 帧 fence 覆盖具体 frame 提交序号。即使 slot/fence 已复用，已完成序号仍可
// 用来证明旧代的上传/最后使用。
void cjgui_linux_gpu_pump_image_resources(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL || gpu->device == VK_NULL_HANDLE) return;

    for (uint32_t i = 0u; i < CJGUI_VK_IN_FLIGHT; i += 1u) {
        CjguiVkFrame *f = &gpu->frames[i];
        if (!f->fencePending) continue;
        VkResult r = vkGetFenceStatus(gpu->device, f->fence);
        if (r == VK_SUCCESS) {
            if (f->submittedSerial > f->completedSerial) {
                f->completedSerial = f->submittedSerial;
            }
            f->hasCompleted = 1;
            f->fencePending = 0;   // 提交路径复用前会自行 reset
        } else if (r != VK_NOT_READY) {
            fprintf(stderr, "cjgui_linux_vulkan: vkGetFenceStatus(frame) failed (%d)\n", (int)r);
        }
    }

    for (uint32_t i = 0u; i < CJGUI_VK_UPLOAD_SLOTS; i += 1u) {
        CjguiVkUpload *u = &gpu->uploadRing.slots[i];
        if (!u->fencePending) continue;
        VkResult r = vkGetFenceStatus(gpu->device, u->fence);
        if (r == VK_SUCCESS) {
            cjgui_vk_upload_note_completed(u);
        } else if (r != VK_NOT_READY) {
            fprintf(stderr, "cjgui_linux_vulkan: vkGetFenceStatus(upload) failed (%d)\n", (int)r);
        }
    }

    for (uint32_t i = 0u; i < CJGUI_VK_IMAGE_SLOTS; i += 1u) {
        cjgui_vk_release_texture_staging(gpu, gpu->imageSlots[i]);
    }
    for (CjguiVkImageTexture *texture = gpu->retiredImages; texture != NULL;
         texture = texture->nextRetired) {
        cjgui_vk_release_texture_staging(gpu, texture);
    }
    cjgui_vk_reclaim_images(gpu);
}

// 某纹理的上传提交是否已由对应 slot 的真实 fence 证明完成。slot 会复用，
// 所以比较的是该次上传的全局序号，而不是“fence 现在是否 signaled”。
static int cjgui_vk_texture_upload_complete(const CjguiLinuxGpu *gpu,
                                             const CjguiVkImageTexture *texture)
{
    if (gpu == NULL || texture == NULL || texture->uploadSerial == 0u) return 0;
    if (texture->uploadSlot >= CJGUI_VK_UPLOAD_SLOTS) return 0;
    return gpu->uploadRing.slots[texture->uploadSlot].completedSerial >= texture->uploadSerial;
}

static void cjgui_vk_release_texture_staging(CjguiLinuxGpu *gpu, CjguiVkImageTexture *texture)
{
    if (gpu == NULL || texture == NULL || texture->staging == VK_NULL_HANDLE) return;
    if (!cjgui_vk_texture_upload_complete(gpu, texture)) return;
    uint64_t bytes = (uint64_t)texture->stagingBytes;
    texture->stagingBytes = 0u;
    if (gpu->imageStagingBytes >= bytes) gpu->imageStagingBytes -= bytes;
    gpu->imageStagingReleaseCount += 1u;
    if (cjgui_vk_image_trace_enabled()) {
        fprintf(stderr,
                "CJGUI_LINUX_GPU release_staging size=%ux%u bytes=%llu upload_serial=%llu "
                "completed_serial=%llu\n",
                texture->width, texture->height, (unsigned long long)bytes,
                (unsigned long long)texture->uploadSerial,
                (unsigned long long)gpu->uploadRing.slots[texture->uploadSlot].completedSerial);
    }
    cjgui_vk_destroy_mapped_buffer(gpu, &texture->staging, &texture->stagingMemory,
                                   &texture->stagingMapped);
}

static int cjgui_vk_image_submit(CjguiLinuxGpu *gpu, CjguiVkImageTexture *texture,
                                 uint32_t width, uint32_t height, const uint8_t *rgba)
{
    VkDeviceSize bytes = (VkDeviceSize)width * (VkDeviceSize)height * 4u;
    int coherent = 0;
    int st = cjgui_vk_create_mapped_buffer(gpu, bytes, VK_BUFFER_USAGE_TRANSFER_SRC_BIT,
                                           "vkCreateBuffer(image staging)", &texture->staging,
                                           &texture->stagingMemory, &texture->stagingMapped, &coherent);
    if (st != CJGUI_LINUX_GPU_OK) return st;
    texture->stagingBytes = bytes;
    gpu->imageStagingBytes += (uint64_t)bytes;
    memcpy(texture->stagingMapped, rgba, (size_t)bytes);
    cjgui_vk_flush_range(gpu->device, texture->stagingMemory, 0, bytes, coherent);

    CjguiVkUpload *u = cjgui_vk_claim_upload_slot(gpu->device, &gpu->uploadRing);
    if (u == NULL) return cjgui_vk_fail("upload slot", VK_ERROR_UNKNOWN, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkResult r = vkResetCommandBuffer(u->cmd, 0);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetCommandBuffer(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    VkCommandBufferBeginInfo bi;
    memset(&bi, 0, sizeof bi);
    bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    r = vkBeginCommandBuffer(u->cmd, &bi);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkBeginCommandBuffer(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkImageMemoryBarrier barrier;
    memset(&barrier, 0, sizeof barrier);
    barrier.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
    barrier.srcAccessMask = 0;
    barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.oldLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.image = texture->image;
    barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    barrier.subresourceRange.levelCount = 1;
    barrier.subresourceRange.layerCount = 1;
    vkCmdPipelineBarrier(u->cmd, VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT,
                         0, 0, NULL, 0, NULL, 1, &barrier);

    VkBufferImageCopy region;
    memset(&region, 0, sizeof region);
    region.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    region.imageSubresource.layerCount = 1;
    region.imageExtent.width = width;
    region.imageExtent.height = height;
    region.imageExtent.depth = 1;
    vkCmdCopyBufferToImage(u->cmd, texture->staging, texture->image,
                           VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);

    barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
    barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    vkCmdPipelineBarrier(u->cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT,
                         0, 0, NULL, 0, NULL, 1, &barrier);

    r = vkEndCommandBuffer(u->cmd);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkEndCommandBuffer(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkSubmitInfo si;
    memset(&si, 0, sizeof si);
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &u->cmd;
    r = vkResetFences(gpu->device, 1, &u->fence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetFences(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    r = vkQueueSubmit(gpu->queue, 1, &si, u->fence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkQueueSubmit(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    // 把这次上传绑定到具体提交序号：slot/fence 之后会复用，只有该序号被
    // completedSerial 覆盖，才能释放本代 staging 或销毁其 image。
    u->submittedSerial = ++gpu->uploadRing.serial;
    u->fencePending = 1;
    texture->uploadSlot = (uint32_t)(u - gpu->uploadRing.slots);
    texture->uploadSerial = u->submittedSerial;
    return CJGUI_LINUX_GPU_OK;
}

static CjguiVkImageTexture *cjgui_vk_create_image_texture(CjguiLinuxGpu *gpu, uint32_t width,
                                                          uint32_t height, const uint8_t *rgba,
                                                          int *outStatus)
{
    if (outStatus) *outStatus = CJGUI_LINUX_GPU_DEVICE_FAILED;
    CjguiVkImageTexture *texture = (CjguiVkImageTexture *)calloc(1, sizeof(CjguiVkImageTexture));
    if (texture == NULL) return NULL;
    texture->width = width;
    texture->height = height;

    VkImageCreateInfo ici;
    memset(&ici, 0, sizeof ici);
    ici.sType = VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO;
    ici.imageType = VK_IMAGE_TYPE_2D;
    ici.format = VK_FORMAT_R8G8B8A8_UNORM;
    ici.extent.width = width;
    ici.extent.height = height;
    ici.extent.depth = 1;
    ici.mipLevels = 1;
    ici.arrayLayers = 1;
    ici.samples = VK_SAMPLE_COUNT_1_BIT;
    ici.tiling = VK_IMAGE_TILING_OPTIMAL;
    ici.usage = VK_IMAGE_USAGE_TRANSFER_DST_BIT | VK_IMAGE_USAGE_SAMPLED_BIT;
    ici.sharingMode = VK_SHARING_MODE_EXCLUSIVE;
    ici.initialLayout = VK_IMAGE_LAYOUT_UNDEFINED;
    VkResult r = vkCreateImage(gpu->device, &ici, NULL, &texture->image);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkCreateImage(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }

    VkMemoryRequirements req;
    vkGetImageMemoryRequirements(gpu->device, texture->image, &req);
    uint32_t typeIndex = 0;
    if (cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT,
                                  0u, &typeIndex) != 0 &&
        cjgui_vk_find_memory_type(gpu, req.memoryTypeBits, VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT,
                                  0u, &typeIndex) != 0) {
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }
    VkMemoryAllocateInfo mai;
    memset(&mai, 0, sizeof mai);
    mai.sType = VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO;
    mai.allocationSize = req.size;
    mai.memoryTypeIndex = typeIndex;
    r = vkAllocateMemory(gpu->device, &mai, NULL, &texture->memory);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkAllocateMemory(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }
    r = vkBindImageMemory(gpu->device, texture->image, texture->memory, 0);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkBindImageMemory(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }

    VkImageViewCreateInfo vci;
    memset(&vci, 0, sizeof vci);
    vci.sType = VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO;
    vci.image = texture->image;
    vci.viewType = VK_IMAGE_VIEW_TYPE_2D;
    vci.format = VK_FORMAT_R8G8B8A8_UNORM;
    vci.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    vci.subresourceRange.levelCount = 1;
    vci.subresourceRange.layerCount = 1;
    r = vkCreateImageView(gpu->device, &vci, NULL, &texture->view);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkCreateImageView(image)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }

    // 这里没有“覆盖退休点”的 fence 完成信息（上传点在帧外，frameSerial 只能
    // 说明提交过哪些帧），不能借此回收旧代。回收统一放在 begin_frame 等到真实
    // 提交 fence 之后；池 64 套对 16 个活跃槽 + 每帧回收量足够。
    VkDescriptorSetAllocateInfo ai;
    memset(&ai, 0, sizeof ai);
    ai.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO;
    ai.descriptorPool = gpu->imageDescriptorPool;
    ai.descriptorSetCount = 1;
    ai.pSetLayouts = &gpu->descriptorSetLayout;
    r = vkAllocateDescriptorSets(gpu->device, &ai, &texture->descriptor);
    if (r != VK_SUCCESS) {
        cjgui_vk_fail("vkAllocateDescriptorSets(image)", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }
    VkDescriptorImageInfo imageInfo;
    memset(&imageInfo, 0, sizeof imageInfo);
    imageInfo.sampler = gpu->sampler;
    imageInfo.imageView = texture->view;
    imageInfo.imageLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    VkWriteDescriptorSet write;
    memset(&write, 0, sizeof write);
    write.sType = VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET;
    write.dstSet = texture->descriptor;
    write.dstBinding = 0;
    write.descriptorCount = 1;
    write.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    write.pImageInfo = &imageInfo;
    vkUpdateDescriptorSets(gpu->device, 1, &write, 0, NULL);

    int submit = cjgui_vk_image_submit(gpu, texture, width, height, rgba);
    if (submit != CJGUI_LINUX_GPU_OK) {
        cjgui_vk_image_texture_destroy(gpu, texture);
        return NULL;
    }
    if (outStatus) *outStatus = CJGUI_LINUX_GPU_OK;
    return texture;
}

int cjgui_linux_gpu_upload_image(CjguiLinuxGpu *gpu, uint32_t slot, uint32_t width, uint32_t height,
                                 const uint8_t *rgba)
{
    if (gpu == NULL || gpu->device == VK_NULL_HANDLE || rgba == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (slot >= CJGUI_VK_IMAGE_SLOTS || width == 0u || height == 0u) return CJGUI_LINUX_GPU_INVALID;
    if (gpu->frameActive) {
        fprintf(stderr, "cjgui_linux_vulkan: image upload inside a frame\n");
        return CJGUI_LINUX_GPU_INVALID;
    }
    int status = CJGUI_LINUX_GPU_DEVICE_FAILED;
    CjguiVkImageTexture *texture = cjgui_vk_create_image_texture(gpu, width, height, rgba, &status);
    if (texture == NULL) return status;
    CjguiVkImageTexture *previous = gpu->imageSlots[slot];
    if (previous != NULL) {
        previous->nextRetired = gpu->retiredImages;
        gpu->retiredImages = previous;
        gpu->imageRetireCount += 1u;
        if (cjgui_vk_image_trace_enabled()) {
            fprintf(stderr,
                    "CJGUI_LINUX_GPU retire_image slot=%u size=%ux%u has_use=%d "
                    "last_use_serial=%llu upload_serial=%llu\n",
                    slot, previous->width, previous->height, previous->hasLastUse,
                    (unsigned long long)previous->lastUseSerial,
                    (unsigned long long)previous->uploadSerial);
        }
    }
    gpu->imageSlots[slot] = texture;
    return CJGUI_LINUX_GPU_OK;
}

void cjgui_linux_gpu_release_image(CjguiLinuxGpu *gpu, uint32_t slot)
{
    if (gpu == NULL || slot >= CJGUI_VK_IMAGE_SLOTS) return;
    CjguiVkImageTexture *texture = gpu->imageSlots[slot];
    if (texture == NULL) return;
    // 在帧内释放属于异常调用：仍把当前帧已记录的引用算作最后使用，不能让
    // 旧代在本帧提交/完成前被回收。
    cjgui_vk_note_active_frame_use(gpu, texture);
    gpu->imageSlots[slot] = NULL;
    texture->nextRetired = gpu->retiredImages;
    gpu->retiredImages = texture;
    gpu->imageRetireCount += 1u;
    if (cjgui_vk_image_trace_enabled()) {
        fprintf(stderr,
                "CJGUI_LINUX_GPU retire_image slot=%u size=%ux%u has_use=%d "
                "last_use_serial=%llu upload_serial=%llu\n",
                slot, texture->width, texture->height, texture->hasLastUse,
                (unsigned long long)texture->lastUseSerial,
                (unsigned long long)texture->uploadSerial);
    }
}

uint64_t cjgui_linux_gpu_image_texture_bytes(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return 0u;
    uint64_t total = 0u;
    for (uint32_t i = 0u; i < CJGUI_VK_IMAGE_SLOTS; i += 1u) {
        CjguiVkImageTexture *texture = gpu->imageSlots[i];
        if (texture != NULL) total += (uint64_t)texture->width * (uint64_t)texture->height * 4u;
    }
    return total;
}

uint64_t cjgui_linux_gpu_image_retired_bytes(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return 0u;
    uint64_t total = 0u;
    for (CjguiVkImageTexture *texture = gpu->retiredImages; texture != NULL;
         texture = texture->nextRetired) {
        total += (uint64_t)texture->width * (uint64_t)texture->height * 4u;
    }
    return total;
}

uint64_t cjgui_linux_gpu_image_staging_bytes(CjguiLinuxGpu *gpu)
{
    return gpu != NULL ? gpu->imageStagingBytes : 0u;
}

uint64_t cjgui_linux_gpu_image_staging_release_count(CjguiLinuxGpu *gpu)
{
    return gpu != NULL ? gpu->imageStagingReleaseCount : 0u;
}

uint64_t cjgui_linux_gpu_image_retire_count(CjguiLinuxGpu *gpu)
{
    return gpu != NULL ? gpu->imageRetireCount : 0u;
}

uint64_t cjgui_linux_gpu_image_reclaim_count(CjguiLinuxGpu *gpu)
{
    return gpu != NULL ? gpu->imageReclaimCount : 0u;
}

uint64_t cjgui_linux_gpu_image_last_reclaim_serial(CjguiLinuxGpu *gpu)
{
    return gpu != NULL ? gpu->lastReclaimSerial : UINT64_MAX;
}

// ---------------------------------------------------------------------------
// 查询
// ---------------------------------------------------------------------------

uint32_t cjgui_linux_gpu_drawable_width(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return 0u;
    return gpu->swapchain.extent.width;
}

uint32_t cjgui_linux_gpu_drawable_height(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return 0u;
    return gpu->swapchain.extent.height;
}

double cjgui_linux_gpu_scale(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return 1.0;
    if (gpu->logicalWidth > 0u && gpu->swapchain.extent.width > 0u) {
        return (double)gpu->swapchain.extent.width / (double)gpu->logicalWidth;
    }
    return gpu->windowScale > 0.0 ? gpu->windowScale : 1.0;
}

uint64_t cjgui_linux_gpu_frame_index(CjguiLinuxGpu *gpu)
{
    if (gpu == NULL) return 0u;
    return gpu->frameIndex;
}
