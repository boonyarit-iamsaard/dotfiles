using System.Globalization;
using System.IO;
using System.Net.Http;
using System.Text.Json;

namespace SysBar;

internal sealed record TelemetrySnapshot(
    string CpuLoad,
    string CpuTemp,
    string CpuPower,
    string CpuClock,
    string RamLoad,
    string RamUsed,
    string RamAvailable,
    string GpuLoad,
    string GpuClock,
    string DiskTemp,
    string DiskRead,
    string DiskWrite,
    string NetDown,
    string NetUp,
    string UpdatedAt,
    bool IsOnline,
    double? CpuLoadPct,
    double? RamLoadPct,
    double? GpuLoadPct)
{
    public static readonly TelemetrySnapshot Offline = new(
        "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--:--:--", false, null, null, null);
}

internal sealed class SensorClient
{
    private const string Endpoint = "http://127.0.0.1:8085/data.json";
    private readonly HttpClient _http = new() { Timeout = TimeSpan.FromMilliseconds(1500) };

    public async Task<TelemetrySnapshot> FetchAsync()
    {
        try
        {
            using Stream stream = await _http.GetStreamAsync(Endpoint).ConfigureAwait(false);
            using JsonDocument doc = await JsonDocument.ParseAsync(stream).ConfigureAwait(false);

            double? cpuLoad = null;
            double? cpuTempPkg = null;
            double? cpuTempAvg = null;
            double? cpuTempMax = null;
            double? cpuPower = null;
            double? cpuClockMax = null;
            double? ramLoad = null;
            double? ramUsed = null;
            double? ramAvailable = null;
            double? gpuLoad = null;
            double? gpuClock = null;
            double? diskTemp = null;
            double diskReadKbps = 0;
            double diskWriteKbps = 0;
            double netDownKbps = 0;
            double netUpKbps = 0;

            void Walk(JsonElement node, string? parentHardware, bool inTotalMemory, bool isVirtualNet)
            {
                string text = node.TryGetProperty("Text", out JsonElement textProp) ? textProp.GetString() ?? "" : "";
                string type = node.TryGetProperty("Type", out JsonElement typeProp) ? typeProp.GetString() ?? "" : "";
                string value = node.TryGetProperty("Value", out JsonElement valueProp) ? valueProp.GetString() ?? "" : "";

                bool nextInTotalMemory = inTotalMemory || string.Equals(text, "Total Memory", StringComparison.OrdinalIgnoreCase);
                bool inVirtualMemory = string.Equals(parentHardware, "Virtual Memory", StringComparison.OrdinalIgnoreCase);
                bool nextVirtualNet = isVirtualNet || text.Contains("vEthernet", StringComparison.OrdinalIgnoreCase);

                if (!string.IsNullOrEmpty(type) && !string.IsNullOrEmpty(value))
                {
                    if (type == "Load" && text == "CPU Total" && TryParseLeadingDouble(value, out double vCpuLoad))
                    {
                        cpuLoad = vCpuLoad;
                    }
                    else if (type == "Temperature")
                    {
                        if (text == "CPU Package" && TryParseLeadingDouble(value, out double vPkg))
                        {
                            cpuTempPkg = vPkg;
                        }
                        else if (text == "Core Average" && TryParseLeadingDouble(value, out double vAvg))
                        {
                            cpuTempAvg = vAvg;
                        }
                        else if (text == "Core Max" && TryParseLeadingDouble(value, out double vMax))
                        {
                            cpuTempMax = vMax;
                        }
                        else if (text == "Composite Temperature" && TryParseLeadingDouble(value, out double vDiskTemp))
                        {
                            diskTemp = vDiskTemp;
                        }
                    }
                    else if (type == "Power" && text == "CPU Package" && TryParseLeadingDouble(value, out double vPower))
                    {
                        cpuPower = vPower;
                    }
                    else if (type == "Clock" && text != "Bus Speed" && text != "GPU Core" && TryParseLeadingDouble(value, out double vCpuClock))
                    {
                        cpuClockMax = cpuClockMax.HasValue ? Math.Max(cpuClockMax.Value, vCpuClock) : vCpuClock;
                    }
                    else if (type == "Clock" && text == "GPU Core" && TryParseLeadingDouble(value, out double vGpuClock))
                    {
                        gpuClock = gpuClock.HasValue ? Math.Max(gpuClock.Value, vGpuClock) : vGpuClock;
                    }
                    else if (nextInTotalMemory && !inVirtualMemory && type == "Load" && text == "Memory" && TryParseLeadingDouble(value, out double vRamLoad))
                    {
                        ramLoad = vRamLoad;
                    }
                    else if (nextInTotalMemory && !inVirtualMemory && type == "Data" && text == "Memory Used" && TryParseLeadingDouble(value, out double vRamUsed))
                    {
                        ramUsed = vRamUsed;
                    }
                    else if (nextInTotalMemory && !inVirtualMemory && type == "Data" && text == "Memory Available" && TryParseLeadingDouble(value, out double vRamAvail))
                    {
                        ramAvailable = vRamAvail;
                    }
                    else if (type == "Load" && (text == "GPU Core" || text == "D3D 3D") && TryParseLeadingDouble(value, out double vGpuLoad))
                    {
                        gpuLoad = gpuLoad.HasValue ? Math.Max(gpuLoad.Value, vGpuLoad) : vGpuLoad;
                    }
                    else if (type == "Throughput" && text == "Read Rate" && TryParseThroughputKbps(value, out double vDiskRead))
                    {
                        diskReadKbps += vDiskRead;
                    }
                    else if (type == "Throughput" && text == "Write Rate" && TryParseThroughputKbps(value, out double vDiskWrite))
                    {
                        diskWriteKbps += vDiskWrite;
                    }
                    else if (!nextVirtualNet && type == "Throughput")
                    {
                        if (text == "Download Speed" && TryParseThroughputKbps(value, out double vDown))
                        {
                            netDownKbps += vDown;
                        }
                        else if (text == "Upload Speed" && TryParseThroughputKbps(value, out double vUp))
                        {
                            netUpKbps += vUp;
                        }
                    }
                }

                if (node.TryGetProperty("Children", out JsonElement children) && children.ValueKind == JsonValueKind.Array)
                {
                    foreach (JsonElement child in children.EnumerateArray())
                    {
                        Walk(child, text, nextInTotalMemory, nextVirtualNet);
                    }
                }
            }

            Walk(doc.RootElement, null, false, false);

            double? cpuTemp = cpuTempPkg ?? cpuTempAvg ?? cpuTempMax;

            return new TelemetrySnapshot(
                CpuLoad: cpuLoad.HasValue ? $"{cpuLoad.Value:0}%" : "--",
                CpuTemp: cpuTemp.HasValue ? $"{cpuTemp.Value:0}°" : "--",
                CpuPower: cpuPower.HasValue ? $"{cpuPower.Value:0}W" : "--",
                CpuClock: cpuClockMax.HasValue ? $"{cpuClockMax.Value:0} MHz" : "--",
                RamLoad: ramLoad.HasValue ? $"{ramLoad.Value:0}%" : "--",
                RamUsed: ramUsed.HasValue ? $"{ramUsed.Value:0.0}G" : "--",
                RamAvailable: ramAvailable.HasValue ? $"{ramAvailable.Value:0.0} GB" : "--",
                GpuLoad: gpuLoad.HasValue ? $"{gpuLoad.Value:0}%" : "--",
                GpuClock: gpuClock.HasValue ? $"{gpuClock.Value:0} MHz" : "--",
                DiskTemp: diskTemp.HasValue ? $"{diskTemp.Value:0}°C" : "--",
                DiskRead: $"{FormatRate(diskReadKbps)}/s",
                DiskWrite: $"{FormatRate(diskWriteKbps)}/s",
                NetDown: FormatRate(netDownKbps),
                NetUp: FormatRate(netUpKbps),
                UpdatedAt: DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture),
                IsOnline: true,
                CpuLoadPct: cpuLoad,
                RamLoadPct: ramLoad,
                GpuLoadPct: gpuLoad);
        }
        catch
        {
            return TelemetrySnapshot.Offline;
        }
    }

    private static bool TryParseLeadingDouble(string raw, out double result)
    {
        ReadOnlySpan<char> span = raw.AsSpan().Trim();
        int end = 0;
        while (end < span.Length && (char.IsDigit(span[end]) || span[end] == '.' || span[end] == '-'))
        {
            end++;
        }

        return double.TryParse(span[..end], NumberStyles.Float, CultureInfo.InvariantCulture, out result);
    }

    private static bool TryParseThroughputKbps(string raw, out double kbps)
    {
        if (!TryParseLeadingDouble(raw, out double value))
        {
            kbps = 0;
            return false;
        }

        if (raw.Contains("MB/s", StringComparison.OrdinalIgnoreCase))
        {
            kbps = value * 1024.0;
        }
        else if (raw.Contains("GB/s", StringComparison.OrdinalIgnoreCase))
        {
            kbps = value * 1024.0 * 1024.0;
        }
        else if (raw.Contains("B/s", StringComparison.OrdinalIgnoreCase) && !raw.Contains("KB/s", StringComparison.OrdinalIgnoreCase))
        {
            kbps = value / 1024.0;
        }
        else
        {
            kbps = value;
        }

        return true;
    }

    private static string FormatRate(double kbps)
    {
        if (kbps >= 1024.0)
        {
            return $"{kbps / 1024.0:0.0}M";
        }

        return $"{kbps:0}K";
    }
}
