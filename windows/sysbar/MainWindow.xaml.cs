using System.Diagnostics;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Threading;

namespace SysBar;

public partial class MainWindow : Window
{
    private static readonly SolidColorBrush LightForeground = CreateFrozenBrush(0xF3, 0xF3, 0xF3);
    private static readonly SolidColorBrush LightMutedForeground = CreateFrozenBrush(0xB8, 0xF3, 0xF3, 0xF3);
    private static readonly SolidColorBrush DarkForeground = CreateFrozenBrush(0x1A, 0x1A, 0x1A);
    private static readonly SolidColorBrush DarkMutedForeground = CreateFrozenBrush(0xB8, 0x1A, 0x1A, 0x1A);

    private readonly SensorClient _client = new();
    private readonly DispatcherTimer _timer;
    private readonly System.Windows.Controls.ContextMenu _contextMenu;
    private IntPtr _hwnd;
    private bool _isUpdating;
    private bool _pollingStarted;

    internal event Action<TelemetrySnapshot>? SnapshotUpdated;
    public bool OverlayEnabled { get; set; } = true;

    public MainWindow()
    {
        InitializeComponent();

        _contextMenu = BuildContextMenu();
        _timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(1000) };
        _timer.Tick += async (_, _) => await UpdateAsync();

        SourceInitialized += OnSourceInitialized;
        Loaded += (_, _) => StartPolling();
        MouseLeftButtonUp += (_, _) =>
        {
            if (System.Windows.Application.Current is App app)
            {
                app.ShowDetailsWindow();
            }
        };
        MouseRightButtonUp += OnRightButtonUp;
    }

    public void StartPolling()
    {
        if (_pollingStarted)
        {
            return;
        }

        _pollingStarted = true;
        _timer.Start();
        _ = UpdateAsync();
    }

    public void DisposeClient()
    {
        _timer.Stop();
        _client.Dispose();
    }

    public void SetOverlayEnabled(bool enabled)
    {
        OverlayEnabled = enabled;
        if (!enabled)
        {
            Hide();
            return;
        }

        if (_hwnd == IntPtr.Zero)
        {
            Show();
        }

        PositionOnTaskbar();
    }

    private void OnSourceInitialized(object? sender, EventArgs e)
    {
        _hwnd = new WindowInteropHelper(this).Handle;
        long exStyle = NativeMethods.GetWindowLongPtr(_hwnd, NativeMethods.GWL_EXSTYLE).ToInt64();
        exStyle |= NativeMethods.WS_EX_TOOLWINDOW | NativeMethods.WS_EX_NOACTIVATE;
        NativeMethods.SetWindowLongPtr(_hwnd, NativeMethods.GWL_EXSTYLE, new IntPtr(exStyle));
    }

    private void OnRightButtonUp(object sender, MouseButtonEventArgs e)
    {
        _contextMenu.PlacementTarget = this;
        _contextMenu.IsOpen = true;
        e.Handled = true;
    }

    private async Task UpdateAsync()
    {
        if (_isUpdating)
        {
            return;
        }

        _isUpdating = true;
        try
        {
            TelemetrySnapshot snapshot = await _client.FetchAsync();
            ApplySnapshot(snapshot);
            ApplyTheme();
            UpdateLayout();
            PositionOnTaskbar();
            SnapshotUpdated?.Invoke(snapshot);
        }
        finally
        {
            _isUpdating = false;
        }
    }

    private void ApplySnapshot(TelemetrySnapshot snapshot)
    {
        CpuLoadRun.Text = snapshot.CpuLoad;
        CpuTempText.Text = snapshot.CpuTemp;
        CpuPowerText.Text = snapshot.CpuPower;
        RamLoadRun.Text = snapshot.RamLoad;
        GpuLoadRun.Text = snapshot.GpuLoad;
        NetDownText.Text = snapshot.NetDown;
        NetUpText.Text = snapshot.NetUp;
        RamUsedText.Text = snapshot.RamUsed;

        bool hideExtraCpu = snapshot.CpuTemp == "--" && snapshot.CpuPower == "--";
        CpuTempText.Visibility = hideExtraCpu ? Visibility.Collapsed : Visibility.Visible;
        CpuPowerText.Visibility = hideExtraCpu ? Visibility.Collapsed : Visibility.Visible;
    }

    private void ApplyTheme()
    {
        bool isLight = NativeMethods.IsTaskbarLightTheme();
        SolidColorBrush brush = isLight ? DarkForeground : LightForeground;
        SolidColorBrush mutedBrush = isLight ? DarkMutedForeground : LightMutedForeground;
        CpuLoadText.Foreground = brush;
        CpuPrefixRun.Foreground = mutedBrush;
        CpuTempText.Foreground = brush;
        CpuPowerText.Foreground = brush;
        RamLoadText.Foreground = brush;
        RamPrefixRun.Foreground = mutedBrush;
        GpuLoadText.Foreground = brush;
        GpuPrefixRun.Foreground = mutedBrush;
        NetDownText.Foreground = brush;
        NetUpText.Foreground = brush;
        NetDownArrow.Stroke = brush;
        NetUpArrow.Stroke = brush;
        RamUsedText.Foreground = brush;
    }

    private void PositionOnTaskbar()
    {
        if (_hwnd == IntPtr.Zero)
        {
            return;
        }

        if (!OverlayEnabled)
        {
            Hide();
            return;
        }

        if (NativeMethods.IsFullscreenAppActive())
        {
            Hide();
            return;
        }

        IntPtr taskbar = NativeMethods.FindWindow("Shell_TrayWnd", null);
        if (taskbar == IntPtr.Zero)
        {
            return;
        }

        IntPtr trayNotify = NativeMethods.FindWindowEx(taskbar, IntPtr.Zero, "TrayNotifyWnd", null);
        if (trayNotify == IntPtr.Zero)
        {
            return;
        }

        if (!NativeMethods.GetWindowRect(taskbar, out NativeMethods.RECT taskbarRect) ||
            !NativeMethods.GetWindowRect(trayNotify, out NativeMethods.RECT trayRect))
        {
            return;
        }

        uint dpi = NativeMethods.GetDpiForWindow(taskbar);
        double scale = dpi > 0 ? dpi / 96.0 : 1.0;

        double taskbarHeightDip = (taskbarRect.Bottom - taskbarRect.Top) / scale;
        if (taskbarHeightDip > 0 && Math.Abs(Height - taskbarHeightDip) > 0.5)
        {
            Height = taskbarHeightDip;
            UpdateLayout();
        }

        int widthPx = (int)Math.Ceiling(ActualWidth * scale);
        int marginPx = (int)Math.Round(8 * scale);
        int x = Math.Max(taskbarRect.Left, trayRect.Left - widthPx - marginPx);
        int y = taskbarRect.Top;

        if (!IsVisible)
        {
            Show();
        }

        NativeMethods.SetWindowPos(
            _hwnd,
            NativeMethods.HWND_TOPMOST,
            x,
            y,
            0,
            0,
            NativeMethods.SWP_NOSIZE | NativeMethods.SWP_NOACTIVATE | NativeMethods.SWP_SHOWWINDOW);
    }

    private static System.Windows.Controls.ContextMenu BuildContextMenu()
    {
        var menu = new System.Windows.Controls.ContextMenu();

        var monitorItem = new System.Windows.Controls.MenuItem { Header = "Open Monitor" };
        monitorItem.Click += (_, _) =>
        {
            if (System.Windows.Application.Current is App app)
            {
                app.ShowDetailsWindow();
            }
        };
        menu.Items.Add(monitorItem);

        var taskManagerItem = new System.Windows.Controls.MenuItem { Header = "Open Task Manager" };
        taskManagerItem.Click += (_, _) => OpenTaskManager();
        menu.Items.Add(taskManagerItem);

        var exitItem = new System.Windows.Controls.MenuItem { Header = "Exit" };
        exitItem.Click += (_, _) => System.Windows.Application.Current.Shutdown();
        menu.Items.Add(exitItem);

        return menu;
    }

    internal static void OpenTaskManager()
    {
        try
        {
            Process.Start(new ProcessStartInfo(System.IO.Path.Combine(Environment.SystemDirectory, "taskmgr.exe")) { UseShellExecute = true });
        }
        catch
        {
            // Ignore launch failures.
        }
    }

    private static SolidColorBrush CreateFrozenBrush(byte r, byte g, byte b) =>
        CreateFrozenBrush(0xFF, r, g, b);

    private static SolidColorBrush CreateFrozenBrush(byte a, byte r, byte g, byte b)
    {
        var brush = new SolidColorBrush(System.Windows.Media.Color.FromArgb(a, r, g, b));
        brush.Freeze();
        return brush;
    }
}
