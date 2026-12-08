// Private live upload ring. Slots remain embedded in the owning GPU session.
#ifndef CJGUI_LINUX_VULKAN_UPLOAD_H
#define CJGUI_LINUX_VULKAN_UPLOAD_H
#include <stdint.h>
#include <vulkan/vulkan.h>
#define CJGUI_VK_UPLOAD_SLOTS 3u
// 上传 staging slot：持久映射 + 自己的 fence。fence 会随 slot 复用，
// submittedSerial/completedSerial 是该 fence 当前那次提交的全局序号；
// 只有 completedSerial 覆盖某个上传序号，才证明那次上传已完成。
typedef struct CjguiVkUpload {
    VkCommandBuffer cmd;
    VkFence fence;
    VkBuffer staging;
    VkDeviceMemory stagingMemory;
    void *mapped;
    VkDeviceSize bytes;
    int coherent;
    int fencePending;
    uint64_t submittedSerial;
    uint64_t completedSerial;
} CjguiVkUpload;

typedef struct CjguiVkUploadRing {
    CjguiVkUpload slots[CJGUI_VK_UPLOAD_SLOTS];
    uint32_t next;
    uint64_t serial;
} CjguiVkUploadRing;
__attribute__((visibility("hidden"))) void cjgui_vk_flush_range(VkDevice device, VkDeviceMemory memory, VkDeviceSize offset, VkDeviceSize size, int coherent);
__attribute__((visibility("hidden"))) void cjgui_vk_upload_note_completed(CjguiVkUpload *slot);
__attribute__((visibility("hidden"))) CjguiVkUpload *cjgui_vk_claim_upload_slot(VkDevice device, CjguiVkUploadRing *ring);
__attribute__((visibility("hidden"))) int cjgui_vk_atlas_upload(VkDevice device, VkQueue queue, VkImage atlasImage, VkImageLayout *atlasLayout, CjguiVkUploadRing *ring, int x, int y, int width, int height, const uint8_t *rgba);
#endif
