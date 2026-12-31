using System.Windows;

namespace SysBar;

public partial class App : System.Windows.Application
{
    private System.Windows.Forms.NotifyIcon? _trayIcon;
    private MainWindow? _mainWindow;
    private DetailsWindow? _detailsWindow;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _detailsWindow = new DetailsWindow();
        _mainWindow = new MainWindow();
        _mainWindow.SnapshotUpdated += snapshot =>
            _detailsWindow.UpdateSnapshot(snapshot, NativeMethods.IsTaskbarLightTheme());

        _mainWindow.Show();
        _detailsWindow.Show();

        var trayMenu = new System.Windows.Forms.ContextMenuStrip();
        trayMenu.Items.Add("Open Monitor", null, (_, _) => ShowDetailsWindow());
        trayMenu.Items.Add("Open Task Manager", null, (_, _) => SysBar.MainWindow.OpenTaskManager());
        trayMenu.Items.Add("Exit", null, (_, _) => Shutdown());

        System.Drawing.Icon trayIcon = Environment.ProcessPath is string exePath
            ? System.Drawing.Icon.ExtractAssociatedIcon(exePath) ?? System.Drawing.SystemIcons.Information
            : System.Drawing.SystemIcons.Information;

        _trayIcon = new System.Windows.Forms.NotifyIcon
        {
            Icon = trayIcon,
            Text = "SysBar",
            ContextMenuStrip = trayMenu,
            Visible = true
        };
        _trayIcon.DoubleClick += (_, _) => ShowDetailsWindow();
    }

    public void ShowDetailsWindow()
    {
        if (_detailsWindow is null)
        {
            return;
        }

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
        _mainWindow?.SetOverlayEnabled(enabled);
    }

    protected override void OnExit(ExitEventArgs e)
    {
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
