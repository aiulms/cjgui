// Private Vulkan startup interface. The session retains ownership of every handle.
#ifndef CJGUI_LINUX_VULKAN_DEVICE_H
#define CJGUI_LINUX_VULKAN_DEVICE_H
#include <vulkan/vulkan.h>
#include <stdint.h>

__attribute__((visibility("hidden"))) int cjgui_vk_fail(const char *what, VkResult r, int status);
__attribute__((visibility("hidden"))) int cjgui_vk_create_instance(int useXcb, VkInstance *instance, const char **surfaceKind);
__attribute__((visibility("hidden"))) int cjgui_vk_create_surface(VkInstance instance, const char *surfaceKind, void *display, unsigned long windowId, void *connection, VkSurfaceKHR *surface);
__attribute__((visibility("hidden"))) int cjgui_vk_pick_physical_device(VkInstance instance, VkSurfaceKHR surface, VkPhysicalDevice *physicalDevice, uint32_t *queueFamily);
__attribute__((visibility("hidden"))) int cjgui_vk_create_device(VkPhysicalDevice physicalDevice, uint32_t queueFamily, VkDevice *device, VkQueue *queue);
#endif
