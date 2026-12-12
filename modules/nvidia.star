# NVIDIA GPUs, through NVIDIA's own driver: its open kernel modules, for Turing (2018) and newer,
# and its proprietary OpenGL, EGL, Vulkan and CUDA libraries. nouveau, the kernel's own driver for
# them, is kept from loading, and nvidia-drm sets modes, as Wayland compositors need. The driver's
# licence lets it be used but not passed on, so it is built where it's used, never cached publicly.

# NVIDIA's EGL finds the libraries for EGL on Wayland, X11 and GBM only here or in /usr/share.
PLATFORMS = {
    "09_nvidia_wayland2.json": "libnvidia-egl-wayland2.so.1",
    "10_nvidia_wayland.json": "libnvidia-egl-wayland.so.1",
    "15_nvidia_gbm.json": "libnvidia-egl-gbm.so.1",
    "20_nvidia_xcb.json": "libnvidia-egl-xcb.so.1",
    "20_nvidia_xlib.json": "libnvidia-egl-xlib.so.1",
}

def render(ctx: Context) -> None:
    ctx.set("kernel.module_packages", ["nvidia-kmod"])
    ctx.set("kernel.modules", ["nvidia-drm"])
    ctx.set("kernel.blacklist", ["nouveau"])
    ctx.set("kernel.module_options", {"nvidia-drm": "modeset=1 fbdev=1"})
    ctx.set("hardware.firmware", ["nvidia-driver"])
    ctx.package("nvidia-driver")
    for name, library in sorted(PLATFORMS.items()):
        ctx.file("/etc/egl/egl_external_platform.d/" + name, json.encode({
            "file_format_version": "1.0.0",
            "ICD": {"library_path": "/run/system/lib/" + library},
        }) + "\n")

module(
    name = "nvidia",
    options = {"hardware.nvidia": types.record()},
    enable = False,
    render = render,
)
