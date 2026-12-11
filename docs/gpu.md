# WSL2 里的 GPU 加速

结论先说：**能启用，但要分清是哪一种「GPU 加速」**。WSL2 的图形栈和物理机完全不是一回事，OpenGL 默认走软件渲染，Vulkan 和 CUDA 才能真正吃到显卡。

记录环境：Windows 11 build 26300，WSL 2.5.9.0，WSLg 1.0.66，NixOS 26.11，GPU 为 Intel UHD 核显 + NVIDIA RTX 3050 Laptop 4 GB。

---

## 一、先确认硬件通路通不通

```bash
ls -l /dev/dxg                     # GPU 直通设备节点，存在说明 WSL 能看到显卡
ls /usr/lib/wsl/lib | head -20     # 驱动注入的库
```

正常应该看到：

```text
crw-rw-rw- 1 root root 10, 125 /dev/dxg
libcuda.so  libd3d12.so  libd3d12core.so  libdxcore.so
```

关键认知：

- WSL 里**没有** `/dev/dri`，图形不走 DRM，走 `/dev/dxg`
- WSL 里**不需要**装 NVIDIA 内核驱动，`libcuda.so` 由 Windows 侧的驱动直接注入
- `/usr/lib/wsl/lib` 是 Windows 驱动和 WSL 之间的桥，几乎所有 GPU 相关问题时先看这里

---

## 二、三条完全独立的路径

| 路径 | 实现 | 能否用 GPU |
| --- | --- | --- |
| CUDA | Windows 驱动注入 `libcuda.so` | 可以，开箱可用 |
| Vulkan | Mesa 的 Dozen（Vulkan → D3D12） | 可以，枚举到物理设备 |
| OpenGL | 默认 llvmpipe（CPU 软件渲染） | 需要手动指定，且**不一定更快** |

### CUDA

不需要额外配置，装了 CUDA 工具包就能用（PyTorch 之类）。它绕开整个图形栈，直接走 `/dev/dxg`，是 WSL 里最成熟、最可靠的一条 GPU 路径。

### Vulkan

```bash
nix shell nixpkgs#vulkan-tools --command vulkaninfo --summary
```

输出：

```text
deviceName  = Microsoft Direct3D12 (NVIDIA GeForce RTX 3050 Laptop GPU)
deviceType  = PHYSICAL_DEVICE_TYPE_DISCRETE_GPU
driverName  = Dozen
apiVersion  = 1.2.363
```

Dozen 是 Mesa 的 Vulkan-on-D3D12 驱动名字。Vulkan API 1.2，够跑 DXVK、VKD3D、部分游戏和 3D 软件。

### OpenGL

默认永远是软件渲染：

```text
OpenGL renderer string: llvmpipe (LLVM 21.1.8, 256 bits)
GLX 报错：screen 0 does not appear to be DRI3 capable
```

原因是 WSLg 的 XWayland 不提供 DRI3，GLX 拿不到硬件设备。

---

## 三、让 OpenGL 用上 GPU（关键坑在这里）

WSL 官方给的通路是 Mesa 的 **d3d12 gallium 驱动**（OpenGL 直接翻译成 D3D12）。理论上两条路：

- `MESA_LOADER_DRIVER_OVERRIDE=d3d12`：OpenGL → D3D12 直连
- `MESA_LOADER_DRIVER_OVERRIDE=zink`：OpenGL → Vulkan(Dozen) → D3D12，两次翻译

**直接开没用，会报：**

```text
MESA: error: ID3D12DeviceFactory::CreateDevice failed
OpenGL core profile renderer: llvmpipe (LLVM 21.1.8, 256 bits)
```

原因是 WSL 里有多块显卡（核显 + 独显），Mesa 默认挑了 Intel UHD，而核显的 D3D12 device 在 WSL 下创建失败，随后静默回退到 llvmpipe。

**加上适配器名字就通了：**

```bash
export LD_LIBRARY_PATH=/usr/lib/wsl/lib:$LD_LIBRARY_PATH
MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA \
MESA_LOADER_DRIVER_OVERRIDE=d3d12 \
程序名
```

验证：

```bash
MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA \
MESA_LOADER_DRIVER_OVERRIDE=d3d12 \
nix shell nixpkgs#mesa-demos --command eglinfo -B | grep renderer
```

```text
OpenGL core profile renderer: D3D12 (NVIDIA GeForce RTX 3050 Laptop GPU)
```

走 zink 也一样能出这个结果，但多一层翻译，没有理由优先选它。

---

## 四、实测：GPU 反而更慢

同一台机器，`glxgears` 各跑 5 秒：

| 渲染方式 | 渲染器 | 帧率 |
| --- | --- | --- |
| CPU 软件 | llvmpipe (LLVM 21.1.8, 256 bits) | **1468 FPS** |
| GPU | D3D12 (NVIDIA GeForce RTX 3050 Laptop GPU) | **116 FPS** |

差距 12 倍，方向是反的。

原因：glxgears 这种场景 CPU 并行光栅化本来就极快，而走 D3D12 的每帧都要跨 VM 边界提交命令、等待同步，固定开销远大于计算本身。加上 WSLg 的画面还要再经 RDP 传到 Windows 侧显示，链路更长。

**所以「开了 GPU 就更快」在 WSL 里不成立。** 轻负载场景 GPU 是纯亏。

---

## 五、什么时候值得开

| 场景 | 建议 |
| --- | --- |
| CUDA / PyTorch / 推理 | 用，默认就能用 |
| Blender 渲染、复杂 3D | 用，GPU 数量级优势 |
| 视频编码（NVENC） | 用 |
| DXVK / VKD3D 游戏 | 用 Vulkan 路径 |
| 日常桌面、文件管理器、终端 | 不要开 |
| 简单 2D 绘图、glxgears 类 | 不要开，比软件渲染慢 |
| 浏览器硬件加速 | 收益有限，链路太长 |

---

## 六、怎么固化

**推荐：按需启动，不写进系统配置。** 存成脚本或别名：

```bash
cat > ~/bin/gpu-run <<'EOF'
#!/usr/bin/env bash
export LD_LIBRARY_PATH=/usr/lib/wsl/lib:$LD_LIBRARY_PATH
export MESA_D3D12_DEFAULT_ADAPTER_NAME=NVIDIA
export MESA_LOADER_DRIVER_OVERRIDE=d3d12
exec "$@"
EOF
chmod +x ~/bin/gpu-run
```

用法：`gpu-run blender`、`gpu-run glxgears`。

**不推荐写进 `environment.sessionVariables`**：一是 `LD_LIBRARY_PATH` 覆盖会破坏 Nix 的库搜索顺序，可能让别的程序找不到库；二是全局开 GPU 会让所有轻量图形程序都变成前面那个 116 FPS。

真要全局配，只配适配器、不配 loader 覆盖，风险小一些：

```nix
environment.sessionVariables = {
  MESA_D3D12_DEFAULT_ADAPTER_NAME = "NVIDIA";
};
```

但这样默认仍然是 llvmpipe，需要程序自己选驱动才有意义。

---

## 七、排查顺序

```bash
ls -l /dev/dxg                                  # 1. 通路在不在
ls /usr/lib/wsl/lib | grep -E "cuda|d3d12"      # 2. 驱动注入没
vulkaninfo --summary                            # 3. Vulkan 能否枚举到独显
eglinfo -B | grep renderer                      # 4. OpenGL 现在用的什么
MESA_DEBUG=1 ...                                # 5. 看 Mesa 具体报错
```

典型报错对照：

| 报错 | 含义 | 处理 |
| --- | --- | --- |
| `screen 0 does not appear to be DRI3 capable` | XWayland 不支持 GLX 硬件路径 | 正常，走 EGL/Wayland |
| `ID3D12DeviceFactory::CreateDevice failed` | 选错适配器，或核显不支持 | 指定 `MESA_D3D12_DEFAULT_ADAPTER_NAME` |
| 渲染器一直是 llvmpipe | 驱动没加载或被回退 | 检查 `MESA_LOADER_DRIVER_OVERRIDE` 和环境 |
| `vulkaninfo` 里只有 llvmpipe | ICD 没找到 | 检查 `/run/opengl-driver/share/vulkan/icd.d/*.json` |

---

## 八、一句话总结

WSL2 的 GPU 加速是「计算可用、图形鸡肋」：CUDA 和 Vulkan 能用且值得用，OpenGL 能启用但在日常负载下比 CPU 还慢，桌面环境的流畅度瓶颈在 WSLg 的传输链路，不在显卡。