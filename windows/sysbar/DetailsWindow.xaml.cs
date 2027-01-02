using System.ComponentModel;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Input;
using System.Windows.Media;

namespace SysBar;

public partial class DetailsWindow : Window
{
    // Dark palette
    private static readonly SolidColorBrush DarkCanvas = Freeze(0x11, 0x13, 0x18);
    private static readonly SolidColorBrush DarkSurface = Freeze(0x18, 0x1B, 0x22);
    private static readonly SolidColorBrush DarkElevated = Freeze(0x22, 0x26, 0x31);
    private static readonly SolidColorBrush DarkBorder = Freeze(0x26, 0x2B, 0x36);
    private static readonly SolidColorBrush DarkPrimary = Freeze(0xF0, 0xF2, 0xF5);
    private static readonly SolidColorBrush DarkSecondary = Freeze(0x8A, 0x93, 0xA5);
    private static readonly SolidColorBrush DarkMuted = Freeze(0x84, 0x8D, 0x9F);
    private static readonly SolidColorBrush DarkNormal = Freeze(0x5B, 0x9B, 0xF8);
    private static readonly SolidColorBrush DarkWarning = Freeze(0xE5, 0xA9, 0x3C);
    private static readonly SolidColorBrush DarkCritical = Freeze(0xE5, 0x53, 0x4B);
    private static readonly SolidColorBrush DarkBannerBg = Freeze(0x2B, 0x22, 0x14);
    private static readonly SolidColorBrush DarkBannerBorder = Freeze(0x57, 0x41, 0x1D);
    private static readonly SolidColorBrush DarkBannerText = Freeze(0xF5, 0xC9, 0x77);

    // Light palette
    private static readonly SolidColorBrush LightCanvas = Freeze(0xF4, 0xF5, 0xF7);
    private static readonly SolidColorBrush LightSurface = Freeze(0xFF, 0xFF, 0xFF);
    private static readonly SolidColorBrush LightElevated = Freeze(0xEC, 0xEF, 0xF4);
    private static readonly SolidColorBrush LightBorder = Freeze(0xE2, 0xE5, 0xEC);
    private static readonly SolidColorBrush LightPrimary = Freeze(0x11, 0x14, 0x1B);
    private static readonly SolidColorBrush LightSecondary = Freeze(0x5A, 0x62, 0x72);
    private static readonly SolidColorBrush LightMuted = Freeze(0x59, 0x62, 0x73);
    private static readonly SolidColorBrush LightNormal = Freeze(0x25, 0x63, 0xEB);
    private static readonly SolidColorBrush LightWarning = Freeze(0xD9, 0x77, 0x06);
    private static readonly SolidColorBrush LightCritical = Freeze(0xDC, 0x26, 0x26);
    private static readonly SolidColorBrush LightBannerBg = Freeze(0xFE, 0xF7, 0xE6);
    private static readonly SolidColorBrush LightBannerBorder = Freeze(0xED, 0xD2, 0x96);
    private static readonly SolidColorBrush LightBannerText = Freeze(0x8A, 0x54, 0x09);

    private static readonly SolidColorBrush OnlineDotBrush = Freeze(0x22, 0xC5, 0x5E);
    private static readonly SolidColorBrush OfflineDotBrush = Freeze(0xE5, 0x53, 0x4B);

    private TelemetrySnapshot? _lastSnapshot;
    private bool _lastLightTheme;
    private bool _isSyncingSettings;
    private bool _showingSettings;
    private bool _elevationBannerDismissed;

    public bool AllowClose { get; set; }

    public DetailsWindow()
    {
        InitializeComponent();
        _lastLightTheme = NativeMethods.IsTaskbarLightTheme();
        ApplyTheme(_lastLightTheme);
        Activated += (_, _) => SyncSettings();
        SyncSettings();
    }

    public void SyncSettings()
    {
        if (System.Windows.Application.Current is not App app)
        {
            return;
        }

        _isSyncingSettings = true;
        try
        {
            OverlayCheckBox.IsChecked = app.Settings.OverlayEnabled;
            PrefOverlayCheckBox.IsChecked = app.Settings.OverlayEnabled;
            PrefStartMinimizedCheckBox.IsChecked = app.Settings.StartMinimized;
            PrefMinimizeToTrayCheckBox.IsChecked = app.Settings.MinimizeToTray;
            PrefMinimizeOnCloseCheckBox.IsChecked = app.Settings.MinimizeOnClose;
            PrefRunOnStartupCheckBox.IsChecked = App.RunOnWindowsStartup;

            string minimizeLabel = app.Settings.MinimizeToTray ? "Minimize to tray" : "Minimize";
            string closeLabel = app.Settings.MinimizeOnClose ? "Hide to tray" : "Close";
            MinimizeButton.ToolTip = minimizeLabel;
            CloseButton.ToolTip = closeLabel;
            AutomationProperties.SetName(MinimizeButton, minimizeLabel);
            AutomationProperties.SetName(CloseButton, closeLabel);
        }
        finally
        {
            _isSyncingSettings = false;
        }
    }

    internal void UpdateSnapshot(TelemetrySnapshot snapshot, bool isLightTheme)
    {
        _lastSnapshot = snapshot;
        _lastLightTheme = isLightTheme;
        ApplyTheme(isLightTheme);

        if (snapshot.IsOnline)
        {
            StatusDot.Fill = OnlineDotBrush;
            StatusText.Text = "Live";
            ElevationBanner.Visibility = snapshot.NeedsElevation && !_elevationBannerDismissed
                ? Visibility.Visible
                : Visibility.Collapsed;
        }
        else
        {
            StatusDot.Fill = OfflineDotBrush;
            StatusText.Text = "Offline";
            ElevationBanner.Visibility = Visibility.Collapsed;
        }

        UpdatedText.Text = snapshot.UpdatedAt;

        CpuLoadText.Text = snapshot.CpuLoad;
        CpuTempText.Text = snapshot.CpuTemp;
        CpuClockText.Text = snapshot.CpuClock;
        CpuPowerText.Text = snapshot.CpuPower;
        UpdateBar(CpuBarTrack, CpuBarFill, snapshot.CpuLoadPct, isLightTheme);

        RamLoadText.Text = snapshot.RamLoad;
        RamUsedText.Text = snapshot.RamUsed;
        RamAvailableText.Text = snapshot.RamAvailable;
        UpdateBar(RamBarTrack, RamBarFill, snapshot.RamLoadPct, isLightTheme);

        GpuLoadText.Text = snapshot.GpuLoad;
        GpuClockText.Text = snapshot.GpuClock;
        GpuTempText.Text = snapshot.GpuTemp;
        UpdateBar(GpuBarTrack, GpuBarFill, snapshot.GpuLoadPct, isLightTheme);

        DiskTempText.Text = snapshot.DiskTemp;
        DiskReadText.Text = snapshot.DiskRead;
        DiskWriteText.Text = snapshot.DiskWrite;
        NetDownText.Text = $"{snapshot.NetDown}/s";
        NetUpText.Text = $"{snapshot.NetUp}/s";
    }

    private static SolidColorBrush GetLoadBrush(double? pct, bool isLightTheme)
    {
        if (!pct.HasValue)
        {
            return isLightTheme ? LightMuted : DarkMuted;
        }

        if (pct.Value >= 90.0)
        {
            return isLightTheme ? LightCritical : DarkCritical;
        }

        if (pct.Value >= 75.0)
        {
            return isLightTheme ? LightWarning : DarkWarning;
        }

        return isLightTheme ? LightNormal : DarkNormal;
    }

    private static void UpdateBar(
        System.Windows.Controls.Border track,
        System.Windows.Controls.Border fill,
        double? pct,
        bool isLightTheme)
    {
        fill.Background = GetLoadBrush(pct, isLightTheme);

        if (!pct.HasValue || track.ActualWidth <= 0)
        {
            fill.Width = 0;
            return;
        }

        double clamped = Math.Clamp(pct.Value, 0.0, 100.0);
        fill.Width = track.ActualWidth * (clamped / 100.0);
    }

    private void OnWindowSizeChanged(object sender, SizeChangedEventArgs e)
    {
        if (_lastSnapshot is null)
        {
            return;
        }

        UpdateBar(CpuBarTrack, CpuBarFill, _lastSnapshot.CpuLoadPct, _lastLightTheme);
        UpdateBar(RamBarTrack, RamBarFill, _lastSnapshot.RamLoadPct, _lastLightTheme);
        UpdateBar(GpuBarTrack, GpuBarFill, _lastSnapshot.GpuLoadPct, _lastLightTheme);
    }

    private void ApplyTheme(bool isLightTheme)
    {
        SolidColorBrush canvas = isLightTheme ? LightCanvas : DarkCanvas;
        SolidColorBrush surface = isLightTheme ? LightSurface : DarkSurface;
        SolidColorBrush elevated = isLightTheme ? LightElevated : DarkElevated;
        SolidColorBrush border = isLightTheme ? LightBorder : DarkBorder;
        SolidColorBrush primary = isLightTheme ? LightPrimary : DarkPrimary;
        SolidColorBrush secondary = isLightTheme ? LightSecondary : DarkSecondary;
        SolidColorBrush muted = isLightTheme ? LightMuted : DarkMuted;

        WindowBorder.Background = canvas;
        WindowBorder.BorderBrush = border;
        FooterBorder.BorderBrush = border;

        StatusDivider.Background = border;
        CpuVDivider.Background = border;
        IoVDivider.Background = border;

        ElevationBanner.Background = isLightTheme ? LightBannerBg : DarkBannerBg;
        ElevationBanner.BorderBrush = isLightTheme ? LightBannerBorder : DarkBannerBorder;
        ElevationBannerText.Foreground = isLightTheme ? LightBannerText : DarkBannerText;
        RestartAsAdminButton.Foreground = primary;
        RestartAsAdminButton.Background = surface;
        RestartAsAdminButton.BorderBrush = isLightTheme ? LightBannerBorder : DarkBannerBorder;
        DismissBannerButton.Foreground = isLightTheme ? LightBannerText : DarkBannerText;

        CpuSurface.Background = surface;
        CpuSurface.BorderBrush = border;
        MemorySurface.Background = surface;
        MemorySurface.BorderBrush = border;
        GpuSurface.Background = surface;
        GpuSurface.BorderBrush = border;
        IoSurface.Background = surface;
        IoSurface.BorderBrush = border;

        CpuBarTrack.Background = elevated;
        RamBarTrack.Background = elevated;
        GpuBarTrack.Background = elevated;

        TitleText.Foreground = primary;
        SettingsButton.Foreground = _showingSettings ? primary : secondary;
        MinimizeButton.Foreground = secondary;
        CloseButton.Foreground = secondary;
        StatusText.Foreground = secondary;
        UpdatedText.Foreground = muted;

        CpuHeader.Foreground = muted;
        MemoryHeader.Foreground = muted;
        GpuHeader.Foreground = muted;
        StorageHeader.Foreground = muted;
        NetworkHeader.Foreground = muted;

        CpuLoadText.Foreground = primary;
        RamLoadText.Foreground = primary;
        GpuLoadText.Foreground = primary;

        CpuTempLabel.Foreground = secondary;
        CpuClockLabel.Foreground = secondary;
        CpuPowerLabel.Foreground = secondary;
        RamUsedLabel.Foreground = secondary;
        RamAvailableLabel.Foreground = secondary;
        GpuClockLabel.Foreground = secondary;
        GpuTempLabel.Foreground = secondary;
        DiskTempLabel.Foreground = secondary;
        DiskReadLabel.Foreground = secondary;
        DiskWriteLabel.Foreground = secondary;
        NetDownLabel.Foreground = secondary;
        NetUpLabel.Foreground = secondary;

        NetDownArrow.Stroke = secondary;
        NetUpArrow.Stroke = secondary;

        CpuTempText.Foreground = primary;
        CpuClockText.Foreground = primary;
        CpuPowerText.Foreground = primary;
        RamUsedText.Foreground = primary;
        RamAvailableText.Foreground = primary;
        GpuClockText.Foreground = primary;
        GpuTempText.Foreground = primary;
        DiskTempText.Foreground = primary;
        DiskReadText.Foreground = primary;
        DiskWriteText.Foreground = primary;
        NetDownText.Foreground = primary;
        NetUpText.Foreground = primary;

        OverlayCheckBox.Foreground = secondary;
        FooterVersionText.Foreground = muted;
        TaskManagerButton.Foreground = primary;
        TaskManagerButton.Background = surface;
        TaskManagerButton.BorderBrush = border;

        SettingsSurface.Background = surface;
        SettingsSurface.BorderBrush = border;
        SettingsHeader.Foreground = muted;
        SettingsDoneButton.Foreground = primary;
        SettingsDoneButton.Background = elevated;
        SettingsDoneButton.BorderBrush = border;

        SettingsDivider1.Background = border;
        SettingsDivider2.Background = border;
        SettingsDivider3.Background = border;
        SettingsDivider4.Background = border;

        PrefOverlayTitle.Foreground = primary;
        PrefOverlaySubtitle.Foreground = secondary;
        PrefStartMinimizedTitle.Foreground = primary;
        PrefStartMinimizedSubtitle.Foreground = secondary;
        PrefMinimizeToTrayTitle.Foreground = primary;
        PrefMinimizeToTraySubtitle.Foreground = secondary;
        PrefMinimizeOnCloseTitle.Foreground = primary;
        PrefMinimizeOnCloseSubtitle.Foreground = secondary;
        PrefRunOnStartupTitle.Foreground = primary;
        PrefRunOnStartupSubtitle.Foreground = secondary;

        PrefOverlayCheckBox.Foreground = secondary;
        PrefStartMinimizedCheckBox.Foreground = secondary;
        PrefMinimizeToTrayCheckBox.Foreground = secondary;
        PrefMinimizeOnCloseCheckBox.Foreground = secondary;
        PrefRunOnStartupCheckBox.Foreground = secondary;
    }

    private void SetSettingsVisible(bool showSettings)
    {
        _showingSettings = showSettings;
        TelemetryScrollViewer.Visibility = showSettings ? Visibility.Collapsed : Visibility.Visible;
        SettingsScrollViewer.Visibility = showSettings ? Visibility.Visible : Visibility.Collapsed;
        OverlayCheckBox.Visibility = showSettings ? Visibility.Collapsed : Visibility.Visible;
        FooterVersionText.Visibility = showSettings ? Visibility.Visible : Visibility.Collapsed;
        ApplyTheme(_lastLightTheme);
    }

    private void OnWindowPreviewKeyDown(object sender, System.Windows.Input.KeyEventArgs e)
    {
        if (e.Key == Key.Escape && _showingSettings)
        {
            SetSettingsVisible(false);
            e.Handled = true;
        }
        else if (e.Key == Key.OemComma && Keyboard.Modifiers == ModifierKeys.Control)
        {
            if (!_showingSettings)
            {
                SyncSettings();
            }

            SetSettingsVisible(!_showingSettings);
            e.Handled = true;
        }
    }

    private void OnSettingsClick(object sender, RoutedEventArgs e)
    {
        if (!_showingSettings)
        {
            SyncSettings();
        }

        SetSettingsVisible(!_showingSettings);
    }

    private void OnSettingsDoneClick(object sender, RoutedEventArgs e)
    {
        SetSettingsVisible(false);
    }

    private void OnRestartAsAdminClick(object sender, RoutedEventArgs e)
    {
        if (System.Windows.Application.Current is App app)
        {
            app.RestartAsAdministrator();
        }
    }

    private void OnDismissBannerClick(object sender, RoutedEventArgs e)
    {
        _elevationBannerDismissed = true;
        ElevationBanner.Visibility = Visibility.Collapsed;
    }

    private void OnMinimizeClick(object sender, RoutedEventArgs e)
    {
        if (System.Windows.Application.Current is App app && app.Settings.MinimizeToTray)
        {
            Hide();
            return;
        }

        WindowState = WindowState.Minimized;
    }

    private void OnCloseClick(object sender, RoutedEventArgs e)
    {
        Close();
    }

    private void OnOverlayCheckChanged(object sender, RoutedEventArgs e)
    {
        if (_isSyncingSettings || System.Windows.Application.Current is not App app)
        {
            return;
        }

        bool isChecked = sender is System.Windows.Controls.CheckBox cb && cb.IsChecked == true;
        app.SetOverlayEnabled(isChecked);
    }

    private void OnStartMinimizedCheckChanged(object sender, RoutedEventArgs e)
    {
        if (_isSyncingSettings || System.Windows.Application.Current is not App app)
        {
            return;
        }

        app.SetStartMinimized(PrefStartMinimizedCheckBox.IsChecked == true);
    }

    private void OnMinimizeToTrayCheckChanged(object sender, RoutedEventArgs e)
    {
        if (_isSyncingSettings || System.Windows.Application.Current is not App app)
        {
            return;
        }

        app.SetMinimizeToTray(PrefMinimizeToTrayCheckBox.IsChecked == true);
    }

    private void OnMinimizeOnCloseCheckChanged(object sender, RoutedEventArgs e)
    {
        if (_isSyncingSettings || System.Windows.Application.Current is not App app)
        {
            return;
        }

        app.SetMinimizeOnClose(PrefMinimizeOnCloseCheckBox.IsChecked == true);
    }

    private void OnRunOnStartupCheckChanged(object sender, RoutedEventArgs e)
    {
        if (_isSyncingSettings || System.Windows.Application.Current is not App app)
        {
            return;
        }

        app.SetRunOnWindowsStartup(PrefRunOnStartupCheckBox.IsChecked == true);
    }

    private void OnTaskManagerClick(object sender, RoutedEventArgs e)
    {
        SysBar.MainWindow.OpenTaskManager();
    }

    protected override void OnStateChanged(EventArgs e)
    {
        base.OnStateChanged(e);
        if (WindowState == WindowState.Minimized &&
            System.Windows.Application.Current is App app &&
            app.Settings.MinimizeToTray)
        {
            Hide();
            WindowState = WindowState.Normal;
        }
    }

    protected override void OnClosing(CancelEventArgs e)
    {
        if (!AllowClose)
        {
            if (System.Windows.Application.Current is App app && app.Settings.MinimizeOnClose)
            {
                e.Cancel = true;
                Hide();
                return;
            }

            AllowClose = true;
            System.Windows.Application.Current.Shutdown();
            return;
        }

        base.OnClosing(e);
    }

    private static SolidColorBrush Freeze(byte r, byte g, byte b)
    {
        var brush = new SolidColorBrush(System.Windows.Media.Color.FromRgb(r, g, b));
        brush.Freeze();
        return brush;
    }
}
