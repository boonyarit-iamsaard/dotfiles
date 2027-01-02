using System.ComponentModel;
using System.Diagnostics;
using System.Drawing;
using System.Threading;
using System.Windows;
using System.Windows.Forms;

namespace SysBar;

public partial class App : System.Windows.Application
{
    private const string SingleInstanceMutexName = @"Local\SysBar_SingleInstance_Mutex";
    private const string ShowWindowEventName = @"Local\SysBar_ShowWindow_Event";

    private Mutex? _singleInstanceMutex;
    private EventWaitHandle? _showWindowEvent;
    private RegisteredWaitHandle? _showWindowWaitHandle;
    private NotifyIcon? _trayIcon;
    private MainWindow? _mainWindow;
    private DetailsWindow? _detailsWindow;

    internal AppSettings Settings { get; private set; } = new();
    internal static bool RunOnWindowsStartup => AppSettings.IsRunOnWindowsStartupEnabled();

    protected override void OnStartup(StartupEventArgs e)
    {
        bool startMinimizedArg = e.Args.Any(arg =>
            string.Equals(arg, "--minimized", StringComparison.OrdinalIgnoreCase));
        bool elevateWaitArg = e.Args.Any(arg =>
            string.Equals(arg, "--elevate-wait", StringComparison.OrdinalIgnoreCase));

        bool isFirstInstance = false;
        int attempts = elevateWaitArg ? 30 : 1;
        for (int i = 0; i < attempts; i++)
        {
            _singleInstanceMutex = new Mutex(initiallyOwned: true, SingleInstanceMutexName, out isFirstInstance);
            if (isFirstInstance)
            {
                break;
            }

            _singleInstanceMutex.Dispose();
            _singleInstanceMutex = null;

            if (i + 1 < attempts)
            {
                Thread.Sleep(100);
            }
        }

        _showWindowEvent = new EventWaitHandle(initialState: false, EventResetMode.AutoReset, ShowWindowEventName);

        if (!isFirstInstance)
        {
            if (!startMinimizedArg)
            {
                _showWindowEvent.Set();
            }

            _showWindowEvent.Dispose();
            _showWindowEvent = null;
            Shutdown();
            return;
        }

        base.OnStartup(e);

        Settings = AppSettings.Load();

        _showWindowWaitHandle = ThreadPool.RegisterWaitForSingleObject(
            _showWindowEvent,
            (_, _) => Dispatcher.Invoke(ShowDetailsWindow),
            state: null,
            millisecondsTimeOutInterval: -1,
            executeOnlyOnce: false);

        _detailsWindow = new DetailsWindow();
        _mainWindow = new MainWindow();
        _mainWindow.SnapshotUpdated += snapshot =>
            _detailsWindow.UpdateSnapshot(snapshot, NativeMethods.IsTaskbarLightTheme());

        _mainWindow.SetOverlayEnabled(Settings.OverlayEnabled);
        _mainWindow.StartPolling();

        _detailsWindow.SyncSettings();
        if (!Settings.StartMinimized && !startMinimizedArg)
        {
            _detailsWindow.Show();
        }

        _trayIcon = CreateTrayIcon();
    }

    private NotifyIcon CreateTrayIcon()
    {
        var trayMenu = new ContextMenuStrip();

        var openMonitorItem = new ToolStripMenuItem("Open Monitor");
        openMonitorItem.Font = new Font(openMonitorItem.Font, System.Drawing.FontStyle.Bold);
        openMonitorItem.Click += (_, _) => ShowDetailsWindow();
        trayMenu.Items.Add(openMonitorItem);

        trayMenu.Items.Add("Open Task Manager", null, (_, _) => SysBar.MainWindow.OpenTaskManager());
        trayMenu.Items.Add(new ToolStripSeparator());

        var overlayItem = new ToolStripMenuItem("Taskbar Overlay") { CheckOnClick = false };
        overlayItem.Click += (_, _) => SetOverlayEnabled(!Settings.OverlayEnabled);
        trayMenu.Items.Add(overlayItem);

        var startMinimizedItem = new ToolStripMenuItem("Start Minimized") { CheckOnClick = false };
        startMinimizedItem.Click += (_, _) => SetStartMinimized(!Settings.StartMinimized);
        trayMenu.Items.Add(startMinimizedItem);

        var minimizeToTrayItem = new ToolStripMenuItem("Minimize to Tray") { CheckOnClick = false };
        minimizeToTrayItem.Click += (_, _) => SetMinimizeToTray(!Settings.MinimizeToTray);
        trayMenu.Items.Add(minimizeToTrayItem);

        var minimizeOnCloseItem = new ToolStripMenuItem("Minimize on Close") { CheckOnClick = false };
        minimizeOnCloseItem.Click += (_, _) => SetMinimizeOnClose(!Settings.MinimizeOnClose);
        trayMenu.Items.Add(minimizeOnCloseItem);

        var startupItem = new ToolStripMenuItem("Run on Windows Startup") { CheckOnClick = false };
        startupItem.Click += (_, _) => SetRunOnWindowsStartup(!RunOnWindowsStartup);
        trayMenu.Items.Add(startupItem);

        trayMenu.Items.Add(new ToolStripSeparator());
        trayMenu.Items.Add("Exit", null, (_, _) => Shutdown());

        trayMenu.Opening += (_, _) =>
        {
            overlayItem.Checked = Settings.OverlayEnabled;
            startMinimizedItem.Checked = Settings.StartMinimized;
            minimizeToTrayItem.Checked = Settings.MinimizeToTray;
            minimizeOnCloseItem.Checked = Settings.MinimizeOnClose;
            startupItem.Checked = RunOnWindowsStartup;
        };

        Icon trayIcon = Environment.ProcessPath is string exePath
            ? Icon.ExtractAssociatedIcon(exePath) ?? SystemIcons.Information
            : SystemIcons.Information;

        var notifyIcon = new NotifyIcon
        {
            Icon = trayIcon,
            Text = "SysBar",
            ContextMenuStrip = trayMenu,
            Visible = true
        };
        notifyIcon.DoubleClick += (_, _) => ShowDetailsWindow();
        return notifyIcon;
    }

    public void ShowDetailsWindow()
    {
        if (_detailsWindow is null)
        {
            return;
        }

        _detailsWindow.SyncSettings();
        if (!_detailsWindow.IsVisible)
        {
            _detailsWindow.Show();
        }

        if (_detailsWindow.WindowState == WindowState.Minimized)
        {
            _detailsWindow.WindowState = WindowState.Normal;
        }

        _detailsWindow.Activate();
    }

    public void SetOverlayEnabled(bool enabled)
    {
        Settings.OverlayEnabled = enabled;
        Settings.Save();
        _mainWindow?.SetOverlayEnabled(enabled);
        _detailsWindow?.SyncSettings();
    }

    public void SetStartMinimized(bool enabled)
    {
        Settings.StartMinimized = enabled;
        Settings.Save();
        _detailsWindow?.SyncSettings();
    }

    public void SetMinimizeToTray(bool enabled)
    {
        Settings.MinimizeToTray = enabled;
        Settings.Save();
        _detailsWindow?.SyncSettings();
    }

    public void SetMinimizeOnClose(bool enabled)
    {
        Settings.MinimizeOnClose = enabled;
        Settings.Save();
        _detailsWindow?.SyncSettings();
    }

    public bool SetRunOnWindowsStartup(bool enabled)
    {
        bool ok = AppSettings.SetRunOnWindowsStartup(enabled);
        _detailsWindow?.SyncSettings();
        return ok;
    }

    public void RestartAsAdministrator()
    {
        if (string.IsNullOrWhiteSpace(Environment.ProcessPath))
        {
            return;
        }

        try
        {
            var startInfo = new ProcessStartInfo
            {
                FileName = Environment.ProcessPath,
                Arguments = "--elevate-wait",
                UseShellExecute = true,
                Verb = "runas"
            };

            if (Process.Start(startInfo) is not null)
            {
                ReleaseSingleInstanceMutex();
                Shutdown();
            }
        }
        catch (Win32Exception ex) when (ex.NativeErrorCode == 1223)
        {
            // User cancelled UAC prompt; keep running in standard mode.
        }
        catch
        {
            // Ignore launch failures.
        }
    }

    private void ReleaseSingleInstanceMutex()
    {
        if (_singleInstanceMutex is not null)
        {
            try
            {
                _singleInstanceMutex.ReleaseMutex();
            }
            catch (ApplicationException)
            {
                // Ignore if not owned by this thread.
            }

            _singleInstanceMutex.Dispose();
            _singleInstanceMutex = null;
        }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        _mainWindow?.DisposeClient();

        if (_showWindowWaitHandle is not null)
        {
            _showWindowWaitHandle.Unregister(null);
            _showWindowWaitHandle = null;
        }

        if (_showWindowEvent is not null)
        {
            _showWindowEvent.Dispose();
            _showWindowEvent = null;
        }

        ReleaseSingleInstanceMutex();

        if (_detailsWindow is not null)
        {
            _detailsWindow.AllowClose = true;
            _detailsWindow.Close();
            _detailsWindow = null;
        }

        if (_trayIcon is not null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
            _trayIcon = null;
        }

        base.OnExit(e);
    }
}
