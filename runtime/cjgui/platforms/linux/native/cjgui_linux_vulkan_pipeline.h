// Private graphics factories; ownership of outputs stays with the GPU session.
#ifndef CJGUI_LINUX_VULKAN_PIPELINE_H
#define CJGUI_LINUX_VULKAN_PIPELINE_H
#include <vulkan/vulkan.h>
__attribute__((visibility("hidden"))) int cjgui_vk_create_color_render_pass(VkDevice device, VkFormat format, VkImageLayout initialLayout, VkAttachmentLoadOp loadOp, VkImageLayout finalLayout, VkRenderPass *out);
__attribute__((visibility("hidden"))) int cjgui_vk_create_descriptor_layout(VkDevice device, VkDescriptorSetLayout *descriptorSetLayout, VkPipelineLayout *pipelineLayout);
__attribute__((visibility("hidden"))) int cjgui_vk_build_graphics_pipeline(VkDevice device, VkPipelineLayout pipelineLayout, VkRenderPass renderPass, int premultiplied, VkPipeline *out);
#endif
