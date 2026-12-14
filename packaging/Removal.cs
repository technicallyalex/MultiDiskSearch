using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Threading;
using System.Management;
using System.Text.RegularExpressions;
using System.Windows.Media;

internal static partial class Setup
{
#if REMOVE
    private static readonly bool Removing = true;
#else
    private static readonly bool Removing = false;
#endif
    // Only package IDs are accepted from the elevated engine. These messages
    // are display-only and never influence cleanup, progress or exit status.
    private sealed class FileActivity
    {
        readonly Window window;
        readonly TextBox log;
        readonly TextBlock count;
        readonly string[] paths;
        readonly Stack<string> pending = new Stack<string>();
        readonly DispatcherTimer refresh;
        int total;
        public string FailedPath { get; private set; }
        public FileActivity(Window owner)
        {
            window = owner;
            log = (TextBox)owner.FindName("ActivityLog");
            log.IsUndoEnabled = false;
            refresh = new DispatcherTimer(DispatcherPriority.Normal, owner.Dispatcher) {
                Interval = TimeSpan.FromMilliseconds(40)
            };
            refresh.Tick += (sender, e) => Flush();
            owner.Closed += (sender, e) => refresh.Stop();
            count = (TextBlock)owner.FindName("ActivityCount");
            using (var reader = new StreamReader(App.GetManifestResourceStream("activity")))
                paths = reader.ReadToEnd().Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries);
            var toggle = (Button)owner.FindName("ToggleActivity");
            toggle.Click += (sender, e) => {
                bool open = log.Visibility != Visibility.Visible;
                log.Visibility = open ? Visibility.Visible : Visibility.Collapsed;
                toggle.Content = open ? "Hide _file activity" : "Show _file activity";
                if (open) log.ScrollToHome();
            };
            owner.SourceInitialized += (sender, e) =>
                ((HwndSource)PresentationSource.FromVisual(owner)).AddHook(Receive);
        }

        public string Start()
        {
            refresh.Stop();
            pending.Clear();
            log.Clear();
            total = 0;
            FailedPath = null;
            count.Text = "Waiting for files…";
            ((StackPanel)window.FindName("Activity")).Visibility = Visibility.Visible;
            return " /ACTIVITY=" + new WindowInteropHelper(window).Handle.ToInt64();
        }

        IntPtr Receive(IntPtr hwnd, int msg, IntPtr id, IntPtr op, ref bool handled)
        {
            long i = id.ToInt64();
            long operation = op.ToInt64();
            if (msg == 0x8521 && i >= 0 && i < paths.Length && operation >= 1 && operation <= 5)
            {
                handled = true;
                if (operation >= 4) FailedPath = paths[i];
                else
                {
                    FailedPath = null;
                    Append((operation == 1 ? "Copied   " : operation == 2 ? "Removed  " : "Wrote    ") + paths[i]);
                }
            }
            return IntPtr.Zero;
        }

        public string RecentOperations()
        {
            Flush();
            string[] lines = log.Text.Split(new[] { Environment.NewLine }, 9, StringSplitOptions.None);
            return String.Join(Environment.NewLine, lines, 0, Math.Min(8, lines.Length));
        }

        public void Append(string line)
        {
            if (total >= paths.Length + 100) return;
            total++;
            pending.Push(DateTime.Now.ToString("HH:mm:ss") + "  " + line);
            if (!refresh.IsEnabled) refresh.Start();
        }

        void Flush()
        {
            refresh.Stop();
            if (pending.Count == 0) return;
            double offset = log.VerticalOffset, height = log.ExtentHeight;
            int start = log.SelectionStart, length = log.SelectionLength;
            string prefix = String.Join(Environment.NewLine, pending);
            if (log.Text.Length != 0) prefix += Environment.NewLine;
            log.Text = prefix + log.Text;
            pending.Clear();
            count.Text = total + (total == 1 ? " file operation" : " file operations");
            if (length > 0) log.Select(start + prefix.Length, length);
            // Follow new entries at the top. Keep older rows anchored while reading.
            if (!log.IsVisible || offset <= 0) log.ScrollToHome();
            else {
                log.UpdateLayout();
                log.ScrollToVerticalOffset(offset + log.ExtentHeight - height);
            }
        }
    }

    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int sqlite3_open_v2(byte[] path, out IntPtr db, int flags, IntPtr vfs);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl, CharSet = CharSet.Ansi)]
    static extern int sqlite3_exec(IntPtr db, string sql, IntPtr callback, IntPtr arg, IntPtr error);
    [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int sqlite3_close(IntPtr db);

    static bool IsCatalog(string file)
    {
        if (!File.Exists(file) || (File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0) return false;
        IntPtr db = IntPtr.Zero;
        try
        {
            if (sqlite3_open_v2(Encoding.UTF8.GetBytes(file + "\0"), out db, 1, IntPtr.Zero) != 0) return false;
            return sqlite3_exec(db, "SELECT root,generation,refreshed,identity,count,error FROM roots LIMIT 0;" +
                "SELECT root,generation,path,name,size,mtime FROM files INDEXED BY file_names LIMIT 0;",
                IntPtr.Zero, IntPtr.Zero, IntPtr.Zero) == 0;
        }
        finally { if (db != IntPtr.Zero) sqlite3_close(db); }
    }

    static string CatalogPath(string profile)
    {
        string folder = Path.Combine(profile, "Index");
        string json = ReadValue(Path.Combine(profile, "settings.json"));
        if (json.Length != 0)
        {
            var config = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(json);
            object value;
            if (config.TryGetValue("index_folder", out value) && !String.IsNullOrWhiteSpace(value as string))
                folder = (string)value;
        }
        if (!System.Text.RegularExpressions.Regex.IsMatch(folder, @"^[a-zA-Z]:[\\/]"))
            throw new IOException("Not a local index folder.");
        return Path.Combine(Path.GetFullPath(folder), "files.sqlite3");
    }

    static void RemoveData(string profile, string index, bool settings, bool catalog, Action<string> log)
    {
        // No recursive deletion or wildcard matching, even in the private profile.
        if (catalog)
        {
            if (!String.Equals(CatalogPath(profile), index, StringComparison.OrdinalIgnoreCase) || !IsCatalog(index))
                throw new IOException("The index changed or could not be verified.");
            foreach (var suffix in new[] { "", "-wal", "-shm", "-journal" })
                RemoveFile(index + suffix, log);
        }
        if (settings)
            foreach (var name in new[] { "standalone.txt", "qt.log", "settings.json", "project-covers.sqlite3",
                                         "project-covers.sqlite3-journal" })
                RemoveFile(Path.Combine(profile, name), log);
    }

    static void RemoveFile(string path, Action<string> log)
    {
        if (!File.Exists(path)) return;
        if ((File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0)
            throw new IOException("Skipped a linked file.");
        File.Delete(path);
        log("Removed  " + path);
    }

    static readonly string[] ProcessNames = { "MultiDiskSearch", "MultiDiskSearchCLI" };

    static bool InUse()
    {
        foreach (string name in ProcessNames)
        {
            var found = Process.GetProcessesByName(name);
            foreach (var p in found) p.Dispose();
            if (found.Length != 0) return true;
        }
        return false;
    }

    static ImageSource ProcessIcon(string path)
    {
        try
        {
            using (var icon = System.Drawing.Icon.ExtractAssociatedIcon(path))
            {
                var image = Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty,
                    System.Windows.Media.Imaging.BitmapSizeOptions.FromEmptyOptions());
                image.Freeze();
                return image;
            }
        }
        catch (Exception) { return null; }
    }

    sealed class RunningApp
    {
        public int Id, Parent;
        public long Started;
        public bool Console;
        public string Pid { get { return "PID " + Id; } }
        public string Label { get; set; }
        public string Launcher { get; set; }
        public string Instruction { get; set; }
        public string Path { get; set; }
        public ImageSource Icon { get; set; }
        public bool CanClose { get { return Started != 0; } }
        public string CloseLabel { get { return "Close " + Label + " " + Pid; } }
    }

    static List<RunningApp> RunningApps()
    {
        var rows = new List<RunningApp>();
        foreach (string name in ProcessNames)
        foreach (var p in Process.GetProcessesByName(name))
        using (p)
        {
            string path = null, launcher = "";
            long started = 0;
            int parentId = 0;
            try { path = p.MainModule.FileName; started = p.StartTime.ToUniversalTime().Ticks; }
            catch (Win32Exception) { }
            catch (InvalidOperationException) { continue; }
            string label = "MultiDiskSearch";
            string instruction = "Close requests a normal shutdown. Active searches may stop.";
            if (name == "MultiDiskSearchCLI")
            {
                label = "MultiDiskSearch CLI";
                instruction = "Wait for the command to finish. If this is an MCP server, disconnect MultiDiskSearch in your agent.";
                // Read only this CLI's arguments. Never display or log command lines.
                try
                {
                    using (var info = new ManagementObject("Win32_Process.Handle='" + p.Id + "'"))
                    {
                        info.Get();
                        parentId = Convert.ToInt32(info["ParentProcessId"]);
                        string args = info["CommandLine"] as string;
                        if (!String.IsNullOrEmpty(args))
                        {
                            if (Regex.IsMatch(args, "^\\s*(?:\"[^\"]+\"|\\S+)\\s+(?:--allow-apply\\s+)?\"?mcp\"?(?:\\s|$)"))
                            {
                                label = "MultiDiskSearch MCP server";
                                instruction = "Disconnect in your agent to prevent automatic restarts.";
                                using (var parent = Process.GetProcessById(parentId))
                                    if (parent.StartTime <= p.StartTime)
                                        launcher = "Launched by " + parent.ProcessName + ".exe  ·  PID " + parent.Id;
                            }
                            else instruction = "Wait for this command to finish before continuing.";
                        }
                    }
                }
                catch (Exception) { /* WMI or parent process details may be unavailable. */ }
            }
            try { if (p.HasExited) continue; }
            catch (Win32Exception) { /* Keep inaccessible processes visible. */ }
            rows.Add(new RunningApp {
                Id = p.Id, Started = started, Parent = parentId, Console = name == "MultiDiskSearchCLI",
                Label = label, Launcher = launcher, Instruction = started == 0 ? "Close this app from the account that started it." : instruction,
                Path = path ?? name + ".exe  ·  Path unavailable",
                Icon = (path == null ? null : ProcessIcon(path)) ?? ProcessIcon(App.Location)
            });
        }
        // The one-file CLI launcher waits for its worker and cleans up on exit.
        var launchers = new HashSet<int>();
        foreach (var worker in rows)
        {
            var wrapper = rows.Find(r => r.Id == worker.Parent && r.Console && r.Started > 0 &&
                r.Started <= worker.Started && String.Equals(r.Path, worker.Path, StringComparison.OrdinalIgnoreCase));
            if (wrapper == null) continue;
            worker.Launcher = wrapper.Launcher;
            launchers.Add(wrapper.Id);
        }
        rows.RemoveAll(r => launchers.Contains(r.Id));
        return rows;
    }

    static string ProcessSnapshot()
    {
        var keys = new List<string>();
        foreach (string name in ProcessNames)
        foreach (var p in Process.GetProcessesByName(name))
        using (p)
        {
            try { keys.Add(p.Id + "/" + p.StartTime.ToUniversalTime().Ticks); }
            catch (InvalidOperationException) { }
            catch (Win32Exception) { keys.Add(p.Id.ToString()); }
        }
        keys.Sort();
        return String.Join(",", keys);
    }

    static async void CloseApp(object sender, RoutedEventArgs e)
    {
        var button = e.OriginalSource as Button;
        if (button == null || !(button.DataContext is RunningApp)) return;
        var row = (RunningApp)button.DataContext;
        var container = (ContentPresenter)button.TemplatedParent;
        var template = container.ContentTemplate;
        var close = (Button)template.FindName("CloseApp", container);
        var cancel = (Button)template.FindName("CancelEnd", container);
        var hint = (TextBlock)template.FindName("ActionHint", container);
        bool confirmed = cancel.Visibility == Visibility.Visible;
        if (row.Console && !confirmed)
        {
            hint.Text = "Ending this process immediately can interrupt a relink. Wait for active work to finish first.";
            close.Content = "End now";
            System.Windows.Automation.AutomationProperties.SetName(close, "End now " + row.Pid);
            cancel.Visibility = Visibility.Visible;
            cancel.Focus();
            close.IsEnabled = false;
            await Task.Delay(650); // A double click must not confirm an immediate stop.
            close.IsEnabled = true;
            return;
        }
        cancel.Visibility = Visibility.Collapsed;
        close.Content = "Close";
        System.Windows.Automation.AutomationProperties.SetName(close, row.CloseLabel);
        hint.Text = row.Instruction;
        if (button != close || !row.CanClose) return;
        try
        {
            using (var p = Process.GetProcessById(row.Id))
            {
                // Hold the process handle and verify identity even if Windows reused the PID.
                var handle = p.Handle;
                if (p.StartTime.ToUniversalTime().Ticks != row.Started ||
                    !String.Equals(p.MainModule.FileName, row.Path, StringComparison.OrdinalIgnoreCase)) return;
                if (row.Console) p.Kill();
                else if (!p.CloseMainWindow())
                {
                    hint.Text = "Close any open dialogs in MultiDiskSearch, then close its window.";
                    return;
                }
                hint.Text = row.Console ? "Stopping…" : "Close requested. If the app is busy, try again when it stops.";
            }
        }
        catch (ArgumentException) { /* Already exited. */ }
        catch (InvalidOperationException) { /* Already exited. */ }
        catch (Win32Exception) { hint.Text = "Windows denied access. Close this app manually."; }
    }

    static bool CheckRunningApps(Window owner)
    {
        if (!InUse()) return true;
        var view = (Viewbox)((DataTemplate)owner.Resources["BlockerDialog"]).LoadContent();
        Fit(view);
        var popup = new Window {
            Owner = owner, Title = owner.Title, Background = owner.Background, Foreground = owner.Foreground,
            FontFamily = owner.FontFamily, FontSize = owner.FontSize, ShowInTaskbar = false,
            WindowStartupLocation = WindowStartupLocation.CenterOwner, ResizeMode = ResizeMode.NoResize,
            SizeToContent = SizeToContent.WidthAndHeight, Content = view
        };
        popup.Resources.MergedDictionaries.Add(owner.Resources);
        popup.SizeChanged += (s, e) => {
            if (popup.IsLoaded && e.HeightChanged)
                popup.Top = Math.Max(SystemParameters.WorkArea.Top, owner.Top + (owner.ActualHeight - popup.ActualHeight) / 2);
        };
        var list = (ItemsControl)view.FindName("Processes");
        list.AddHandler(Button.ClickEvent, new RoutedEventHandler(CloseApp));
        var status = (TextBlock)view.FindName("Status");
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(750) };
        string previous = null;
        status.Text = "Checking running apps…";
        Func<Task> check = async () => {
            timer.Stop();
            try
            {
                var snapshot = await Task.Run(() => ProcessSnapshot());
                if (!popup.IsVisible) return;
                if (snapshot == "" && previous == "" && !InUse()) { popup.DialogResult = true; return; }
                if (snapshot == previous) return;
                var rows = await Task.Run(() => RunningApps());
                if (!popup.IsVisible) return;
                previous = snapshot;
                list.ItemsSource = rows;
                status.Text = rows.Count == 0 ? "Waiting for shutdown…" :
                    rows.Count + (rows.Count == 1 ? " app running" : " apps running");
            }
            catch (Exception) { previous = null; status.Text = "Couldn’t check apps. Retrying…"; }
            finally { if (popup.IsVisible) timer.Start(); }
        };
        timer.Tick += async (s,e) => await check();
        popup.Loaded += async (s,e) => await check();
        popup.Closed += (s,e) => timer.Stop();
        return popup.ShowDialog() == true;
    }

    static string RemovalArguments(string directory, string version, string activity = "")
    {
        Version installed;
        if (!Version.TryParse(version, out installed) || BlocksInstalledVersion(installed, App.GetName().Version) ||
            !String.Equals(InstallDirectory(), directory, StringComparison.OrdinalIgnoreCase) ||
            ReadValue(Path.Combine(directory, "VERSION.txt")) != version)
            throw new IOException("The installation changed. Reopen setup to review it before uninstalling.");
        return "/S /EXPECTED=" + version + activity + " /D=" + directory;
    }

    static string PrepareRemoval(Window window, string profile)
    {
        var settings = (CheckBox)window.FindName("DeleteSettings");
        var catalog = (CheckBox)window.FindName("DeleteIndex");
        settings.IsChecked = catalog.IsChecked = false;
        var summary = (TextBlock)window.FindName("CleanupSummary");
        ((TextBlock)window.FindName("SettingsPath")).Text = profile;
        string index = null;
        bool available = false;
        try { index = CatalogPath(profile); available = IsCatalog(index); }
        catch (Exception) { available = false; }
        catalog.IsEnabled = available;
        ((TextBlock)window.FindName("IndexPath")).Text = available ? index :
            "No verified index available. Existing files will be kept.";
        UpdateSummary(settings, catalog, summary);
        return index;
    }

    static void UpdateSummary(CheckBox settings, CheckBox catalog, TextBlock summary)
    {
        summary.Text = (settings.IsChecked == true ? "Delete settings" : "Keep settings") +
            (catalog.IsChecked == true ? "  ·  Delete index\nAnyone sharing this index will need to rebuild it." : "  ·  Keep index");
    }

    static async Task<bool> RunRemoval(Window window, FileActivity activity, string directory,
                                       string version, string profile, string index, Action requestReload)
    {
        var heading = (TextBlock)window.FindName("Heading");
        var message = (TextBlock)window.FindName("Message");
        var notice = (TextBlock)window.FindName("Notice");
        var progress = (StackPanel)window.FindName("Progress");
        var choices = (StackPanel)window.FindName("RemovalChoices");
        var settings = (CheckBox)window.FindName("DeleteSettings");
        var catalog = (CheckBox)window.FindName("DeleteIndex");
        var primary = (Button)window.FindName("Primary");
        var cancel = (Button)window.FindName("Cancel");
        var footer = (DockPanel)window.FindName("Footer");
        string initialMessage = message.Text;
        bool finished = false;
        bool erase = settings.IsChecked == true, clear = catalog.IsChecked == true;
        try
        {
            var report = ProgressReporter(window, false, false, false, true);
            string args = RemovalArguments(directory, version, activity.Start());
            choices.Visibility = footer.Visibility = Visibility.Collapsed;
            heading.Text = "Removing MultiDiskSearch";
            message.Text = directory;
            progress.Visibility = Visibility.Visible;
            report(-1);
            int code = await Task.Run(() => Install(args, report, true));
            if (code != 0) throw new SetupStopped(code);
            if (File.Exists(Path.Combine(directory, "MultiDiskSearch.exe")))
                throw new IOException("Removal could not be verified. Your account data was kept.");
            finished = true;
            report(6);
            primary.Content = "_Finish";
            cancel.Visibility = Visibility.Collapsed;
            cancel.IsDefault = false;
            primary.IsDefault = true;
            heading.Text = "MultiDiskSearch removed";
            message.Text = "The app and Resolve workflow integration have been removed.";
            RemoveData(profile, index, erase, clear, activity.Append);
            message.Text += "\n" + (erase ? "Settings deleted." : "Settings kept.") +
                (clear ? " Index deleted." : " Index kept.") + (!clear && catalog.IsEnabled ? "\n" + index : "");
        }
        catch (Exception error)
        {
            if (!finished)
            {
                heading.Text = "Uninstall MultiDiskSearch";
                message.Text = initialMessage;
                choices.Visibility = Visibility.Visible;
            }
            if (finished)
                error = new IOException("Some account data could not be removed. " + error.Message, error);
            if (ShowProblem(window, directory, error, activity, removing: true, reload: !finished))
                requestReload();
        }
        finally
        {
            progress.Visibility = Visibility.Collapsed;
            footer.Visibility = Visibility.Visible;
            if (finished) primary.Focus(); else cancel.Focus();
        }
        return finished;
    }
}
