using System;
using System.Diagnostics;
using System.IO;

// ============================================================
// Spike-1: HostSimulator —— 模拟 CordisHostManager
// ============================================================

class Program
{
    static void Main(string[] args)
    {
        string hostBin = @"D:\users\patrick\AppData\Roaming\agentskills-runtime-pc\runtime\win-x64\release\bin";
        string pluginExe = Path.Combine(AppContext.BaseDirectory, "PluginTester.exe");

        Console.WriteLine("=== Spike-1: HostSimulator (模拟 CordisHostManager) ===");
        Console.WriteLine("宿主 bin: " + hostBin);
        Console.WriteLine("插件 exe: " + pluginExe);
        Console.WriteLine("插件 exe 存在: " + File.Exists(pluginExe));
        Console.WriteLine();

        // --- 场景 A: 不设置 PATH (baseline) ---
        Console.WriteLine("=============================================");
        Console.WriteLine("场景 A: 不设置 PATH (baseline)");
        Console.WriteLine("=============================================");
        RunChild(pluginExe, "--mode none", null);

        Console.WriteLine();

        // --- 场景 B: PATH 包含宿主 bin ---
        Console.WriteLine("=============================================");
        Console.WriteLine("场景 B: 设置 PATH 包含宿主 bin");
        Console.WriteLine("=============================================");
        string newPath = hostBin + ";" + Environment.GetEnvironmentVariable("PATH");
        string preview = newPath.Length > 50 ? newPath.Substring(0, 50) + "..." : newPath;
        Console.WriteLine("设置子进程 PATH 前 50 chars: " + preview);
        RunChild(pluginExe, "--mode path", newPath);

        Console.WriteLine();

        // --- 场景 C: SetDllDirectory (PluginTester 内部调) ---
        Console.WriteLine("=============================================");
        Console.WriteLine("场景 C: PluginTester 内部调 SetDllDirectory");
        Console.WriteLine("=============================================");
        RunChild(pluginExe, "--mode setdll --host-bin \"" + hostBin + "\"", null);

        Console.WriteLine();
        Console.WriteLine("=== Spike-1 三种场景执行完毕 ===");
    }

    static void RunChild(string exe, string args, string customPath)
    {
        try
        {
            var psi = new ProcessStartInfo();
            psi.FileName = exe;
            psi.Arguments = args;
            psi.UseShellExecute = false;
            psi.RedirectStandardOutput = true;
            psi.RedirectStandardError = true;
            psi.CreateNoWindow = true;

            if (customPath != null)
            {
                psi.EnvironmentVariables["PATH"] = customPath;
            }

            Process p = Process.Start(psi);
            string output = p.StandardOutput.ReadToEnd();
            string error = p.StandardError.ReadToEnd();
            p.WaitForExit();

            Console.WriteLine("--- 子进程输出 ---");
            Console.WriteLine(output);
            if (!string.IsNullOrWhiteSpace(error))
            {
                Console.WriteLine("--- 子进程 stderr ---");
                Console.WriteLine(error);
            }
            Console.WriteLine("--- 子进程 exit code: " + p.ExitCode + " ---");
            p.Close();
        }
        catch (Exception ex)
        {
            Console.WriteLine("[ERROR] 启动子进程失败: " + ex.Message);
        }
    }
}
