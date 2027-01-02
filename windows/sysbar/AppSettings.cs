using System.Diagnostics;
using System.IO;
using System.Text.Json;
using Microsoft.Win32;

namespace SysBar;

internal sealed class AppSettings
{
    private const string RunKeyPath = @"Software\Microsoft\Windows\CurrentVersion\Run";
    private const string RunValueName = "SysBar";
    private const string ScheduledTaskName = "SysBar";

    private static bool? _cachedStartupEnabled;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true
    };

    public bool OverlayEnabled { get; set; } = true;
    public bool StartMinimized { get; set; }
    public bool MinimizeToTray { get; set; } = true;
    public bool MinimizeOnClose { get; set; } = true;

    public static string SettingsDirectory =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "SysBar");

    public static string SettingsPath => Path.Combine(SettingsDirectory, "settings.json");

    public static AppSettings Load()
    {
        try
        {
            if (!File.Exists(SettingsPath))
            {
                return new AppSettings();
            }

            string json = File.ReadAllText(SettingsPath);
            return JsonSerializer.Deserialize<AppSettings>(json, JsonOptions) ?? new AppSettings();
        }
        catch
        {
            return new AppSettings();
        }
    }

    public void Save()
    {
        try
        {
            Directory.CreateDirectory(SettingsDirectory);
            string json = JsonSerializer.Serialize(this, JsonOptions);
            File.WriteAllText(SettingsPath, json);
        }
        catch
        {
            // Ignore persistence failures.
        }
    }

    public static bool IsRunOnWindowsStartupEnabled()
    {
        if (_cachedStartupEnabled.HasValue)
        {
            return _cachedStartupEnabled.Value;
        }

        bool enabled = IsRunKeyEnabled() || IsScheduledTaskEnabled();
        _cachedStartupEnabled = enabled;
        return enabled;
    }

    public static void InvalidateStartupCache()
    {
        _cachedStartupEnabled = null;
    }

    public static bool SetRunOnWindowsStartup(bool enabled)
    {
        try
        {
            if (enabled)
            {
                if (string.IsNullOrWhiteSpace(Environment.ProcessPath))
                {
                    return false;
                }

                if (SensorClient.IsAdministrator())
                {
                    bool taskCreated = CreateScheduledTask(Environment.ProcessPath);
                    if (taskCreated)
                    {
                        DeleteRunKeyValue();
                        _cachedStartupEnabled = true;
                        return true;
                    }
                }

                using RegistryKey? key = Registry.CurrentUser.OpenSubKey(RunKeyPath, writable: true);
                if (key is null)
                {
                    return false;
                }

                key.SetValue(RunValueName, $"\"{Environment.ProcessPath}\"", RegistryValueKind.String);
                _cachedStartupEnabled = true;
                return true;
            }
            else
            {
                DeleteRunKeyValue();
                DeleteScheduledTask();
                _cachedStartupEnabled = false;
                return true;
            }
        }
        catch
        {
            return false;
        }
    }

    private static bool IsRunKeyEnabled()
    {
        try
        {
            using RegistryKey? key = Registry.CurrentUser.OpenSubKey(RunKeyPath, writable: false);
            return key?.GetValue(RunValueName) is string value && !string.IsNullOrWhiteSpace(value);
        }
        catch
        {
            return false;
        }
    }

    private static void DeleteRunKeyValue()
    {
        try
        {
            using RegistryKey? key = Registry.CurrentUser.OpenSubKey(RunKeyPath, writable: true);
            key?.DeleteValue(RunValueName, throwOnMissingValue: false);
        }
        catch
        {
            // Ignore cleanup errors.
        }
    }

    private static bool IsScheduledTaskEnabled()
    {
        return RunSchtasks($"/Query /TN \"{ScheduledTaskName}\"") == 0;
    }

    private static bool CreateScheduledTask(string exePath)
    {
        string args = $"/Create /TN \"{ScheduledTaskName}\" /TR \"\\\"{exePath}\\\"\" /SC ONLOGON /RL HIGHEST /F";
        return RunSchtasks(args) == 0;
    }

    private static void DeleteScheduledTask()
    {
        _ = RunSchtasks($"/Delete /TN \"{ScheduledTaskName}\" /F");
    }

    private static int RunSchtasks(string arguments)
    {
        try
        {
            using var process = Process.Start(new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "schtasks.exe"),
                Arguments = arguments,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            });
            if (process is null)
            {
                return -1;
            }

            if (!process.WaitForExit(3000))
            {
                try
                {
                    process.Kill();
                }
                catch
                {
                    // Ignore kill errors.
                }

                return -1;
            }

            return process.ExitCode;
        }
        catch
        {
            return -1;
        }
    }
}
