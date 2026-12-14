using Microsoft.Win32;
using System;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;
using System.Windows.Media.Imaging;
using Forms = System.Windows.Forms;

[assembly: AssemblyProduct("MultiDiskSearch")]

internal static partial class Setup
{
    private static readonly Assembly App = Assembly.GetExecutingAssembly();
    private const int ReloadSetup = -100;

    sealed class SetupStopped : IOException
    {
        public readonly int Code;
        public SetupStopped(int code) { Code = code; }
    }

    static bool ShowProblem(Window owner, string directory, Exception error, FileActivity activity = null,
                            bool removing = false, bool reload = false)
    {
        var stopped = error as SetupStopped;
        var native = error as Win32Exception;
        int code = stopped != null ? stopped.Code : native != null ? native.NativeErrorCode : 0;
        string heading = removing ? "Removal stopped" : "Setup stopped";
        string advice;
        string path = directory;
        switch (code)
        {
            case 2:
                advice = removing
                    ? "Setup could not verify the registered folder or required files. Refresh setup if the installation moved. To restore missing files, repair it with the installer before removing it."
                    : activity != null && activity.FailedPath != null
                        ? "The installer engine stopped while writing the file below. Check for file locks, folder access, and free disk space, then retry."
                        : "The installer engine aborted before reporting a specific error. Review the step and file activity below, then return to setup and retry.";
                break;
            case 5: advice = "Windows denied access. Confirm administrator approval and check access to the folder below."; break;
            case 32: advice = "Close programs using MultiDiskSearch files, including active MCP clients. You can search for the affected path in Resource Monitor under CPU → Associated Handles, then retry."; break;
            case 112: advice = "Free space on the drive below, then retry."; break;
            case 1150: advice = "MultiDiskSearch requires Windows 10 or later."; break;
            case 1223: advice = "Windows approval was canceled. Return to setup to try again when ready."; break;
            case 1603:
                path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData),
                    @"Blackmagic Design\DaVinci Resolve\Support\Workflow Integration Plugins");
                advice = "Resolve integration registration failed. Close Resolve and check access to the integration folder below, then retry.";
                break;
            case 1618: advice = "Another MultiDiskSearch setup is running. Finish or close it, then refresh setup to see the current installation."; reload = true; break;
            case 1633: advice = "This installer requires 64-bit Windows."; break;
            case 1638: advice = "The installed version changed or is newer than this installer. Refresh setup to recheck it, or open the matching or newer installer."; reload = true; break;
            case 1001: advice = "Setup could not create the installation folder or write its configuration. Check folder access and available disk space. On a clean install, you can choose another folder."; break;
            case 1002:
            case 1003: advice = "Setup could not write an application or component file. Check the affected file for locks and check folder access and disk space, then retry."; break;
            case 1004:
                path = Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms);
                advice = "Setup could not update the Start menu shortcut. Check access to the folder below or turn off the shortcut in Standalone mode, then retry.";
                break;
            case 1005: advice = "Setup could not update the Windows app registration. Check with your administrator, then retry with Windows approval."; break;
            case 1006: advice = "Setup could not remove an application file. Close anything using the file or check its permissions, then retry."; break;
            case 1007: advice = "The updater could not locate the registered installation. Open the downloaded installer directly to repair the installation."; break;
            default: advice = code == 0 ? error.Message : "Windows or the setup engine stopped unexpectedly. Copy the diagnostics below to investigate before retrying."; break;
        }
        var view = (Viewbox)((DataTemplate)owner.Resources["SetupProblem"]).LoadContent();
        Fit(view);
        var popup = new Window {
            Owner = owner.IsVisible ? owner : null, Title = owner.Title, Background = owner.Background,
            Foreground = owner.Foreground, FontFamily = owner.FontFamily, FontSize = owner.FontSize,
            ShowInTaskbar = !owner.IsVisible, WindowStartupLocation = owner.IsVisible
                ? WindowStartupLocation.CenterOwner : WindowStartupLocation.CenterScreen,
            ResizeMode = ResizeMode.NoResize, SizeToContent = SizeToContent.WidthAndHeight, Content = view
        };
        popup.Resources.MergedDictionaries.Add(owner.Resources);
        ((TextBlock)view.FindName("ProblemHeading")).Text = heading;
        ((TextBlock)view.FindName("ProblemAdvice")).Text = advice;
        string failedFile = activity == null ? null : activity.FailedPath;
        string recent = activity == null ? "" : activity.RecentOperations();
        var step = (TextBlock)owner.FindName("StepTitle");
        string details = "MultiDiskSearch Setup " + App.GetName().Version.ToString(3)
            + "\nInstallation folder: " + directory
            + (path != directory ? "\nRelated folder: " + path : "")
            + (failedFile == null ? "" : "\nAffected file: " + Path.Combine(directory, failedFile))
            + (code == 0 ? "" : "\n" + (native != null ? "Windows code: " : "Setup code: ") + code)
            + (step == null || activity == null || step.Text.Length == 0 ? "" : "\nLast stage: " + step.Text)
            + (native != null ? "\n" + native.Message : "")
            + (recent.Length == 0 ? "" : "\n\nRecent file activity\n" + recent);
        ((TextBox)view.FindName("ProblemDetails")).Text = details;
        var open = (Button)view.FindName("ProblemOpen");
        string location = failedFile == null ? path : Path.GetDirectoryName(Path.Combine(directory, failedFile));
        while (!String.IsNullOrEmpty(location) && !Directory.Exists(location)) location = Path.GetDirectoryName(location);
        open.IsEnabled = !String.IsNullOrEmpty(location);
        open.Click += (s, e) => {
            try { using (Process.Start(new ProcessStartInfo(location) { UseShellExecute = true })) { } }
            catch (Exception) { open.Content = "Couldn’t open"; }
        };
        var copy = (Button)view.FindName("ProblemCopy");
        copy.Click += (s, e) => {
            try { Clipboard.SetText(advice + "\n\n" + details); copy.Content = "Copied"; }
            catch (System.Runtime.InteropServices.ExternalException) {
                var text = (TextBox)view.FindName("ProblemDetails");
                text.Focus(); text.SelectAll();
                copy.Content = "Press Ctrl+C";
            }
        };
        var refresh = (Button)view.FindName("ProblemReload");
        refresh.Visibility = reload ? Visibility.Visible : Visibility.Collapsed;
        refresh.Click += (s, e) => popup.DialogResult = true;
        return popup.ShowDialog() == true;
    }

    // Keep the installer open for reading only until Windows finishes running it.
    private static int Install(string arguments, Action<int> report = null, bool remove = false)
    {
        string staging = Path.Combine(Path.GetTempPath(), "MultiDiskSearch-" + Guid.NewGuid().ToString("N"));
        string temporary = Path.Combine(staging, "MultiDiskSearch-" + App.GetName().Version.ToString(3) +
            (remove ? "-Uninstall.exe" : "-Setup.exe"));
        var signals = new EventWaitHandle[4];
        Directory.CreateDirectory(staging);
        try
        {
            if (report != null)
                for (int i = 0; i < signals.Length; i++)
                    signals[i] = new EventWaitHandle(false, EventResetMode.ManualReset,
                        Path.GetFileName(staging) + "-" + (i + 1));
            using (var payload = App.GetManifestResourceStream(remove && !Removing ? "remover" : "installer"))
            using (var file = new FileStream(temporary, FileMode.CreateNew, FileAccess.Write, FileShare.None))
                payload.CopyTo(file);
            if (report != null) report(0);
            using (var guard = File.Open(temporary, FileMode.Open, FileAccess.Read, FileShare.Read))
            using (var process = Process.Start(new ProcessStartInfo(temporary, arguments) {
                UseShellExecute = true, Verb = "runas", WorkingDirectory = Path.GetDirectoryName(temporary)
            }))
            {
                if (report != null)
                {
                    report(1);
                    int next = 0;
                    bool exited;
                    do
                    {
                        exited = process.WaitForExit(75);
                        while (next < signals.Length && signals[next].WaitOne(0))
                            report(++next + 1);
                    } while (!exited);
                }
                else process.WaitForExit();
                return process.ExitCode;
            }
        }
        finally
        {
            foreach (var signal in signals) if (signal != null) signal.Dispose();
            try { File.Delete(temporary); } catch (IOException) { }
            try { Directory.Delete(staging); } catch (IOException) { }
        }
    }

    private static Action<int> ProgressReporter(Window window, bool mcp, bool hadMcp, bool shortcut, bool remove = false)
    {
        var labels = remove ? new[] {
            "Prepare removal", "Unregister the Resolve workflow integration", "Remove application files",
            "Remove Start menu shortcuts", "Remove the Windows app registration", "Apply your data choices"
        } : new[] {
            "Prepare installation",
            "Copy MultiDiskSearch and its runtime",
            mcp ? "Install the MCP server" : hadMcp ? "Remove the MCP server" : "Configure the app without MCP",
            "Register the DaVinci Resolve workflow integration",
            shortcut ? "Register the app in Windows and create the Start menu shortcut" :
                       "Register the app in Windows without a Start menu shortcut",
            "Verify the installed version, components and shortcut settings"
        };
        var steps = (StackPanel)window.FindName("Steps");
        var bar = (ProgressBar)window.FindName("StepsComplete");
        var title = (TextBlock)window.FindName("StepTitle");
        var count = (TextBlock)window.FindName("StepCount");
        steps.Children.Clear();
        bar.Maximum = labels.Length;
        foreach (string label in labels)
            steps.Children.Add(new TextBlock { Margin = new Thickness(0, 4, 0, 4), TextWrapping = TextWrapping.Wrap });
        return stage => window.Dispatcher.Invoke(() => {
            int current = Math.Max(0, stage - 1);
            title.Text = stage < 0 ? "Unpacking setup…" : stage == 0 ? "Waiting for Windows approval…" :
                         stage == 1 ? "Checking the installation folder…" : current == 1 ? "Copying files…" :
                         current == 2 ? "Configuring components…" : current == 3 ? "Connecting to Resolve…" :
                         current == 4 ? "Updating Windows settings…" : "Checking installed files…";
            count.Text = "Step " + (current + 1) + " of " + labels.Length;
            if (remove && stage >= 2) title.Text = labels[current];
            bar.Value = current;
            bar.IsIndeterminate = current == 0;
            for (int i = 0; i < labels.Length; i++)
            {
                var row = (TextBlock)steps.Children[i];
                row.Text = (i < current ? "✓    " : i == current ? "›     " : "      ") + labels[i];
                row.Opacity = i > current ? 0.65 : 1;
                row.Foreground = i == current ? bar.Foreground : window.Foreground;
                row.FontWeight = i == current ? FontWeights.SemiBold : FontWeights.Normal;
            }
        });
    }

    private static void Fit(Viewbox box)
    {
        box.MaxWidth = SystemParameters.WorkArea.Width - 48;
        box.MaxHeight = SystemParameters.WorkArea.Height - SystemParameters.CaptionHeight - 48;
    }

    private static bool StandaloneEnabled(string marker, string user)
    {
        if (marker.Length == 0) return false;
        if (user == "1:" + marker) return true;
        if (user == "0:" + marker) return false;
        return marker.StartsWith("1");
    }

    private static void ShowResults(Window window, string heading, string destination, bool standalone, bool mcp)
    {
        ((StackPanel)window.FindName("HomePage")).Visibility = Visibility.Collapsed;
        ((Button)window.FindName("Cancel")).Visibility = Visibility.Collapsed;
        ((TextBlock)window.FindName("ResultHeading")).Text = heading;
        ((TextBlock)window.FindName("ResultFolder")).Text = "Installed in " + destination;
        ((StackPanel)window.FindName("ResultsPage")).Visibility = Visibility.Visible;
        ((StackPanel)window.FindName("McpResult")).Visibility = mcp ? Visibility.Visible : Visibility.Collapsed;
        ((Button)window.FindName("Primary")).Content = "_Finish";
        if (!standalone) return;
        var launch = (Button)window.FindName("Launch");
        launch.Visibility = Visibility.Visible;
        launch.Click += (sender, e) => {
            try
            {
                using (Process.Start(new ProcessStartInfo(Path.Combine(destination, "MultiDiskSearch.exe")) {
                    UseShellExecute = false, WorkingDirectory = destination
                })) { }
                window.Close();
            }
            catch (Win32Exception error)
            {
                var warning = (TextBlock)window.FindName("LaunchError");
                warning.Text = "MultiDiskSearch could not start. " + error.Message;
                warning.Visibility = Visibility.Visible;
            }
        };
    }

    private static string InstallDirectory()
    {
        string dir = Registry.GetValue(@"HKEY_LOCAL_MACHINE\Software\MultiDiskSearch", "InstallDir", null) as string;
        if (String.IsNullOrWhiteSpace(dir))
            dir = Registry.GetValue(@"HKEY_LOCAL_MACHINE\Software\Microsoft\Windows\CurrentVersion\Uninstall\MultiDiskSearch",
                                    "InstallLocation", null) as string;
        if (String.IsNullOrWhiteSpace(dir))
            dir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "MultiDiskSearch");
        return Path.GetFullPath(dir);
    }

    private static bool EmptyDestination(string folder)
    {
        try { return !Directory.Exists(folder) || Directory.GetFileSystemEntries(folder).Length == 0; }
        catch (UnauthorizedAccessException) { return false; }
        catch (IOException) { return false; }
    }

    private static string ReadValue(string path)
    {
        return File.Exists(path) ? File.ReadAllText(path).Trim() : "";
    }

    private static bool BlocksInstalledVersion(Version installed, Version setup)
    {
        // The public 2.0 installer replaces the unpublished 2.1.0–2.1.27 test builds.
        bool replacesLocalTest = !Removing && setup.Major == 2 && setup.Minor == 0 && setup.Build == 0
            && installed.Major == 2 && installed.Minor == 1 && installed.Build >= 0 && installed.Build <= 27
            && installed.Revision <= 0;
        return installed > setup && !replacesLocalTest;
    }

    [STAThread]
    public static int Main(string[] args)
    {
        bool silent = args.Length > 0;
        try
        {
            if (silent && (args[0] != "/S" || args.Length > 2 ||
                (args.Length == 2 && !Regex.IsMatch(args[1], @"^/UPDATEPID=[1-9][0-9]*$"))))
                return 2;
            string directory = InstallDirectory();
            var version = App.GetName().Version;
            Version previous;
            if (Version.TryParse(ReadValue(Path.Combine(directory, "VERSION.txt")), out previous) && BlocksInstalledVersion(previous, version))
            {
                if (!silent) MessageBox.Show("A newer version of MultiDiskSearch is already installed. Use its installer to change options.",
                                             "MultiDiskSearch Setup", MessageBoxButton.OK, MessageBoxImage.Information);
                return 1638;
            }
            if (Removing && silent)
                return InUse() ? 32 : Install(RemovalArguments(directory, App.GetName().Version.ToString(3)), null, true);
            int initialCode = silent ? Install(String.Join(" ", args)) : 0;
            if (silent && (initialCode == 0 || args.Length != 2)) return initialCode;
            string preference = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
                                             "MultiDiskSearch", "standalone.txt");
            for (;;)
            {
                int result = ShowSetup(directory, preference, initialCode);
                if (result != ReloadSetup) return result;
                initialCode = 0;
                directory = InstallDirectory();
                if (Version.TryParse(ReadValue(Path.Combine(directory, "VERSION.txt")), out previous) && BlocksInstalledVersion(previous, version))
                {
                    MessageBox.Show("Open the installer for the newer version of MultiDiskSearch.", "MultiDiskSearch Setup");
                    return 1638;
                }
            }
        }
        catch (Exception error)
        {
            if (!silent) MessageBox.Show(error.Message, "MultiDiskSearch Setup", MessageBoxButton.OK, MessageBoxImage.Error);
            return 1;
        }
    }

    private static Window CreateWindow()
    {
        Window window;
        using (var layout = App.GetManifestResourceStream("layout"))
            window = (Window)XamlReader.Load(layout);
        var logo = new BitmapImage();
        using (var image = App.GetManifestResourceStream("wordmark"))
        {
            logo.BeginInit();
            logo.CacheOption = BitmapCacheOption.OnLoad;
            logo.StreamSource = image;
            logo.EndInit();
        }
        ((Image)window.FindName("Logo")).Source = logo;
        Fit((Viewbox)window.FindName("Fit"));
        // Keep taller pages within the work area when setup opens near the bottom.
        window.SizeChanged += (sender, e) => {
            if (!window.IsLoaded || !e.HeightChanged) return;
            var area = SystemParameters.WorkArea;
            if (area.Contains(window.Left, window.Top) && window.Top + e.NewSize.Height > area.Bottom)
                window.Top = Math.Max(area.Top, area.Bottom - e.NewSize.Height - 8);
        };
        return window;
    }

    private static int ShowSetup(string installed, string preference, int initialCode)
    {
        Window window = CreateWindow();
        var activity = new FileActivity(window);
        var standaloneButton = (Button)window.FindName("StandaloneButton");
        var mcpButton = (Button)window.FindName("McpButton");
        var heading = (TextBlock)window.FindName("Heading");
        var message = (TextBlock)window.FindName("Message");
        var notice = (TextBlock)window.FindName("Notice");
        var folder = (TextBox)window.FindName("Folder");
        var location = (StackPanel)window.FindName("Location");
        var progress = (StackPanel)window.FindName("Progress");
        var footer = (DockPanel)window.FindName("Footer");
        var primary = (Button)window.FindName("Primary");
        var cancel = (Button)window.FindName("Cancel");
        var browse = (Button)window.FindName("Browse");
        var version = App.GetName().Version.ToString(3);
        ((TextBlock)window.FindName("Version")).Text = "Version " + version;
        string previous = ReadValue(Path.Combine(installed, "VERSION.txt"));
        bool existing = File.Exists(Path.Combine(installed, "MultiDiskSearch.exe")) ||
                        File.Exists(Path.Combine(installed, "payload-manifest.json"));
        bool repair = existing && (previous == version || !File.Exists(Path.Combine(installed, "MultiDiskSearch.exe")));
        folder.Text = installed;
        browse.Visibility = existing ? Visibility.Collapsed : Visibility.Visible;
        string marker = ReadValue(Path.Combine(installed, "standalone-default.txt"));
        string user = ReadValue(preference);
        // Pre-2.0 installs launched only through Resolve. Never enable a new feature during upgrade.
        bool machineDefault = !existing || marker.StartsWith("1");
        bool hasOverride = marker.Length > 0 && user == (machineDefault ? "0:" : "1:") + marker;
        bool originalStandalone = existing ? StandaloneEnabled(marker, user) : !Regex.IsMatch(user, @"^0:[01]-[0-9]+$");
        bool standalone = originalStandalone;
        string programs = Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms);
        string shortcut = Path.Combine(programs, "MultiDiskSearch.lnk");
        Func<bool> hasShortcut = () => File.Exists(shortcut) ||
            File.Exists(Path.Combine(programs, @"MultiDiskSearch\MultiDiskSearch.lnk")) ||
            File.Exists(Path.Combine(programs, @"Multi Disk Search\Multi Disk Search.lnk"));
        bool hadShortcut = hasShortcut();
        bool startMenu = !existing || hadShortcut;
        bool hadMcp = existing && (File.Exists(Path.Combine(installed, "MultiDiskSearchCLI.exe")) ||
                                   File.Exists(Path.Combine(installed, "mcp-install.id")));
        bool mcp = hadMcp;
        var uninstall = (Button)window.FindName("Uninstall");
        var choices = (StackPanel)window.FindName("RemovalChoices");
        var eraseSettings = (CheckBox)window.FindName("DeleteSettings");
        var eraseIndex = (CheckBox)window.FindName("DeleteIndex");
        var summary = (TextBlock)window.FindName("CleanupSummary");
        eraseSettings.Click += (sender, e) => UpdateSummary(eraseSettings, eraseIndex, summary);
        eraseIndex.Click += (sender, e) => UpdateSummary(eraseSettings, eraseIndex, summary);
        var profile = Path.GetDirectoryName(preference);
        bool removing = false;
        string index = null;
        string title = !existing ? "Install MultiDiskSearch" : repair ? "Maintain MultiDiskSearch" : "Update MultiDiskSearch";
        string description = existing
            ? (previous.Length > 0 ? "Version " + previous + " installed. " : "") + "Your saved locations and indexes will be kept."
            : "Choose an installation folder and review the optional features.";
        heading.Text = title;
        message.Text = description;
        Action refresh = () => {
            uninstall.Visibility = existing ? Visibility.Visible : Visibility.Collapsed;
            bool changed = standalone != originalStandalone || mcp != hadMcp || startMenu != hadShortcut;
            primary.Content = !existing ? "_Install" : !repair ? "_Update" : changed ? "_Apply changes" : "_Repair";
            string modeText = standalone ? "On" : "Off";
            if (existing && standalone != originalStandalone) modeText = standalone ? "Enable" : "Disable";
            string mcpText = hadMcp ? (mcp ? "Installed" : "Remove") : (mcp ? "Install" : "Not installed");
            ((TextBlock)window.FindName("StandaloneSummary")).Text = modeText;
            ((TextBlock)window.FindName("McpSummary")).Text = mcpText;
            System.Windows.Automation.AutomationProperties.SetName(standaloneButton, "Standalone mode, " + modeText + ", options");
            System.Windows.Automation.AutomationProperties.SetName(mcpButton, "MCP server, " + mcpText + ", options");
        };
        var home = (StackPanel)window.FindName("HomePage");
        var standalonePage = (Grid)window.FindName("StandalonePage");
        var mcpPage = (Grid)window.FindName("McpPage");
        var standaloneOption = (CheckBox)window.FindName("Standalone");
        var shortcutOption = (CheckBox)window.FindName("StartMenu");
        var mcpOption = (CheckBox)window.FindName("Mcp");
        if (hadMcp) mcpOption.Content = "Keep _MCP server (switch off to remove)";
        Grid currentPage = null;
        Action<Grid> openPage = page => {
            currentPage = page;
            uninstall.Visibility = Visibility.Collapsed;
            standaloneOption.IsChecked = standalone;
            shortcutOption.IsChecked = startMenu;
            mcpOption.IsChecked = mcp;
            home.Visibility = Visibility.Collapsed;
            page.Visibility = Visibility.Visible;
            primary.Content = "_Done";
            primary.Focus();
        };
        Action<bool> returnHome = accept => {
            bool editingStandalone = currentPage == standalonePage;
            if (accept && editingStandalone)
            {
                standalone = standaloneOption.IsChecked == true;
                startMenu = shortcutOption.IsChecked == true;
            }
            else if (accept) mcp = mcpOption.IsChecked == true;
            currentPage.Visibility = Visibility.Collapsed;
            currentPage = null;
            home.Visibility = Visibility.Visible;
            refresh();
            (editingStandalone ? standaloneButton : mcpButton).Focus();
        };
        standaloneButton.Click += (sender, e) => openPage(standalonePage);
        mcpButton.Click += (sender, e) => openPage(mcpPage);
        refresh();
        bool busy = false;
        bool finished = false;
        bool reloadRequested = false;
        string interruptedDestination = null;
        if (initialCode != 0)
            window.ContentRendered += (sender, e) => {
                if (initialCode == 0) return;
                int code = initialCode;
                initialCode = 0;
                if (ShowProblem(window, installed, new SetupStopped(code), reload: true))
                {
                    reloadRequested = true;
                    window.Close();
                }
            };
        Action openRemoval = () => {
            removing = true;
            index = PrepareRemoval(window, profile);
            location.Visibility = uninstall.Visibility = notice.Visibility = Visibility.Collapsed;
            ((StackPanel)window.FindName("Activity")).Visibility = Visibility.Collapsed;
            choices.Visibility = Visibility.Visible;
            heading.Text = "Uninstall MultiDiskSearch";
            message.Text = "Remove the app, Resolve integration and shortcuts for all users.\n" + installed;
            primary.Content = "_Uninstall";
            primary.IsDefault = false;
            cancel.Content = Removing ? "_Cancel" : "_Back";
            cancel.IsDefault = true;
            cancel.Focus();
        };
        uninstall.Click += (sender, e) => openRemoval();
        if (Removing)
        {
            window.Title = "Uninstall MultiDiskSearch";
            openRemoval();
        }
        window.Closing += (sender, e) => { e.Cancel = busy; };
        Action cancelOrBack = () => {
            if (busy) return;
            if (removing && !Removing && !finished)
            {
                removing = false;
                choices.Visibility = notice.Visibility = Visibility.Collapsed;
                ((StackPanel)window.FindName("Activity")).Visibility = Visibility.Collapsed;
                location.Visibility = Visibility.Visible;
                heading.Text = title;
                message.Text = description;
                cancel.Content = "_Cancel";
                cancel.IsDefault = false;
                primary.IsDefault = true;
                refresh();
                uninstall.Focus();
            }
            else if (currentPage != null) returnHome(false);
            else window.Close();
        };
        cancel.Click += (sender, e) => cancelOrBack();
        window.PreviewKeyDown += (sender, e) => {
            if (e.Key != System.Windows.Input.Key.Escape) return;
            e.Handled = true;
            cancelOrBack();
        };
        browse.Click += (sender, e) => {
            using (var picker = new Forms.FolderBrowserDialog {
                Description = "Choose the parent folder for MultiDiskSearch",
                SelectedPath = Path.GetDirectoryName(folder.Text)
            })
            {
                if (picker.ShowDialog() == Forms.DialogResult.OK)
                    folder.Text = Path.Combine(picker.SelectedPath, "MultiDiskSearch");
            }
        };
        primary.Click += async (sender, e) => {
            if (currentPage != null) { returnHome(true); return; }
            if (finished) { window.Close(); return; }
            if (busy) return;
            notice.Visibility = Visibility.Collapsed;
            if (!CheckRunningApps(window)) return;
            string destination = folder.Text;
            if (removing)
            {
                busy = true;
                try { finished = await RunRemoval(window, activity, installed, previous, profile, index,
                                                  () => reloadRequested = true); }
                finally { busy = false; if (reloadRequested) window.Close(); }
                return;
            }
            bool stale;
            try
            {
                stale = existing && (hasShortcut() != hadShortcut || ReadValue(Path.Combine(destination, "VERSION.txt")) != previous ||
                             ReadValue(Path.Combine(destination, "standalone-default.txt")) != marker ||
                             ReadValue(preference) != user ||
                             (File.Exists(Path.Combine(destination, "MultiDiskSearchCLI.exe")) ||
                              File.Exists(Path.Combine(destination, "mcp-install.id"))) != hadMcp);
            }
            catch (IOException) { stale = true; }
            catch (UnauthorizedAccessException) { stale = true; }
            if (stale)
            {
                if (ShowProblem(window, destination,
                    new IOException("The installation or your settings changed. Refresh setup to review the current options."),
                    reload: true))
                {
                    reloadRequested = true;
                    window.Close();
                }
                return;
            }
            if (!existing && destination != interruptedDestination && !EmptyDestination(destination))
            {
                ShowProblem(window, destination,
                    new IOException("Setup requires an empty, accessible folder for a clean install. Return to setup and choose another folder."));
                return;
            }
            // A user override must not silently change the default for other accounts.
            string mode = (hasOverride ? machineDefault : standalone) ? "1" : "0";
            bool includeMcp = mcp;
            bool includeShortcut = startMenu;
            busy = true;
            uninstall.Visibility = Visibility.Collapsed;
            heading.Text = existing ? "Updating MultiDiskSearch" : "Installing MultiDiskSearch";
            message.Text = destination;
            var report = ProgressReporter(window, includeMcp, hadMcp, includeShortcut);
            string activityArgument = activity.Start();
            report(-1);
            footer.Visibility = Visibility.Collapsed;
            progress.Visibility = Visibility.Visible;
            location.Visibility = primary.Visibility = cancel.Visibility = Visibility.Collapsed;
            try
            {
                int code = await Task.Run(() => Install("/S /STANDALONE=" + mode + " /MCP=" + (includeMcp ? "1" : "0") +
                                                       " /STARTMENU=" + (includeShortcut ? "1" : "0") + activityArgument + " /D=" + destination, report));
                if (code != 0) throw new SetupStopped(code);
                report(6);
                if (File.Exists(shortcut) != includeShortcut || hasShortcut() != includeShortcut)
                    throw new IOException("Setup could not verify the Start menu shortcut. Reopen setup to retry.");
                if (!File.Exists(Path.Combine(destination, "MultiDiskSearch.exe")) ||
                    File.ReadAllText(Path.Combine(destination, "VERSION.txt")).Trim() != version)
                    throw new IOException("Setup could not verify the installed version. Check the installation folder.");
                foreach (string part in new[] { "MultiDiskSearchCLI.exe", @"_internal\McpPanel.qml", "MCP_GUIDE.txt", "mcp-install.id" })
                    if (File.Exists(Path.Combine(destination, part)) != includeMcp)
                        throw new IOException("Could not verify the MCP component. Close any connected agents and retry setup.");
                string installedMarker = File.ReadAllText(Path.Combine(destination, "standalone-default.txt")).Trim();
                if (!installedMarker.StartsWith(mode))
                    throw new IOException("Setup could not verify the standalone default.");
                if (hasOverride && standalone != originalStandalone && ReadValue(preference) == user)
                    File.Delete(preference); // Revert only this user's override to the selected machine default.
                ShowResults(window, !existing ? "Installation complete" : repair ? "Setup complete" : "Update complete",
                            destination, StandaloneEnabled(installedMarker, ReadValue(preference)), includeMcp);
                finished = true;
            }
            catch (Exception error)
            {
                heading.Text = title;
                message.Text = description;
                location.Visibility = cancel.Visibility = Visibility.Visible;
                refresh();
                if (!existing && !String.IsNullOrEmpty(activity.RecentOperations())) interruptedDestination = destination;
                reloadRequested = ShowProblem(window, destination, error, activity, reload: existing);
            }
            finally
            {
                busy = false;
                footer.Visibility = Visibility.Visible;
                progress.Visibility = Visibility.Collapsed;
                primary.Visibility = Visibility.Visible;
                primary.Focus();
                if (reloadRequested) window.Close();
            }
        };
        window.ShowDialog();
        return reloadRequested ? ReloadSetup : finished ? 0 : 1;
    }
}
