// Vulkan instance, X11 surface and device selection. All resulting handles
// are owned and destroyed by the calling GPU session.
#define VK_USE_PLATFORM_XCB_KHR 1
#define VK_USE_PLATFORM_XLIB_KHR 1
#include "cjgui_linux_vulkan_device.h"
#include "cjgui_linux_vulkan.h"
#include <X11/Xlib.h>
#include <xcb/xcb.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int cjgui_vk_create_instance(int useXcb, VkInstance *instance, const char **surfaceKind)
{
    uint32_t extCount = 0;
    VkResult r = vkEnumerateInstanceExtensionProperties(NULL, &extCount, NULL);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkEnumerateInstanceExtensionProperties(count)", r, CJGUI_LINUX_GPU_INSTANCE_FAILED);
    VkExtensionProperties *exts = NULL;
    if (extCount > 0u) {
        exts = (VkExtensionProperties *)malloc(sizeof(VkExtensionProperties) * extCount);
        if (exts == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: out of memory reading instance extensions\n");
            return CJGUI_LINUX_GPU_INSTANCE_FAILED;
        }
        r = vkEnumerateInstanceExtensionProperties(NULL, &extCount, exts);
        if (r != VK_SUCCESS) {
            free(exts);
            return cjgui_vk_fail("vkEnumerateInstanceExtensionProperties(list)", r, CJGUI_LINUX_GPU_INSTANCE_FAILED);
        }
    }

    int haveSurface = 0;
    int haveXcb = 0;
    int haveXlib = 0;
    for (uint32_t i = 0; i < extCount; ++i) {
        if (strcmp(exts[i].extensionName, VK_KHR_SURFACE_EXTENSION_NAME) == 0) haveSurface = 1;
        if (strcmp(exts[i].extensionName, VK_KHR_XCB_SURFACE_EXTENSION_NAME) == 0) haveXcb = 1;
        if (strcmp(exts[i].extensionName, VK_KHR_XLIB_SURFACE_EXTENSION_NAME) == 0) haveXlib = 1;
    }
    free(exts);

    if (!haveSurface) {
        fprintf(stderr, "cjgui_linux_vulkan: VK_KHR_surface is not available\n");
        return CJGUI_LINUX_GPU_INSTANCE_FAILED;
    }
    if (useXcb && !haveXcb) {
        fprintf(stderr, "cjgui_linux_vulkan: VK_KHR_xcb_surface is not available (window connection given)\n");
        return CJGUI_LINUX_GPU_INSTANCE_FAILED;
    }
    if (!useXcb && !haveXlib) {
        fprintf(stderr, "cjgui_linux_vulkan: VK_KHR_xlib_surface is not available\n");
        return CJGUI_LINUX_GPU_INSTANCE_FAILED;
    }

    const char *extensions[2];
    extensions[0] = VK_KHR_SURFACE_EXTENSION_NAME;
    extensions[1] = useXcb ? VK_KHR_XCB_SURFACE_EXTENSION_NAME : VK_KHR_XLIB_SURFACE_EXTENSION_NAME;

    VkApplicationInfo app;
    memset(&app, 0, sizeof app);
    app.sType = VK_STRUCTURE_TYPE_APPLICATION_INFO;
    app.pApplicationName = "cjgui-linux";
    app.applicationVersion = VK_MAKE_VERSION(0, 1, 0);
    app.pEngineName = "cjgui";
    app.engineVersion = VK_MAKE_VERSION(0, 1, 0);
    // 1.0 即可：VK_KHR_swapchain 作为设备扩展显式启用，兼容面最大。
    app.apiVersion = VK_API_VERSION_1_0;

    VkInstanceCreateInfo ci;
    memset(&ci, 0, sizeof ci);
    ci.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    ci.pApplicationInfo = &app;
    ci.enabledExtensionCount = 2;
    ci.ppEnabledExtensionNames = extensions;
    ci.enabledLayerCount = 0;
    ci.ppEnabledLayerNames = NULL;

    r = vkCreateInstance(&ci, NULL, instance);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateInstance", r, CJGUI_LINUX_GPU_INSTANCE_FAILED);
    *surfaceKind = useXcb ? "xcb" : "xlib";
    return CJGUI_LINUX_GPU_OK;
}

int cjgui_vk_create_surface(VkInstance instance, const char *surfaceKind, void *display, unsigned long windowId, void *connection, VkSurfaceKHR *surface)
{
    if (strcmp(surfaceKind, "xcb") == 0) {
        PFN_vkCreateXcbSurfaceKHR create = (PFN_vkCreateXcbSurfaceKHR)vkGetInstanceProcAddr(instance, "vkCreateXcbSurfaceKHR");
        if (create == NULL) {
            fprintf(stderr, "cjgui_linux_vulkan: vkGetInstanceProcAddr(vkCreateXcbSurfaceKHR) failed\n");
            return CJGUI_LINUX_GPU_SURFACE_FAILED;
        }
        VkXcbSurfaceCreateInfoKHR ci;
        memset(&ci, 0, sizeof ci);
        ci.sType = VK_STRUCTURE_TYPE_XCB_SURFACE_CREATE_INFO_KHR;
        ci.connection = (xcb_connection_t *)connection;
        ci.window = (xcb_window_t)windowId;
        VkResult r = create(instance, &ci, NULL, surface);
        if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateXcbSurfaceKHR", r, CJGUI_LINUX_GPU_SURFACE_FAILED);
        return CJGUI_LINUX_GPU_OK;
    }

    PFN_vkCreateXlibSurfaceKHR create = (PFN_vkCreateXlibSurfaceKHR)vkGetInstanceProcAddr(instance, "vkCreateXlibSurfaceKHR");
    if (create == NULL) {
        fprintf(stderr, "cjgui_linux_vulkan: vkGetInstanceProcAddr(vkCreateXlibSurfaceKHR) failed\n");
        return CJGUI_LINUX_GPU_SURFACE_FAILED;
    }
    VkXlibSurfaceCreateInfoKHR ci;
    memset(&ci, 0, sizeof ci);
    ci.sType = VK_STRUCTURE_TYPE_XLIB_SURFACE_CREATE_INFO_KHR;
    ci.dpy = (Display *)display;
    ci.window = (Window)windowId;
    VkResult r = create(instance, &ci, NULL, surface);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateXlibSurfaceKHR", r, CJGUI_LINUX_GPU_SURFACE_FAILED);
    return CJGUI_LINUX_GPU_OK;
}

static int cjgui_vk_device_score(VkPhysicalDeviceType type)
{
    switch (type) {
        case VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU: return 1000;
        case VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU: return 800;
        case VK_PHYSICAL_DEVICE_TYPE_VIRTUAL_GPU: return 600;
        case VK_PHYSICAL_DEVICE_TYPE_OTHER: return 400;
        case VK_PHYSICAL_DEVICE_TYPE_CPU: return 200;
        default: return 100;
    }
}

int cjgui_vk_pick_physical_device(VkInstance instance, VkSurfaceKHR surface, VkPhysicalDevice *physicalDevice, uint32_t *queueFamily)
{
    uint32_t count = 0;
    VkResult r = vkEnumeratePhysicalDevices(instance, &count, NULL);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkEnumeratePhysicalDevices(count)", r, CJGUI_LINUX_GPU_NO_DEVICE);
    if (count == 0u) {
        fprintf(stderr, "cjgui_linux_vulkan: no Vulkan physical device\n");
        return CJGUI_LINUX_GPU_NO_DEVICE;
    }
    VkPhysicalDevice *devices = (VkPhysicalDevice *)malloc(sizeof(VkPhysicalDevice) * count);
    if (devices == NULL) {
        fprintf(stderr, "cjgui_linux_vulkan: out of memory enumerating devices\n");
        return CJGUI_LINUX_GPU_NO_DEVICE;
    }
    r = vkEnumeratePhysicalDevices(instance, &count, devices);
    if (r != VK_SUCCESS) {
        free(devices);
        return cjgui_vk_fail("vkEnumeratePhysicalDevices(list)", r, CJGUI_LINUX_GPU_NO_DEVICE);
    }

    VkPhysicalDevice best = VK_NULL_HANDLE;
    int bestScore = -1;
    uint32_t bestQueue = 0;

    for (uint32_t i = 0; i < count; ++i) {
        uint32_t extCount = 0;
        if (vkEnumerateDeviceExtensionProperties(devices[i], NULL, &extCount, NULL) != VK_SUCCESS || extCount == 0u) continue;
        VkExtensionProperties *exts = (VkExtensionProperties *)malloc(sizeof(VkExtensionProperties) * extCount);
        if (exts == NULL) continue;
        int hasSwapchain = 0;
        if (vkEnumerateDeviceExtensionProperties(devices[i], NULL, &extCount, exts) == VK_SUCCESS) {
            for (uint32_t k = 0; k < extCount; ++k) {
                if (strcmp(exts[k].extensionName, VK_KHR_SWAPCHAIN_EXTENSION_NAME) == 0) {
                    hasSwapchain = 1;
                    break;
                }
            }
        }
        free(exts);
        if (!hasSwapchain) continue;

        uint32_t queueCount = 0;
        vkGetPhysicalDeviceQueueFamilyProperties(devices[i], &queueCount, NULL);
        if (queueCount == 0u) continue;
        if (queueCount > 64u) queueCount = 64u;
        VkQueueFamilyProperties families[64];
        vkGetPhysicalDeviceQueueFamilyProperties(devices[i], &queueCount, families);

        int queueIndex = -1;
        for (uint32_t q = 0; q < queueCount; ++q) {
            if ((families[q].queueFlags & VK_QUEUE_GRAPHICS_BIT) == 0u) continue;
            if (families[q].queueCount == 0u) continue;
            VkBool32 supported = VK_FALSE;
            VkResult sr = vkGetPhysicalDeviceSurfaceSupportKHR(devices[i], q, surface, &supported);
            if (sr == VK_SUCCESS && supported == VK_TRUE) {
                queueIndex = (int)q;
                break;
            }
        }
        if (queueIndex < 0) continue;

        // 交换链可用性：format 与 present mode 至少各有一个。
        uint32_t formatCount = 0;
        VkResult fr = vkGetPhysicalDeviceSurfaceFormatsKHR(devices[i], surface, &formatCount, NULL);
        if (fr != VK_SUCCESS || formatCount == 0u) continue;
        uint32_t modeCount = 0;
        VkResult mr = vkGetPhysicalDeviceSurfacePresentModesKHR(devices[i], surface, &modeCount, NULL);
        if (mr != VK_SUCCESS || modeCount == 0u) continue;

        VkPhysicalDeviceProperties props;
        vkGetPhysicalDeviceProperties(devices[i], &props);
        int score = cjgui_vk_device_score(props.deviceType);
        if (score > bestScore) {
            bestScore = score;
            best = devices[i];
            bestQueue = (uint32_t)queueIndex;
        }
    }
    free(devices);

    if (best == VK_NULL_HANDLE) {
        fprintf(stderr, "cjgui_linux_vulkan: no device supports a presentable swapchain on this surface\n");
        return CJGUI_LINUX_GPU_NO_DEVICE;
    }
    *physicalDevice = best;
    *queueFamily = bestQueue;
    return CJGUI_LINUX_GPU_OK;
}

int cjgui_vk_create_device(VkPhysicalDevice physicalDevice, uint32_t queueFamily, VkDevice *device, VkQueue *queue)
{
    float priority = 1.0f;
    VkDeviceQueueCreateInfo qci;
    memset(&qci, 0, sizeof qci);
    qci.sType = VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO;
    qci.queueFamilyIndex = queueFamily;
    qci.queueCount = 1;
    qci.pQueuePriorities = &priority;

    const char *deviceExtensions[1] = { VK_KHR_SWAPCHAIN_EXTENSION_NAME };
    VkDeviceCreateInfo ci;
    memset(&ci, 0, sizeof ci);
    ci.sType = VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO;
    ci.queueCreateInfoCount = 1;
    ci.pQueueCreateInfos = &qci;
    ci.enabledExtensionCount = 1;
    ci.ppEnabledExtensionNames = deviceExtensions;
    ci.pEnabledFeatures = NULL;

    VkResult r = vkCreateDevice(physicalDevice, &ci, NULL, device);
    if (r != VK_SUCCESS) return cjgui_vk_fail("vkCreateDevice", r, CJGUI_LINUX_GPU_DEVICE_FAILED);
    vkGetDeviceQueue(*device, queueFamily, 0, queue);
    return CJGUI_LINUX_GPU_OK;
}
