// Upload ring selection, fence completion and atlas submission. The owner
// creates/destroys slots and supplies the live ring; this module retains none.
#include "cjgui_linux_vulkan_upload.h"
#include "cjgui_linux_vulkan_device.h"
#include "cjgui_linux_vulkan.h"
#include "cjgui_linux_text.h"
#include <stdio.h>
#include <string.h>

void cjgui_vk_upload_note_completed(CjguiVkUpload *u)
{
    if (u->submittedSerial > u->completedSerial) u->completedSerial = u->submittedSerial;
    u->fencePending = 0;
}

CjguiVkUpload *cjgui_vk_claim_upload_slot(VkDevice device, CjguiVkUploadRing *ring)
{
    // 优先已回收的；全在途时只等最老的一个（与图集上传同一策略，不等待设备）。
    CjguiVkUpload *chosen = NULL;
    for (uint32_t i = 0; i < CJGUI_VK_UPLOAD_SLOTS; ++i) {
        CjguiVkUpload *cand = &ring->slots[ring->next];
        ring->next = (ring->next + 1u) % CJGUI_VK_UPLOAD_SLOTS;
        if (!cand->fencePending) {
            chosen = cand;
            break;
        }
        VkResult sr = vkGetFenceStatus(device, cand->fence);
        if (sr == VK_SUCCESS) {
            cjgui_vk_upload_note_completed(cand);
            chosen = cand;
            break;
        }
        if (sr != VK_NOT_READY) return NULL;
        chosen = cand;
    }
    if (chosen == NULL) chosen = &ring->slots[0];
    if (chosen->fencePending) {
        VkResult wr = vkWaitForFences(device, 1, &chosen->fence, VK_TRUE, UINT64_MAX);
        if (wr != VK_SUCCESS) return NULL;
        VkResult rr = vkResetFences(device, 1, &chosen->fence);
        if (rr != VK_SUCCESS) return NULL;
        cjgui_vk_upload_note_completed(chosen);
    }
    return chosen;
}

int cjgui_vk_atlas_upload(VkDevice device, VkQueue queue, VkImage atlasImage, VkImageLayout *atlasLayout, CjguiVkUploadRing *ring, int x, int y, int width, int height,
                                 const uint8_t *rgba)
{
    if (rgba == NULL) return CJGUI_LINUX_GPU_INVALID;
    if (width <= 0 || height <= 0) return CJGUI_LINUX_GPU_OK;

    uint32_t side = CJGUI_LINUX_ATLAS_SIDE;
    if (x < 0 || y < 0 || (uint32_t)x >= side || (uint32_t)y >= side) {
        fprintf(stderr, "cjgui_linux_vulkan: atlas upload origin (%d,%d) outside %ux%u\n", x, y, side, side);
        return CJGUI_LINUX_GPU_INVALID;
    }
    if ((uint32_t)x + (uint32_t)width > side) width = (int)(side - (uint32_t)x);
    if ((uint32_t)y + (uint32_t)height > side) height = (int)(side - (uint32_t)y);
    if (width <= 0 || height <= 0) return CJGUI_LINUX_GPU_OK;

    // 选一个 staging slot：优先已回收的，全在途时只等最老的那个（不 vkQueueWaitIdle）。
    CjguiVkUpload *u = cjgui_vk_claim_upload_slot(device, ring);
    if (u == NULL) return cjgui_vk_fail("upload slot", VK_ERROR_UNKNOWN, CJGUI_LINUX_GPU_DEVICE_FAILED);

    // 持久映射内存：整块写进 staging，再由 GPU 拷进图集。
    uint8_t *dst = (uint8_t *)u->mapped;
    size_t rowBytes = (size_t)width * 4u;
    for (int row = 0; row < height; ++row) {
        memcpy(dst + (size_t)row * rowBytes, rgba + (size_t)row * rowBytes, rowBytes);
    }
    cjgui_vk_flush_range(device, u->stagingMemory, 0, (VkDeviceSize)rowBytes * (VkDeviceSize)height, u->coherent);

    VkResult r = vkResetCommandBuffer(u->cmd, 0);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetCommandBuffer(upload)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    VkCommandBufferBeginInfo bi;
    memset(&bi, 0, sizeof bi);
    bi.sType = VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO;
    bi.flags = VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT;
    r = vkBeginCommandBuffer(u->cmd, &bi);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkBeginCommandBuffer(upload)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    // 先转 TRANSFER_DST：srcStage 覆盖此前已提交到本队列的全部工作（含上一帧的
    // 片元采样与颜色写入），队列提交顺序保证 barrier 能看到它们。
    VkImageMemoryBarrier barrier;
    memset(&barrier, 0, sizeof barrier);
    barrier.sType = VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER;
    // 首次上传时图集仍是 UNDEFINED（创建时的 initialLayout），必须从 UNDEFINED 起转，
    // 且此时 srcAccessMask 必须为 0（没有需要可见的既有写入）。
    barrier.srcAccessMask = (*atlasLayout) == VK_IMAGE_LAYOUT_UNDEFINED
                                ? 0
                                : (VK_ACCESS_MEMORY_WRITE_BIT | VK_ACCESS_MEMORY_READ_BIT);
    barrier.dstAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.oldLayout = (*atlasLayout);
    barrier.newLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    barrier.srcQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
    barrier.image = atlasImage;
    barrier.subresourceRange.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    barrier.subresourceRange.baseMipLevel = 0;
    barrier.subresourceRange.levelCount = 1;
    barrier.subresourceRange.baseArrayLayer = 0;
    barrier.subresourceRange.layerCount = 1;
    vkCmdPipelineBarrier(u->cmd, VK_PIPELINE_STAGE_ALL_COMMANDS_BIT, VK_PIPELINE_STAGE_TRANSFER_BIT, 0, 0, NULL,
                         0, NULL, 1, &barrier);

    VkBufferImageCopy region;
    memset(&region, 0, sizeof region);
    region.bufferOffset = 0;
    region.bufferRowLength = 0;
    region.bufferImageHeight = 0;
    region.imageSubresource.aspectMask = VK_IMAGE_ASPECT_COLOR_BIT;
    region.imageSubresource.mipLevel = 0;
    region.imageSubresource.baseArrayLayer = 0;
    region.imageSubresource.layerCount = 1;
    region.imageOffset.x = x;
    region.imageOffset.y = y;
    region.imageOffset.z = 0;
    region.imageExtent.width = (uint32_t)width;
    region.imageExtent.height = (uint32_t)height;
    region.imageExtent.depth = 1;
    vkCmdCopyBufferToImage(u->cmd, u->staging, atlasImage, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &region);

    barrier.srcAccessMask = VK_ACCESS_TRANSFER_WRITE_BIT;
    barrier.dstAccessMask = VK_ACCESS_SHADER_READ_BIT;
    barrier.oldLayout = VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL;
    barrier.newLayout = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    vkCmdPipelineBarrier(u->cmd, VK_PIPELINE_STAGE_TRANSFER_BIT, VK_PIPELINE_STAGE_FRAGMENT_SHADER_BIT, 0, 0, NULL,
                         0, NULL, 1, &barrier);

    r = vkEndCommandBuffer(u->cmd);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkEndCommandBuffer(upload)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);

    VkSubmitInfo si;
    memset(&si, 0, sizeof si);
    si.sType = VK_STRUCTURE_TYPE_SUBMIT_INFO;
    si.commandBufferCount = 1;
    si.pCommandBuffers = &u->cmd;

    r = vkResetFences(device, 1, &u->fence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkResetFences(upload)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    r = vkQueueSubmit(queue, 1, &si, u->fence);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkQueueSubmit(upload)", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    // 该命令缓冲已在同一队列上排在后续提交之前，布局跟踪随之更新。
    (*atlasLayout) = VK_IMAGE_LAYOUT_SHADER_READ_ONLY_OPTIMAL;
    u->submittedSerial = ++ring->serial;
    u->fencePending = 1;
    return CJGUI_LINUX_GPU_OK;
}
