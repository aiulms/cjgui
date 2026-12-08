// Vulkan graphics pipeline and render-pass factories. The caller owns the
// created handles and controls their teardown and in-flight lifetimes.
#include "cjgui_linux_vulkan_pipeline.h"
#include "cjgui_linux_vulkan_device.h"
#include "cjgui_linux_vulkan.h"
#include <stddef.h>
#include <stdint.h>
#include <string.h>

#define CJGUI_VK_PUSH_BYTES 16u

// ---------------------------------------------------------------------------
// 内嵌 SPIR-V（由 ui.vert / ui.frag 用 glslangValidator -V 现场编译后内嵌，
// 运行时不读文件）
// ---------------------------------------------------------------------------

// ui.vert.spv  (2064 bytes, 516 words)
static const uint32_t kVertexShaderSpirv[] = {
    0x07230203u, 0x00010000u, 0x0008000bu, 0x00000049u, 0x00000000u, 0x00020011u, 0x00000001u, 0x0006000bu,
    0x00000001u, 0x4c534c47u, 0x6474732eu, 0x3035342eu, 0x00000000u, 0x0003000eu, 0x00000000u, 0x00000001u,
    0x000b000fu, 0x00000000u, 0x00000004u, 0x6e69616du, 0x00000000u, 0x0000001cu, 0x0000003au, 0x00000042u,
    0x00000043u, 0x00000045u, 0x00000047u, 0x00030003u, 0x00000002u, 0x000001c2u, 0x00040005u, 0x00000004u,
    0x6e69616du, 0x00000000u, 0x00030005u, 0x00000009u, 0x0063646eu, 0x00050005u, 0x0000000cu, 0x75676a43u,
    0x73755069u, 0x00000068u, 0x00060006u, 0x0000000cu, 0x00000000u, 0x77656976u, 0x74726f70u, 0x00000000u,
    0x00060006u, 0x0000000cu, 0x00000001u, 0x74786574u, 0x64657275u, 0x00000000u, 0x00050006u, 0x0000000cu,
    0x00000002u, 0x6461705fu, 0x00000000u, 0x00030005u, 0x0000000eu, 0x00006370u, 0x00050005u, 0x0000001cu,
    0x6f506e69u, 0x69746973u, 0x00006e6fu, 0x00060005u, 0x00000038u, 0x505f6c67u, 0x65567265u, 0x78657472u,
    0x00000000u, 0x00060006u, 0x00000038u, 0x00000000u, 0x505f6c67u, 0x7469736fu, 0x006e6f69u, 0x00070006u,
    0x00000038u, 0x00000001u, 0x505f6c67u, 0x746e696fu, 0x657a6953u, 0x00000000u, 0x00070006u, 0x00000038u,
    0x00000002u, 0x435f6c67u, 0x4470696cu, 0x61747369u, 0x0065636eu, 0x00070006u, 0x00000038u, 0x00000003u,
    0x435f6c67u, 0x446c6c75u, 0x61747369u, 0x0065636eu, 0x00030005u, 0x0000003au, 0x00000000u, 0x00030005u,
    0x00000042u, 0x00765576u, 0x00040005u, 0x00000043u, 0x76556e69u, 0x00000000u, 0x00040005u, 0x00000045u,
    0x6c6f4376u, 0x0000726fu, 0x00040005u, 0x00000047u, 0x6f436e69u, 0x00726f6cu, 0x00030047u, 0x0000000cu,
    0x00000002u, 0x00050048u, 0x0000000cu, 0x00000000u, 0x00000023u, 0x00000000u, 0x00050048u, 0x0000000cu,
    0x00000001u, 0x00000023u, 0x00000008u, 0x00050048u, 0x0000000cu, 0x00000002u, 0x00000023u, 0x0000000cu,
    0x00040047u, 0x0000001cu, 0x0000001eu, 0x00000000u, 0x00030047u, 0x00000038u, 0x00000002u, 0x00050048u,
    0x00000038u, 0x00000000u, 0x0000000bu, 0x00000000u, 0x00050048u, 0x00000038u, 0x00000001u, 0x0000000bu,
    0x00000001u, 0x00050048u, 0x00000038u, 0x00000002u, 0x0000000bu, 0x00000003u, 0x00050048u, 0x00000038u,
    0x00000003u, 0x0000000bu, 0x00000004u, 0x00040047u, 0x00000042u, 0x0000001eu, 0x00000000u, 0x00040047u,
    0x00000043u, 0x0000001eu, 0x00000001u, 0x00040047u, 0x00000045u, 0x0000001eu, 0x00000001u, 0x00040047u,
    0x00000047u, 0x0000001eu, 0x00000002u, 0x00020013u, 0x00000002u, 0x00030021u, 0x00000003u, 0x00000002u,
    0x00030016u, 0x00000006u, 0x00000020u, 0x00040017u, 0x00000007u, 0x00000006u, 0x00000002u, 0x00040020u,
    0x00000008u, 0x00000007u, 0x00000007u, 0x0004002bu, 0x00000006u, 0x0000000au, 0x00000000u, 0x0005002cu,
    0x00000007u, 0x0000000bu, 0x0000000au, 0x0000000au, 0x0005001eu, 0x0000000cu, 0x00000007u, 0x00000006u,
    0x00000006u, 0x00040020u, 0x0000000du, 0x00000009u, 0x0000000cu, 0x0004003bu, 0x0000000du, 0x0000000eu,
    0x00000009u, 0x00040015u, 0x0000000fu, 0x00000020u, 0x00000001u, 0x0004002bu, 0x0000000fu, 0x00000010u,
    0x00000000u, 0x00040015u, 0x00000011u, 0x00000020u, 0x00000000u, 0x0004002bu, 0x00000011u, 0x00000012u,
    0x00000000u, 0x00040020u, 0x00000013u, 0x00000009u, 0x00000006u, 0x00020014u, 0x00000016u, 0x0004002bu,
    0x00000006u, 0x0000001au, 0x40000000u, 0x00040020u, 0x0000001bu, 0x00000001u, 0x00000007u, 0x0004003bu,
    0x0000001bu, 0x0000001cu, 0x00000001u, 0x00040020u, 0x0000001du, 0x00000001u, 0x00000006u, 0x0004002bu,
    0x00000006u, 0x00000024u, 0x3f800000u, 0x00040020u, 0x00000026u, 0x00000007u, 0x00000006u, 0x0004002bu,
    0x00000011u, 0x00000028u, 0x00000001u, 0x00040017u, 0x00000036u, 0x00000006u, 0x00000004u, 0x0004001cu,
    0x00000037u, 0x00000006u, 0x00000028u, 0x0006001eu, 0x00000038u, 0x00000036u, 0x00000006u, 0x00000037u,
    0x00000037u, 0x00040020u, 0x00000039u, 0x00000003u, 0x00000038u, 0x0004003bu, 0x00000039u, 0x0000003au,
    0x00000003u, 0x00040020u, 0x0000003fu, 0x00000003u, 0x00000036u, 0x00040020u, 0x00000041u, 0x00000003u,
    0x00000007u, 0x0004003bu, 0x00000041u, 0x00000042u, 0x00000003u, 0x0004003bu, 0x0000001bu, 0x00000043u,
    0x00000001u, 0x0004003bu, 0x0000003fu, 0x00000045u, 0x00000003u, 0x00040020u, 0x00000046u, 0x00000001u,
    0x00000036u, 0x0004003bu, 0x00000046u, 0x00000047u, 0x00000001u, 0x00050036u, 0x00000002u, 0x00000004u,
    0x00000000u, 0x00000003u, 0x000200f8u, 0x00000005u, 0x0004003bu, 0x00000008u, 0x00000009u, 0x00000007u,
    0x0003003eu, 0x00000009u, 0x0000000bu, 0x00060041u, 0x00000013u, 0x00000014u, 0x0000000eu, 0x00000010u,
    0x00000012u, 0x0004003du, 0x00000006u, 0x00000015u, 0x00000014u, 0x000500bau, 0x00000016u, 0x00000017u,
    0x00000015u, 0x0000000au, 0x000300f7u, 0x00000019u, 0x00000000u, 0x000400fau, 0x00000017u, 0x00000018u,
    0x00000019u, 0x000200f8u, 0x00000018u, 0x00050041u, 0x0000001du, 0x0000001eu, 0x0000001cu, 0x00000012u,
    0x0004003du, 0x00000006u, 0x0000001fu, 0x0000001eu, 0x00050085u, 0x00000006u, 0x00000020u, 0x0000001au,
    0x0000001fu, 0x00060041u, 0x00000013u, 0x00000021u, 0x0000000eu, 0x00000010u, 0x00000012u, 0x0004003du,
    0x00000006u, 0x00000022u, 0x00000021u, 0x00050088u, 0x00000006u, 0x00000023u, 0x00000020u, 0x00000022u,
    0x00050083u, 0x00000006u, 0x00000025u, 0x00000023u, 0x00000024u, 0x00050041u, 0x00000026u, 0x00000027u,
    0x00000009u, 0x00000012u, 0x0003003eu, 0x00000027u, 0x00000025u, 0x000200f9u, 0x00000019u, 0x000200f8u,
    0x00000019u, 0x00060041u, 0x00000013u, 0x00000029u, 0x0000000eu, 0x00000010u, 0x00000028u, 0x0004003du,
    0x00000006u, 0x0000002au, 0x00000029u, 0x000500bau, 0x00000016u, 0x0000002bu, 0x0000002au, 0x0000000au,
    0x000300f7u, 0x0000002du, 0x00000000u, 0x000400fau, 0x0000002bu, 0x0000002cu, 0x0000002du, 0x000200f8u,
    0x0000002cu, 0x00050041u, 0x0000001du, 0x0000002eu, 0x0000001cu, 0x00000028u, 0x0004003du, 0x00000006u,
    0x0000002fu, 0x0000002eu, 0x00050085u, 0x00000006u, 0x00000030u, 0x0000001au, 0x0000002fu, 0x00060041u,
    0x00000013u, 0x00000031u, 0x0000000eu, 0x00000010u, 0x00000028u, 0x0004003du, 0x00000006u, 0x00000032u,
    0x00000031u, 0x00050088u, 0x00000006u, 0x00000033u, 0x00000030u, 0x00000032u, 0x00050083u, 0x00000006u,
    0x00000034u, 0x00000033u, 0x00000024u, 0x00050041u, 0x00000026u, 0x00000035u, 0x00000009u, 0x00000028u,
    0x0003003eu, 0x00000035u, 0x00000034u, 0x000200f9u, 0x0000002du, 0x000200f8u, 0x0000002du, 0x0004003du,
    0x00000007u, 0x0000003bu, 0x00000009u, 0x00050051u, 0x00000006u, 0x0000003cu, 0x0000003bu, 0x00000000u,
    0x00050051u, 0x00000006u, 0x0000003du, 0x0000003bu, 0x00000001u, 0x00070050u, 0x00000036u, 0x0000003eu,
    0x0000003cu, 0x0000003du, 0x0000000au, 0x00000024u, 0x00050041u, 0x0000003fu, 0x00000040u, 0x0000003au,
    0x00000010u, 0x0003003eu, 0x00000040u, 0x0000003eu, 0x0004003du, 0x00000007u, 0x00000044u, 0x00000043u,
    0x0003003eu, 0x00000042u, 0x00000044u, 0x0004003du, 0x00000036u, 0x00000048u, 0x00000047u, 0x0003003eu,
    0x00000045u, 0x00000048u, 0x000100fdu, 0x00010038u,
};

// ui.frag.spv  (1260 bytes, 315 words)
static const uint32_t kFragmentShaderSpirv[] = {
    0x07230203u, 0x00010000u, 0x0008000bu, 0x0000002du, 0x00000000u, 0x00020011u, 0x00000001u, 0x0006000bu,
    0x00000001u, 0x4c534c47u, 0x6474732eu, 0x3035342eu, 0x00000000u, 0x0003000eu, 0x00000000u, 0x00000001u,
    0x0008000fu, 0x00000004u, 0x00000004u, 0x6e69616du, 0x00000000u, 0x0000001fu, 0x00000027u, 0x0000002au,
    0x00030010u, 0x00000004u, 0x00000007u, 0x00030003u, 0x00000002u, 0x000001c2u, 0x00040005u, 0x00000004u,
    0x6e69616du, 0x00000000u, 0x00040005u, 0x00000009u, 0x65786574u, 0x0000006cu, 0x00050005u, 0x0000000bu,
    0x75676a43u, 0x73755069u, 0x00000068u, 0x00060006u, 0x0000000bu, 0x00000000u, 0x77656976u, 0x74726f70u,
    0x00000000u, 0x00060006u, 0x0000000bu, 0x00000001u, 0x74786574u, 0x64657275u, 0x00000000u, 0x00050006u,
    0x0000000bu, 0x00000002u, 0x6461705fu, 0x00000000u, 0x00030005u, 0x0000000du, 0x00006370u, 0x00060005u,
    0x0000001cu, 0x616c7461u, 0x78655473u, 0x65727574u, 0x00000000u, 0x00030005u, 0x0000001fu, 0x00765576u,
    0x00050005u, 0x00000027u, 0x4374756fu, 0x726f6c6fu, 0x00000000u, 0x00040005u, 0x0000002au, 0x6c6f4376u,
    0x0000726fu, 0x00030047u, 0x0000000bu, 0x00000002u, 0x00050048u, 0x0000000bu, 0x00000000u, 0x00000023u,
    0x00000000u, 0x00050048u, 0x0000000bu, 0x00000001u, 0x00000023u, 0x00000008u, 0x00050048u, 0x0000000bu,
    0x00000002u, 0x00000023u, 0x0000000cu, 0x00040047u, 0x0000001cu, 0x00000021u, 0x00000000u, 0x00040047u,
    0x0000001cu, 0x00000022u, 0x00000000u, 0x00040047u, 0x0000001fu, 0x0000001eu, 0x00000000u, 0x00040047u,
    0x00000027u, 0x0000001eu, 0x00000000u, 0x00040047u, 0x0000002au, 0x0000001eu, 0x00000001u, 0x00020013u,
    0x00000002u, 0x00030021u, 0x00000003u, 0x00000002u, 0x00030016u, 0x00000006u, 0x00000020u, 0x00040017u,
    0x00000007u, 0x00000006u, 0x00000004u, 0x00040020u, 0x00000008u, 0x00000007u, 0x00000007u, 0x00040017u,
    0x0000000au, 0x00000006u, 0x00000002u, 0x0005001eu, 0x0000000bu, 0x0000000au, 0x00000006u, 0x00000006u,
    0x00040020u, 0x0000000cu, 0x00000009u, 0x0000000bu, 0x0004003bu, 0x0000000cu, 0x0000000du, 0x00000009u,
    0x00040015u, 0x0000000eu, 0x00000020u, 0x00000001u, 0x0004002bu, 0x0000000eu, 0x0000000fu, 0x00000001u,
    0x00040020u, 0x00000010u, 0x00000009u, 0x00000006u, 0x0004002bu, 0x00000006u, 0x00000013u, 0x3f000000u,
    0x00020014u, 0x00000014u, 0x00090019u, 0x00000019u, 0x00000006u, 0x00000001u, 0x00000000u, 0x00000000u,
    0x00000000u, 0x00000001u, 0x00000000u, 0x0003001bu, 0x0000001au, 0x00000019u, 0x00040020u, 0x0000001bu,
    0x00000000u, 0x0000001au, 0x0004003bu, 0x0000001bu, 0x0000001cu, 0x00000000u, 0x00040020u, 0x0000001eu,
    0x00000001u, 0x0000000au, 0x0004003bu, 0x0000001eu, 0x0000001fu, 0x00000001u, 0x0004002bu, 0x00000006u,
    0x00000023u, 0x3f800000u, 0x0007002cu, 0x00000007u, 0x00000024u, 0x00000023u, 0x00000023u, 0x00000023u,
    0x00000023u, 0x00040020u, 0x00000026u, 0x00000003u, 0x00000007u, 0x0004003bu, 0x00000026u, 0x00000027u,
    0x00000003u, 0x00040020u, 0x00000029u, 0x00000001u, 0x00000007u, 0x0004003bu, 0x00000029u, 0x0000002au,
    0x00000001u, 0x00050036u, 0x00000002u, 0x00000004u, 0x00000000u, 0x00000003u, 0x000200f8u, 0x00000005u,
    0x0004003bu, 0x00000008u, 0x00000009u, 0x00000007u, 0x0004003bu, 0x00000008u, 0x00000016u, 0x00000007u,
    0x00050041u, 0x00000010u, 0x00000011u, 0x0000000du, 0x0000000fu, 0x0004003du, 0x00000006u, 0x00000012u,
    0x00000011u, 0x000500bau, 0x00000014u, 0x00000015u, 0x00000012u, 0x00000013u, 0x000300f7u, 0x00000018u,
    0x00000000u, 0x000400fau, 0x00000015u, 0x00000017u, 0x00000022u, 0x000200f8u, 0x00000017u, 0x0004003du,
    0x0000001au, 0x0000001du, 0x0000001cu, 0x0004003du, 0x0000000au, 0x00000020u, 0x0000001fu, 0x00050057u,
    0x00000007u, 0x00000021u, 0x0000001du, 0x00000020u, 0x0003003eu, 0x00000016u, 0x00000021u, 0x000200f9u,
    0x00000018u, 0x000200f8u, 0x00000022u, 0x0003003eu, 0x00000016u, 0x00000024u, 0x000200f9u, 0x00000018u,
    0x000200f8u, 0x00000018u, 0x0004003du, 0x00000007u, 0x00000025u, 0x00000016u, 0x0003003eu, 0x00000009u,
    0x00000025u, 0x0004003du, 0x00000007u, 0x00000028u, 0x00000009u, 0x0004003du, 0x00000007u, 0x0000002bu,
    0x0000002au, 0x00050085u, 0x00000007u, 0x0000002cu, 0x00000028u, 0x0000002bu, 0x0003003eu, 0x00000027u,
    0x0000002cu, 0x000100fdu, 0x00010038u,
};

// ---------------------------------------------------------------------------
// 类型
// ---------------------------------------------------------------------------

// 单颜色 attachment 的 render pass 工厂：场景 pass 与组离屏 pass 只差
// initial/final layout 与 loadOp。管线在相同 format / 采样数下对所有变体兼容。
int cjgui_vk_create_color_render_pass(VkDevice device, VkFormat format,
                                             VkImageLayout initialLayout,
                                             VkAttachmentLoadOp loadOp,
                                             VkImageLayout finalLayout,
                                             VkRenderPass *out) {
    if (device == VK_NULL_HANDLE || out == NULL || format == VK_FORMAT_UNDEFINED) {
        return CJGUI_LINUX_GPU_INVALID;
    }
    VkAttachmentDescription attachment;
    memset(&attachment, 0, sizeof attachment);
    attachment.format = format;
    attachment.samples = VK_SAMPLE_COUNT_1_BIT;
    attachment.loadOp = loadOp;
    attachment.storeOp = VK_ATTACHMENT_STORE_OP_STORE;
    attachment.stencilLoadOp = VK_ATTACHMENT_LOAD_OP_DONT_CARE;
    attachment.stencilStoreOp = VK_ATTACHMENT_STORE_OP_DONT_CARE;
    attachment.initialLayout = initialLayout;
    attachment.finalLayout = finalLayout;

    VkAttachmentReference colorRef;
    memset(&colorRef, 0, sizeof colorRef);
    colorRef.attachment = 0;
    colorRef.layout = VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL;

    VkSubpassDescription subpass;
    memset(&subpass, 0, sizeof subpass);
    subpass.pipelineBindPoint = VK_PIPELINE_BIND_POINT_GRAPHICS;
    subpass.colorAttachmentCount = 1;
    subpass.pColorAttachments = &colorRef;

    VkRenderPassCreateInfo rpci;
    memset(&rpci, 0, sizeof rpci);
    rpci.sType = VK_STRUCTURE_TYPE_RENDER_PASS_CREATE_INFO;
    rpci.attachmentCount = 1;
    rpci.pAttachments = &attachment;
    rpci.subpassCount = 1;
    rpci.pSubpasses = &subpass;
    VkResult r = vkCreateRenderPass(device, &rpci, NULL, out);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateRenderPass", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

int cjgui_vk_create_descriptor_layout(VkDevice device, VkDescriptorSetLayout *descriptorSetLayout, VkPipelineLayout *pipelineLayout)
{
    VkDescriptorSetLayoutBinding binding;
    memset(&binding, 0, sizeof binding);
    binding.binding = 0;
    binding.descriptorType = VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER;
    binding.descriptorCount = 1;
    binding.stageFlags = VK_SHADER_STAGE_FRAGMENT_BIT;
    binding.pImmutableSamplers = NULL;

    VkDescriptorSetLayoutCreateInfo ci;
    memset(&ci, 0, sizeof ci);
    ci.sType = VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO;
    ci.bindingCount = 1;
    ci.pBindings = &binding;
    VkResult r = vkCreateDescriptorSetLayout(device, &ci, NULL, descriptorSetLayout);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateDescriptorSetLayout", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);

    VkPushConstantRange pushRange;
    memset(&pushRange, 0, sizeof pushRange);
    pushRange.stageFlags = VK_SHADER_STAGE_VERTEX_BIT | VK_SHADER_STAGE_FRAGMENT_BIT;
    pushRange.offset = 0;
    pushRange.size = CJGUI_VK_PUSH_BYTES;

    VkPipelineLayoutCreateInfo plci;
    memset(&plci, 0, sizeof plci);
    plci.sType = VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO;
    plci.setLayoutCount = 1;
    plci.pSetLayouts = descriptorSetLayout;
    plci.pushConstantRangeCount = 1;
    plci.pPushConstantRanges = &pushRange;
    r = vkCreatePipelineLayout(device, &plci, NULL, pipelineLayout);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreatePipelineLayout", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

// 与渲染 pass 绑定的图形管线工厂。premultiplied=1 时用"预乘源 over"
// （ONE / ONE_MINUS_SRC_ALPHA）：组离屏内容在透明底上混合后本身就是预乘色，
// 合成时再乘组不透明度，避免二次混合。
int cjgui_vk_build_graphics_pipeline(VkDevice device, VkPipelineLayout pipelineLayout, VkRenderPass renderPass,
                                            int premultiplied, VkPipeline *out)
{
    if (renderPass == VK_NULL_HANDLE || pipelineLayout == VK_NULL_HANDLE || out == NULL) {
        return CJGUI_LINUX_GPU_PIPELINE_FAILED;
    }

    VkShaderModule vertModule = VK_NULL_HANDLE;
    VkShaderModule fragModule = VK_NULL_HANDLE;
    VkShaderModuleCreateInfo smci;
    memset(&smci, 0, sizeof smci);
    smci.sType = VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO;
    smci.codeSize = sizeof(kVertexShaderSpirv);
    smci.pCode = kVertexShaderSpirv;
    VkResult r = vkCreateShaderModule(device, &smci, NULL, &vertModule);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateShaderModule(vertex)", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    smci.codeSize = sizeof(kFragmentShaderSpirv);
    smci.pCode = kFragmentShaderSpirv;
    r = vkCreateShaderModule(device, &smci, NULL, &fragModule);
    if (r != VK_SUCCESS) {
        vkDestroyShaderModule(device, vertModule, NULL);
        return cjgui_vk_fail("vkCreateShaderModule(fragment)", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    }

    VkPipelineShaderStageCreateInfo stages[2];
    memset(stages, 0, sizeof stages);
    stages[0].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    stages[0].stage = VK_SHADER_STAGE_VERTEX_BIT;
    stages[0].module = vertModule;
    stages[0].pName = "main";
    stages[1].sType = VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO;
    stages[1].stage = VK_SHADER_STAGE_FRAGMENT_BIT;
    stages[1].module = fragModule;
    stages[1].pName = "main";

    VkVertexInputBindingDescription binding;
    memset(&binding, 0, sizeof binding);
    binding.binding = 0;
    binding.stride = (uint32_t)sizeof(CjguiLinuxGpuVertex);
    binding.inputRate = VK_VERTEX_INPUT_RATE_VERTEX;

    VkVertexInputAttributeDescription attrs[3];
    memset(attrs, 0, sizeof attrs);
    attrs[0].location = 0;
    attrs[0].binding = 0;
    attrs[0].format = VK_FORMAT_R32G32_SFLOAT;
    attrs[0].offset = (uint32_t)offsetof(CjguiLinuxGpuVertex, x);
    attrs[1].location = 1;
    attrs[1].binding = 0;
    attrs[1].format = VK_FORMAT_R32G32_SFLOAT;
    attrs[1].offset = (uint32_t)offsetof(CjguiLinuxGpuVertex, u);
    attrs[2].location = 2;
    attrs[2].binding = 0;
    attrs[2].format = VK_FORMAT_R32G32B32A32_SFLOAT;
    attrs[2].offset = (uint32_t)offsetof(CjguiLinuxGpuVertex, r);

    VkPipelineVertexInputStateCreateInfo vertexInput;
    memset(&vertexInput, 0, sizeof vertexInput);
    vertexInput.sType = VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO;
    vertexInput.vertexBindingDescriptionCount = 1;
    vertexInput.pVertexBindingDescriptions = &binding;
    vertexInput.vertexAttributeDescriptionCount = 3;
    vertexInput.pVertexAttributeDescriptions = attrs;

    VkPipelineInputAssemblyStateCreateInfo inputAssembly;
    memset(&inputAssembly, 0, sizeof inputAssembly);
    inputAssembly.sType = VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO;
    inputAssembly.topology = VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST;
    inputAssembly.primitiveRestartEnable = VK_FALSE;

    // viewport/scissor 走 dynamic state：交换链尺寸变化不需要新管线。
    VkPipelineViewportStateCreateInfo viewportState;
    memset(&viewportState, 0, sizeof viewportState);
    viewportState.sType = VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO;
    viewportState.viewportCount = 1;
    viewportState.scissorCount = 1;

    VkPipelineRasterizationStateCreateInfo raster;
    memset(&raster, 0, sizeof raster);
    raster.sType = VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO;
    raster.depthClampEnable = VK_FALSE;
    raster.rasterizerDiscardEnable = VK_FALSE;
    raster.polygonMode = VK_POLYGON_MODE_FILL;
    raster.cullMode = VK_CULL_MODE_NONE;
    raster.frontFace = VK_FRONT_FACE_COUNTER_CLOCKWISE;
    raster.depthBiasEnable = VK_FALSE;
    raster.lineWidth = 1.0f;

    VkPipelineMultisampleStateCreateInfo multisample;
    memset(&multisample, 0, sizeof multisample);
    multisample.sType = VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO;
    multisample.rasterizationSamples = VK_SAMPLE_COUNT_1_BIT;
    multisample.sampleShadingEnable = VK_FALSE;

    // 标准 source-over：文字图集是"白色 + alpha 覆盖率"，必须混合。
    // 预乘变体用于组离屏内容合成：源已是 premultiplied，只把 alpha 再乘不透明度。
    VkPipelineColorBlendAttachmentState blendAttachment;
    memset(&blendAttachment, 0, sizeof blendAttachment);
    blendAttachment.blendEnable = VK_TRUE;
    blendAttachment.srcColorBlendFactor = premultiplied ? VK_BLEND_FACTOR_ONE : VK_BLEND_FACTOR_SRC_ALPHA;
    blendAttachment.dstColorBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
    blendAttachment.colorBlendOp = VK_BLEND_OP_ADD;
    blendAttachment.srcAlphaBlendFactor = VK_BLEND_FACTOR_ONE;
    blendAttachment.dstAlphaBlendFactor = VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA;
    blendAttachment.alphaBlendOp = VK_BLEND_OP_ADD;
    blendAttachment.colorWriteMask = VK_COLOR_COMPONENT_R_BIT | VK_COLOR_COMPONENT_G_BIT |
                                     VK_COLOR_COMPONENT_B_BIT | VK_COLOR_COMPONENT_A_BIT;

    VkPipelineColorBlendStateCreateInfo blend;
    memset(&blend, 0, sizeof blend);
    blend.sType = VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO;
    blend.logicOpEnable = VK_FALSE;
    blend.attachmentCount = 1;
    blend.pAttachments = &blendAttachment;

    VkDynamicState dynamicStates[2] = { VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR };
    VkPipelineDynamicStateCreateInfo dynamic;
    memset(&dynamic, 0, sizeof dynamic);
    dynamic.sType = VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO;
    dynamic.dynamicStateCount = 2;
    dynamic.pDynamicStates = dynamicStates;

    VkGraphicsPipelineCreateInfo gpci;
    memset(&gpci, 0, sizeof gpci);
    gpci.sType = VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO;
    gpci.stageCount = 2;
    gpci.pStages = stages;
    gpci.pVertexInputState = &vertexInput;
    gpci.pInputAssemblyState = &inputAssembly;
    gpci.pViewportState = &viewportState;
    gpci.pRasterizationState = &raster;
    gpci.pMultisampleState = &multisample;
    gpci.pDepthStencilState = NULL;
    gpci.pColorBlendState = &blend;
    gpci.pDynamicState = &dynamic;
    gpci.layout = pipelineLayout;
    gpci.renderPass = renderPass;
    gpci.subpass = 0;

    VkPipeline pipeline = VK_NULL_HANDLE;
    r = vkCreateGraphicsPipelines(device, VK_NULL_HANDLE, 1, &gpci, NULL, &pipeline);
    vkDestroyShaderModule(device, vertModule, NULL);
    vkDestroyShaderModule(device, fragModule, NULL);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateGraphicsPipelines", r, CJGUI_LINUX_GPU_PIPELINE_FAILED);
    *out = pipeline;
    return CJGUI_LINUX_GPU_OK;
}
