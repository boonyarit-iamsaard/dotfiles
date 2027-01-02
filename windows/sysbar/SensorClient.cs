using System.Globalization;
using System.Security.Principal;
using System.Threading;
using LibreHardwareMonitor.Hardware;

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
    string GpuTemp,
    string DiskTemp,
    string DiskRead,
    string DiskWrite,
    string NetDown,
    string NetUp,
    string UpdatedAt,
    bool IsOnline,
    bool IsElevated,
    bool NeedsElevation,
    double? CpuLoadPct,
    double? RamLoadPct,
    double? GpuLoadPct)
{
    public static readonly TelemetrySnapshot Offline = new(
        "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--", "--:--:--",
        false, SensorClient.IsAdministrator(), false, null, null, null);
}

internal sealed class SensorClient : IDisposable
{
    private static readonly UpdateVisitor Visitor = new();
    private readonly Lock _lock = new();
    private readonly bool _isElevated = IsAdministrator();
    private Computer? _computer;
    private bool _disposed;

    public static bool IsAdministrator()
    {
        try
        {
            using WindowsIdentity identity = WindowsIdentity.GetCurrent();
            var principal = new WindowsPrincipal(identity);
            return principal.IsInRole(WindowsBuiltInRole.Administrator);
        }
        catch
        {
            return false;
        }
    }

    public Task<TelemetrySnapshot> FetchAsync()
    {
        return Task.Run(Fetch);
    }

    private TelemetrySnapshot Fetch()
    {
        lock (_lock)
        {
            if (_disposed)
            {
                return TelemetrySnapshot.Offline;
            }

            try
            {
                Computer computer = EnsureComputerOpen();
                computer.Accept(Visitor);

                var accumulator = new TelemetryAccumulator();
                foreach (IHardware hardware in computer.Hardware)
                {
                    accumulator.ReadHardwareTree(hardware);
                }

                return accumulator.ToSnapshot(_isElevated);
            }
            catch
            {
                return TelemetrySnapshot.Offline;
            }
        }
    }

    private Computer EnsureComputerOpen()
    {
        if (_computer is not null)
        {
            return _computer;
        }

        var computer = new Computer
        {
            IsCpuEnabled = true,
            IsGpuEnabled = true,
            IsMemoryEnabled = true,
            IsStorageEnabled = true,
            IsNetworkEnabled = true,
            IsMotherboardEnabled = false,
            IsControllerEnabled = false,
            IsBatteryEnabled = false,
            IsPsuEnabled = false
        };
        computer.Open();
        _computer = computer;
        return computer;
    }

    public void Dispose()
    {
        lock (_lock)
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
            try
            {
                _computer?.Close();
            }
            catch
            {
                // Ignore cleanup errors.
            }

            _computer = null;
        }
    }

    private sealed class TelemetryAccumulator
    {
        private double? _cpuLoad;
        private double? _cpuTempPkg;
        private double? _cpuTempAvg;
        private double? _cpuTempMax;
        private double? _cpuPower;
        private double? _cpuClockMax;
        private double? _ramLoad;
        private double? _ramUsed;
        private double? _ramAvailable;
        private double? _gpuLoad;
        private double? _gpuClock;
        private double? _gpuTemp;
        private double? _diskTemp;
        private double _diskReadKbps;
        private double _diskWriteKbps;
        private double _netDownKbps;
        private double _netUpKbps;

        public void ReadHardwareTree(IHardware hardware)
        {
            ReadHardware(hardware);
            foreach (IHardware sub in hardware.SubHardware)
            {
                ReadHardware(sub);
            }
        }

        private void ReadHardware(IHardware hardware)
        {
            switch (hardware.HardwareType)
            {
                case HardwareType.Cpu:
                    ForEachValidSensor(hardware, ReadCpuSensor);
                    break;
                case HardwareType.Memory:
                    if (!string.Equals(hardware.Name, "Virtual Memory", StringComparison.OrdinalIgnoreCase))
                    {
                        ForEachValidSensor(hardware, ReadMemorySensor);
                    }
                    break;
                case HardwareType.GpuNvidia:
                case HardwareType.GpuAmd:
                case HardwareType.GpuIntel:
                    ForEachValidSensor(hardware, ReadGpuSensor);
                    break;
                case HardwareType.Storage:
                    ForEachValidSensor(hardware, ReadStorageSensor);
                    break;
                case HardwareType.Network:
                    if (!hardware.Name.Contains("vEthernet", StringComparison.OrdinalIgnoreCase))
                    {
                        ForEachValidSensor(hardware, ReadNetworkSensor);
                    }
                    break;
            }
        }

        private static void ForEachValidSensor(IHardware hardware, Action<ISensor, double> handler)
        {
            foreach (ISensor sensor in hardware.Sensors)
            {
                if (sensor.Value is float raw && !float.IsNaN(raw))
                {
                    handler(sensor, raw);
                }
            }
        }

        private void ReadCpuSensor(ISensor sensor, double value)
        {
            switch (sensor.SensorType)
            {
                case SensorType.Load when sensor.Name == "CPU Total":
                    _cpuLoad = value;
                    break;
                case SensorType.Temperature when sensor.Name == "CPU Package":
                    _cpuTempPkg = value;
                    break;
                case SensorType.Temperature when sensor.Name == "Core Average":
                    _cpuTempAvg = value;
                    break;
                case SensorType.Temperature when sensor.Name == "Core Max":
                    _cpuTempMax = value;
                    break;
                case SensorType.Power when sensor.Name == "CPU Package":
                    _cpuPower = value;
                    break;
                case SensorType.Clock when sensor.Name != "Bus Speed":
                    _cpuClockMax = Max(_cpuClockMax, value);
                    break;
            }
        }

        private void ReadMemorySensor(ISensor sensor, double value)
        {
            if (sensor.SensorType == SensorType.Load && sensor.Name == "Memory")
            {
                _ramLoad = value;
            }
            else if (sensor.SensorType == SensorType.Data && sensor.Name == "Memory Used")
            {
                _ramUsed = value;
            }
            else if (sensor.SensorType == SensorType.Data && sensor.Name == "Memory Available")
            {
                _ramAvailable = value;
            }
        }

        private void ReadGpuSensor(ISensor sensor, double value)
        {
            if (sensor.SensorType == SensorType.Load &&
                (sensor.Name == "GPU Core" || sensor.Name == "D3D 3D"))
            {
                _gpuLoad = Max(_gpuLoad, value);
            }
            else if (sensor.SensorType == SensorType.Clock && sensor.Name == "GPU Core")
            {
                _gpuClock = Max(_gpuClock, value);
            }
            else if (sensor.SensorType == SensorType.Temperature &&
                     (sensor.Name == "GPU Core" ||
                      (sensor.Name.Contains("Temperature", StringComparison.OrdinalIgnoreCase) && !_gpuTemp.HasValue)))
            {
                _gpuTemp = value;
            }
        }

        private void ReadStorageSensor(ISensor sensor, double value)
        {
            if (sensor.SensorType == SensorType.Temperature &&
                (sensor.Name == "Composite Temperature" || (sensor.Name == "Temperature" && !_diskTemp.HasValue)))
            {
                _diskTemp = value;
            }
            else if (sensor.SensorType == SensorType.Throughput && sensor.Name == "Read Rate")
            {
                _diskReadKbps += value / 1024.0;
            }
            else if (sensor.SensorType == SensorType.Throughput && sensor.Name == "Write Rate")
            {
                _diskWriteKbps += value / 1024.0;
            }
        }

        private void ReadNetworkSensor(ISensor sensor, double value)
        {
            if (sensor.SensorType != SensorType.Throughput)
            {
                return;
            }

            if (sensor.Name == "Download Speed")
            {
                _netDownKbps += value / 1024.0;
            }
            else if (sensor.Name == "Upload Speed")
            {
                _netUpKbps += value / 1024.0;
            }
        }

        private static double Max(double? current, double candidate) =>
            current.HasValue ? Math.Max(current.Value, candidate) : candidate;

        private static string FormatRate(double kbps)
        {
            if (kbps >= 1024.0)
            {
                return $"{kbps / 1024.0:0.0}M";
            }

            return $"{kbps:0}K";
        }

        public TelemetrySnapshot ToSnapshot(bool isElevated)
        {
            double? cpuTemp = _cpuTempPkg ?? _cpuTempAvg ?? _cpuTempMax;
            bool needsElevation = !isElevated && (!cpuTemp.HasValue || !_cpuPower.HasValue);

            return new TelemetrySnapshot(
                CpuLoad: _cpuLoad.HasValue ? $"{_cpuLoad.Value:0}%" : "--",
                CpuTemp: cpuTemp.HasValue ? $"{cpuTemp.Value:0}°" : "--",
                CpuPower: _cpuPower.HasValue ? $"{_cpuPower.Value:0}W" : "--",
                CpuClock: _cpuClockMax.HasValue ? $"{_cpuClockMax.Value:0} MHz" : "--",
                RamLoad: _ramLoad.HasValue ? $"{_ramLoad.Value:0}%" : "--",
                RamUsed: _ramUsed.HasValue ? $"{_ramUsed.Value:0.0}G" : "--",
                RamAvailable: _ramAvailable.HasValue ? $"{_ramAvailable.Value:0.0} GB" : "--",
                GpuLoad: _gpuLoad.HasValue ? $"{_gpuLoad.Value:0}%" : "--",
                GpuClock: _gpuClock.HasValue ? $"{_gpuClock.Value:0} MHz" : "--",
                GpuTemp: _gpuTemp.HasValue ? $"{_gpuTemp.Value:0}°C" : "--",
                DiskTemp: _diskTemp.HasValue ? $"{_diskTemp.Value:0}°C" : "--",
                DiskRead: $"{FormatRate(_diskReadKbps)}/s",
                DiskWrite: $"{FormatRate(_diskWriteKbps)}/s",
                NetDown: FormatRate(_netDownKbps),
                NetUp: FormatRate(_netUpKbps),
                UpdatedAt: DateTime.Now.ToString("HH:mm:ss", CultureInfo.InvariantCulture),
                IsOnline: true,
                IsElevated: isElevated,
                NeedsElevation: needsElevation,
                CpuLoadPct: _cpuLoad,
                RamLoadPct: _ramLoad,
                GpuLoadPct: _gpuLoad);
        }
    }

    private sealed class UpdateVisitor : IVisitor
    {
        public void VisitComputer(IComputer computer)
        {
            computer.Traverse(this);
        }

        public void VisitHardware(IHardware hardware)
        {
            hardware.Update();
            foreach (IHardware subHardware in hardware.SubHardware)
            {
                subHardware.Accept(this);
            }
        }

        public void VisitSensor(ISensor sensor) { }
        public void VisitParameter(IParameter parameter) { }
    }
}
