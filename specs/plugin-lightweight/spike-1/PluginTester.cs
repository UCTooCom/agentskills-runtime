using System;
using System.Runtime.InteropServices;
using System.IO;

// ============================================================
// Spike-1: PluginTester —— 模拟 L3 进程隔离轨插件
// ============================================================

class Program
{
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr LoadLibraryW(string lpFileName);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool SetDllDirectoryW(string lpPathName);

    [DllImport("kernel32.dll", SetLastError = true)]
    static extern uint GetLastError();

    static void Main(string[] args)
    {
        string mode = "none";
        string hostBin = @"D:\users\patrick\AppData\Roaming\agentskills-runtime-pc\runtime\win-x64\release\bin";

        for (int i = 0; i < args.Length; i++)
        {
            if (args[i] == "--mode" && i + 1 < args.Length) mode = args[++i];
            if (args[i] == "--host-bin" && i + 1 < args.Length) hostBin = args[++i];
        }

        string currentPath = Environment.GetEnvironmentVariable("PATH");
        bool pathContains = currentPath != null && currentPath.Contains(hostBin);

        Console.WriteLine("=== Spike-1: PluginTester (模拟 L3 插件进程) ===");
        Console.WriteLine("进程 ID: " + System.Diagnostics.Process.GetCurrentProcess().Id);
        Console.WriteLine("工作目录: " + Environment.CurrentDirectory);
        Console.WriteLine("测试模式: " + mode);
        Console.WriteLine("宿主 bin: " + hostBin);
        Console.WriteLine("宿主 bin 存在: " + Directory.Exists(hostBin));
        Console.WriteLine("当前 PATH 包含宿主 bin: " + pathContains);
        Console.WriteLine();

        // --- Step 1: SetDllDirectory (仅 mode=setdll 时) ---
        if (mode == "setdll")
        {
            bool ok = SetDllDirectoryW(hostBin);
            uint err = GetLastError();
            Console.WriteLine("[1] SetDllDirectoryW(...) => " + ok + ", GetLastError=" + err);
        }
        else
        {
            Console.WriteLine("[1] SetDllDirectoryW 跳过 (mode=" + mode + ")");
        }
        Console.WriteLine();

        // --- Step 2: LoadLibrary 测试 ---
        string[] testDlls = { "libjson4cj.dll", "libf_base.dll", "libf_orm.dll" };
        int passCount = 0, failCount = 0;

        for (int i = 0; i < testDlls.Length; i++)
        {
            string dll = testDlls[i];
            string fullPath = Path.Combine(hostBin, dll);
            bool fileExists = File.Exists(fullPath);

            IntPtr h = LoadLibraryW(dll);
            uint err = GetLastError();

            if (h != IntPtr.Zero)
            {
                Console.WriteLine("[PASS] LoadLibrary(\"" + dll + "\") => 0x" + h.ToInt64().ToString("X8") + " (GetLastError=0, fileOnDisk=" + fileExists + ")");
                passCount++;
            }
            else
            {
                Console.WriteLine("[FAIL] LoadLibrary(\"" + dll + "\") => NULL (GetLastError=" + err + ", fileOnDisk=" + fileExists + ")");
                failCount++;
            }
        }

        Console.WriteLine();
        Console.WriteLine("=== 结果汇总: " + passCount + " passed, " + failCount + " failed ===");

        Environment.Exit(failCount > 0 ? 1 : 0);
    }
}
