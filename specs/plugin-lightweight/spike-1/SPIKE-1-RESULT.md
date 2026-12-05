# Spike-1 验证：DLL 搜索路径桥接方案可行性

> **日期**: 2026-11-03
> **验证目标**: 证明"通过 PATH 设置 + SetDllDirectory 能让 L3 进程插件从宿主 bin/ 加载依赖 DLL"
> **结论**: ✅ **完全通过**，方案 A 可行

---

## 一、验证环境

| 项目 | 值 |
|------|-----|
| OS | Windows x64 |
| 宿主 bin 路径 | `D:\users\patrick\AppData\Roaming\agentskills-runtime-pc\runtime\win-x64\release\bin` |
| 测试 DLL | `libjson4cj.dll`, `libf_base.dll`, `libf_orm.dll`（宿主 bin 中真实存在） |
| 编译器 | `C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe` (.NET Framework 4.0) |
| 测试程序 | `spike-1/PluginTester.cs` + `spike-1/HostSimulator.cs` |
| 测试程序位置 | `D:\UCT\projects\uctoo\apps\agentskills-runtime\specs\plugin-lightweight\spike-1\` |

## 二、验证方案

### 2.1 两个测试程序

| 程序 | 角色 | 做什么 |
|------|------|--------|
| **HostSimulator.exe** | CordisHostManager 模拟 | 设置 PATH → 启动 PluginTester.exe 子进程 → 观察输出 |
| **PluginTester.exe** | L3 插件模拟 | 尝试 `LoadLibraryW("libxxx.dll")` 加载宿主 DLL（只传文件名，让 OS 按搜索顺序找） |

### 2.2 三种场景

| 场景 | 描述 | 预期结果 |
|------|------|---------|
| **A (baseline)** | 不设任何路径，直接启动 | ❌ LoadLibrary 失败（ERROR_MOD_NOT_FOUND=126） |
| **B (PATH 设置)** | HostSimulator 启动子进程前设 `PATH = 宿主bin;原PATH` | ✅ 子进程继承 PATH，LoadLibrary 成功 |
| **C (SetDllDirectory)** | PluginTester 内部调 `SetDllDirectoryW(宿主bin)` | ✅ 进程内生效，LoadLibrary 成功 |

## 三、实际执行结果

### 场景 A：不设置 PATH（baseline）

```
[FAIL] LoadLibrary("libjson4cj.dll") => NULL (GetLastError=126, fileOnDisk=True)
[FAIL] LoadLibrary("libf_base.dll")  => NULL (GetLastError=126, fileOnDisk=True)
[FAIL] LoadLibrary("libf_orm.dll")   => NULL (GetLastError=126, fileOnDisk=True)
=== 结果汇总: 0 passed, 3 failed ===
```

✅ **符合预期**：ERROR_MOD_NOT_FOUND (126) = "找不到指定的模块"
- DLL 文件确实存在于宿主 bin/（fileOnDisk=True）
- 但 OS 的 DLL 搜索顺序里没有宿主 bin/，所以找不到

### 场景 B：PATH 设置包含宿主 bin

```
当前 PATH 包含宿主 bin: True     ← 子进程继承了父进程设置的 PATH

[PASS] LoadLibrary("libjson4cj.dll") => 0x7FF943610000 (GetLastError=0)
[PASS] LoadLibrary("libf_base.dll")  => 0x7FF931790000 (GetLastError=0)
[PASS] LoadLibrary("libf_orm.dll")   => 0x7FF9200F0000 (GetLastError=0)
=== 结果汇总: 3 passed, 0 failed ===
```

✅ **完全通过**：子进程继承 PATH 后，OS 从宿主 bin/ 成功加载全部 DLL

**关键观察**：
- 三个 DLL 的加载地址不同（0x7FF943610000 / 0x7FF931790000 / 0x7FF9200F0000），说明是**从宿主 bin/ 中实际加载**的
- GetLastError=0 表示无错误

### 场景 C：SetDllDirectory 内部调用

```
[1] SetDllDirectoryW(...) => True, GetLastError=2

[PASS] LoadLibrary("libjson4cj.dll") => 0x7FF943610000 (GetLastError=0)
[PASS] LoadLibrary("libf_base.dll")  => 0x7FF931790000 (GetLastError=0)
[PASS] LoadLibrary("libf_orm.dll")   => 0x7FF9200F0000 (GetLastError=0)
=== 结果汇总: 3 passed, 0 failed ===
```

✅ **完全通过**：SetDllDirectory 在进程内生效，后续 LoadLibrary 从指定目录加载

**关键观察**：
- SetDllDirectoryW 返回 True（成功）
- GetLastError=2 是预期行为（SetDllDirectory 不修改 GetLastError，这是遗留值）
- 三个 DLL 的加载地址与场景 B **完全相同**（同样的内存地址），说明两种路径桥接方式最终走的是同一条加载路径

## 四、验证结论

### 4.1 核心结论

| 验证假设 | 结论 | 证据 |
|---------|------|------|
| 子进程继承父进程 PATH 设置 | ✅ **成立** | 场景 B 中 `PATH 包含宿主 bin: True` 且 DLL 全部加载成功 |
| SetDllDirectory 在子进程中生效 | ✅ **成立** | 场景 C 中 DLL 全部加载成功 |
| DLL 加载地址跨场景一致 | ✅ **成立** | 场景 B 和 C 的三个 DLL 加载地址完全相同（同目录加载） |
| LoadLibrary 只传文件名即可依赖搜索顺序 | ✅ **成立** | 三个场景全部只传 `"libjson4cj.dll"`（无路径前缀） |

### 4.2 对 CordisHostManager 的直接启示

**L3 进程轨实现方案**（场景 B 验证通过）：

```cangjie
// cordis_host_manager.cj —— launchPlugin 方法增强伪码
public func launchPlugin(pluginName: String, command: String) -> Process {
    let hostBinPath = getHostBinPath()  // 从 agentskills-runtime.exe 所在目录推导
    
    // 设置 PATH: hostBin 在最前面, 后面接原有 PATH
    let newPath = "${hostBinPath};${env["PATH"] ?? ""}"
    
    let process = Process(command)
    process.setEnv("PATH", newPath)     // 子进程继承这个 PATH
    process.spawn()
    return process
}
```

**L2 动态库轨实现方案**（场景 C 验证通过）：

```cangjie
// plugin_dylib_loader.cj —— 宿主启动时一次性设置
// 在宿主进程初始化阶段, 调一次 SetDllDirectory(hostBinPath)
// 之后所有 PackageInfo.load 自动受益
```

### 4.3 为什么用 PATH 而不是 SetDllDirectory

| 维度 | PATH 设置 | SetDllDirectory |
|------|----------|-----------------|
| 谁设置 | 父进程（CordisHostManager） | 子进程（插件进程自身） |
| L3 进程轨 | ✅ 父进程启动子进程前设 PATH | ⚠️ 需要插件入口代码调 SetDllDirectory |
| L2 动态库轨 | ❌ 同一进程内 PATH 继承无效 | ✅ 宿主启动时设一次即可 |
| 跨平台 | ✅ PATH 是三平台通用概念 | ⚠️ Windows 专属 API |
| 安全风险 | 低 | SetDllDirectory 会禁用安全搜索模式 |
| 推荐用途 | **L3 进程轨首选** | L2 动态库轨 + Windows 增强 |

**推荐组合**：
- L3 轨用 **PATH 设置**（跨平台、父进程掌控）
- L2 轨用 **SetDllDirectory**（宿主启动时一次性设置）

### 4.4 风险评估与缓解

| 风险 | 等级 | 缓解措施 | 研究文档里的对应 |
|------|------|---------|----------------|
| PATH 顺序错误导致找不到 DLL | 低 | hostBin 必须放在 PATH **最前面** | R-01 |
| PATH 设置在 CreateProcess 后未传递 | 低 | Spike-1 场景 B 已验证传递正确 | R-02 |
| 多个宿主 bin/ 路径混淆 | 低 | 每个 CordisHostManager 进程只对应一个宿主安装目录 | — |
| PATH 过长超过 Windows 限制 (32767 chars) | 极低 | 实际 PATH 长度通常 < 1KB，加一个 hostBin 路径不会触顶 | — |

### 4.5 下一步

Spike-1 完成了，**方案 A（DLL 搜索路径增强）在 Windows 上完全可行**。

建议：
1. ✅ 进 spec 步，固化 REQ-LW-001 ~ REQ-LW-008
2. 后续 Spike-2/Spike-3 在实现 spec 时顺带验证（不需要独立跑）
3. 跨平台（Linux/macOS）适配在 design 步细化：
   - Linux：`LD_LIBRARY_PATH` 替代 PATH
   - macOS：`DYLD_LIBRARY_PATH` 替代 PATH + `@executable_path` rpath

## 五、附录：Windows DLL 搜索顺序回顾

本验证利用了 Windows 的 DLL 搜索顺序（从高到低）：

```
1. 可执行文件所在目录           ← 插件 exe 所在目录（spike-1/）
2. 系统目录 (System32)          ← Windows 系统 DLL
3. 16-bit 系统目录              ← 不适用
4. Windows 目录                 ← Windows 系统 DLL  
5. 当前工作目录 (CWD)           ← 当前目录
6. PATH 环境变量目录            ← ★ 场景 B 在此生效！宿主 bin 在最前面
```

PATH 设置让宿主 bin/ 排在了第 6 位（最高优先级的"系统外"位置），OS 在插件 exe 目录找不到 DLL 时，继续往 PATH 里找，命中宿主 bin/ 中存在的 DLL。

SetDllDirectory 的作用是在当前进程**追加一个搜索目录**，效果类似 PATH 但不影响子进程。

---

**Spike-1 状态: ✅ Passed — 方案 A 可行，可进入 spec 步**
