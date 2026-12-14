// Transactions run only against the isolated setup build. Activity tests use synthetic events.
using System;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;

class InstallerQA
{
    static Window w;
    static FrameworkElement Get(string name) { return (FrameworkElement)w.FindName(name); }
    static string Text(string name) { return ((TextBlock)Get(name)).Text; }
    static void Require(bool ok, string reason) { if (!ok) throw new Exception(reason); }
    static void Click(string name)
    {
        Require(Get(name).IsVisible && Get(name).IsEnabled, name+" not available");
        var box=Get(name) as CheckBox;
        if (box!=null) box.IsChecked=!box.IsChecked;
        Get(name).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        w.UpdateLayout();
    }
    static void Shot(string name)
    {
        w.UpdateLayout();
        var view=Get("Fit");
        var image=new RenderTargetBitmap((int)view.ActualWidth,(int)view.ActualHeight,96,96,PixelFormats.Pbgra32);
        image.Render(view);
        var png=new PngBitmapEncoder();
        png.Frames.Add(BitmapFrame.Create(image));
        using(var file=File.Create(Path.Combine("build","qa-"+name+".png"))) png.Save(file);
    }
    static void RenderBatch()
    {
        var frame = new DispatcherFrame();
        var timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(160) };
        timer.Tick += (s,e) => { timer.Stop(); frame.Continue = false; };
        timer.Start();
        Dispatcher.PushFrame(frame);
        w.UpdateLayout();
    }
    static void TestActivity(Type setup)
    {
        var flags = BindingFlags.NonPublic | BindingFlags.Static;
        bool removal = (bool)setup.GetField("Removing",flags).GetValue(null);
        w = (Window)setup.GetMethod("CreateWindow",flags).Invoke(null,null);
        var type = setup.GetNestedType("FileActivity",BindingFlags.NonPublic);
        var activity = Activator.CreateInstance(type,w);
        w.WindowStartupLocation = WindowStartupLocation.Manual;
        w.Left = -3000;
        w.ShowInTaskbar = false;
        w.Show();
        Get("Footer").Visibility = Get("Location").Visibility = Visibility.Collapsed;
        Get("Progress").Visibility = Visibility.Visible;
        ((TextBlock)Get("Heading")).Text = removal ? "Removing MultiDiskSearch" : "Installing MultiDiskSearch";
        ((TextBlock)Get("Version")).Text = "Version "+setup.Assembly.GetName().Version.ToString(3);
        ((TextBlock)Get("Message")).Text = @"C:\Program Files\MultiDiskSearch";
        var report = (Action<int>)setup.GetMethod("ProgressReporter",flags).Invoke(null,new object[]{w,true,true,true,removal});
        report(removal ? 3 : 2);
        type.GetMethod("Start").Invoke(activity,null);
        w.UpdateLayout();
        Click("ToggleActivity");
        var log = (TextBox)Get("ActivityLog");
        var paths = (string[])type.GetField("paths",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(activity);
        var receive = type.GetMethod("Receive",BindingFlags.NonPublic|BindingFlags.Instance);
        Action<int> emit = i => receive.Invoke(activity,new object[]{IntPtr.Zero,0x8521,new IntPtr(i),new IntPtr(removal?2:1),false});
        for(int i=0;i<60;i++) emit(i);
        RenderBatch();
        for(int i=60;i<90;i++) emit(i);
        RenderBatch();
        Require(log.VerticalOffset==0 && log.Text.Split('\n')[0].TrimEnd().EndsWith(paths[89]),
                "Follow newest offset="+log.VerticalOffset+" first="+log.Text.Split('\n')[0]+" expected="+paths[89]);
        Shot(removal ? "activity-remove" : "activity-install");
        log.ScrollToVerticalOffset(200);
        RenderBatch();
        string anchor = log.GetLineText(log.GetFirstVisibleLineIndex());
        Require(log.VerticalOffset>0 && anchor.Length>0,"History scroll");
        for(int i=90;i<120;i++) emit(i);
        RenderBatch();
        Require(log.GetLineText(log.GetFirstVisibleLineIndex())==anchor,"History jumped");
        Click("ToggleActivity");
        for(int i=120;i<paths.Length;i++) emit(i);
        RenderBatch();
        Click("ToggleActivity");
        RenderBatch();
        string[] rows=log.Text.Split('\n');
        Require(log.VerticalOffset==0 && rows.Length==paths.Length,"Reopen and count");
        for(int i=0;i<rows.Length;i++)
            Require(rows[i].TrimEnd().EndsWith(paths[paths.Length-1-i]),"Order at "+i);
        Console.WriteLine("Newest first, history, reopen and "+rows.Length+" events passed");
        w.Close();
    }
    static void TestBlockers(Type setup)
    {
        var flags = BindingFlags.NonPublic | BindingFlags.Static;
        var check = setup.GetMethod("CheckRunningApps", flags);
        var processNames = (string[])setup.GetField("ProcessNames", flags).GetValue(null);
        Require(!(bool)setup.GetMethod("InUse", flags).Invoke(null,null), "Close actual MultiDiskSearch processes before fixture test");
        w = (Window)setup.GetMethod("CreateWindow",flags).Invoke(null,null);
        w.WindowStartupLocation = WindowStartupLocation.Manual;
        w.Left = -3000;
        w.ShowInTaskbar = false;
        w.Show();
        Require((bool)check.Invoke(null,new object[]{w}),"Idle setup blocked");
        var folder = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        Func<string,string,System.Diagnostics.Process> start = (name,args) => {
            var file = Path.Combine(folder,name+".exe");
            File.Copy(Assembly.GetExecutingAssembly().Location,file,true);
            return System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(file,args){
                UseShellExecute=false, CreateNoWindow=true, RedirectStandardInput=true
            });
        };
        using(var job=start(processNames[1],"fixture"))
        {
            try {
                var row=((System.Collections.IEnumerable)setup.GetMethod("RunningApps",flags).Invoke(null,null)).Cast<object>().Single();
                Require((string)row.GetType().GetProperty("Label").GetValue(row,null)=="MultiDiskSearch CLI","Ordinary command mistaken for MCP");
            }
            finally { job.StandardInput.Close(); job.WaitForExit(2000); }
        }
        using(var gui=start(processNames[0],"window"))
        using(var cli=start(processNames[1],"mcp"))
        try {
            int step=0;
            var timer=new DispatcherTimer {Interval=TimeSpan.FromMilliseconds(250)};
            Exception failure=null;
            var watch=System.Diagnostics.Stopwatch.StartNew();
            timer.Tick+=(s,e)=>{
                var dialog=w.OwnedWindows.Cast<Window>().FirstOrDefault();
                if(dialog==null) return;
                try {
                    var view=(Viewbox)dialog.Content;
                    var list=(ItemsControl)view.FindName("Processes");
                    Require(watch.Elapsed.TotalSeconds<24,"Check timed out at step "+step);
                    if(list.Items.Count==0 || step==5) return;
                    dialog.UpdateLayout();
                    if(step==2 && list.Items.Count==2) return;
                    Require(list.Items.Count==(step>=2?1:2),"Unexpected process count "+list.Items.Count);
                    Func<object,string,string> read=(row,key)=>Convert.ToString(row.GetType().GetProperty(key).GetValue(row,null));
                    var server=list.Items.Cast<object>().Single(row=>read(row,"Pid")=="PID "+cli.Id);
                    Require(read(server,"Label").Contains("MCP server") && read(server,"Launcher").Contains("InstallerQA"),"MCP identity");
                    Require(read(server,"Path")==cli.MainModule.FileName && read(server,"Icon").Length>0,"Missing path or icon");
                    if(step==0){
                        var image=new RenderTargetBitmap((int)view.ActualWidth,(int)view.ActualHeight,96,96,PixelFormats.Pbgra32);
                        image.Render(view);
                        var png=new PngBitmapEncoder();
                        png.Frames.Add(BitmapFrame.Create(image));
                        using(var file=File.Create("build/qa-blockers.png")) png.Save(file);
                        step++;
                        dialog.Close();
                        return;
                    }
                    var target=step==1 ? list.Items.Cast<object>().Single(row=>read(row,"Pid")=="PID "+gui.Id) : server;
                    var presenter=(ContentPresenter)list.ItemContainerGenerator.ContainerFromItem(target);
                    var close=(Button)list.ItemTemplate.FindName("CloseApp",presenter);
                    var cancel=(Button)list.ItemTemplate.FindName("CancelEnd",presenter);
                    if(!close.IsEnabled) return;
                    if(step==1 && gui.MainWindowHandle==IntPtr.Zero) { gui.Refresh(); return; }
                    if(step>=2) Require(gui.HasExited && !cli.HasExited,"Wrong app closed");
                    if(step==2){
                        close.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                        Require(cancel.IsVisible && !close.IsEnabled,"Missing confirmation or double-click guard");
                        cancel.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                        Require(!cancel.IsVisible && !cli.HasExited,"Cancellation failed");
                    } else {
                        if(step==4) Require((string)close.Content=="End now","Missing explicit termination");
                        close.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                    }
                    step++;
                } catch(Exception ex){ failure=ex; dialog.Close(); }
            };
            timer.Start();
            Require(!(bool)check.Invoke(null,new object[]{w}),"Dismissal continued setup");
            if(failure!=null) throw failure;
            bool result=(bool)check.Invoke(null,new object[]{w});
            timer.Stop();
            if(failure!=null) throw failure;
            Require(result && step==5 && cli.HasExited,"Auto-continue failed");
            Console.WriteLine("Blockers, normal window close, cancel, confirmed stop and auto-continue passed");
        }
        finally {
            if(!gui.HasExited) gui.CloseMainWindow();
            cli.StandardInput.Close();
            gui.WaitForExit(7000);
            cli.WaitForExit(2000);
            w.Close();
        }
    }
    static void TestSwitches(Type setup)
    {
        var flags = BindingFlags.NonPublic | BindingFlags.Static;
        w = (Window)setup.GetMethod("CreateWindow",flags).Invoke(null,null);
        w.WindowStartupLocation = WindowStartupLocation.Manual;
        w.Left = -3000;
        w.ShowInTaskbar = false;
        w.Show();
        Get("HomePage").Visibility = Get("Location").Visibility = Visibility.Collapsed;
        Get("StandalonePage").Visibility = Visibility.Visible;
        ((TextBlock)Get("Version")).Text = "Version " + setup.Assembly.GetName().Version.ToString(3);
        ((Button)Get("Primary")).Content = "_Done";
        ((Button)Get("Cancel")).Content = "_Cancel";
        var first = (CheckBox)Get("Standalone");
        var second = (CheckBox)Get("StartMenu");
        first.IsChecked = second.IsChecked = true;
        Get("Primary").Focus();
        w.UpdateLayout();
        var track = (Border)first.Template.FindName("Track",first);
        var thumb = (FrameworkElement)first.Template.FindName("Thumb",first);
        Require(track != null && thumb.HorizontalAlignment == HorizontalAlignment.Right,"On appearance");
        Require(first.Template.FindName("FocusRing",first)==null && first.FocusVisualStyle!=null,
                "Switch outline remains or keyboard cue is missing");
        Shot("standalone-switches-clean");
        Click("Standalone");
        Require(track.Background.ToString()=="#FF454C56" && thumb.HorizontalAlignment==HorizontalAlignment.Left,
                "Off appearance");
        Get("StandalonePage").Visibility = Visibility.Collapsed;
        Get("McpPage").Visibility = Visibility.Visible;
        w.UpdateLayout();
        var mcp=(CheckBox)Get("Mcp");
        Require(mcp.IsChecked==false && mcp.Template.FindName("FocusRing",mcp)==null,"MCP opt-in appearance");
        Click("Mcp");
        Shot("mcp-switch-clean");
        Console.WriteLine("Installer switch on and off appearance, MCP opt-in, and keyboard cue passed");
        w.Close();
    }
    static void TestProblems(Type setup)
    {
        var flags = BindingFlags.NonPublic | BindingFlags.Static;
        w = (Window)setup.GetMethod("CreateWindow",flags).Invoke(null,null);
        w.WindowStartupLocation = WindowStartupLocation.Manual;
        w.Left = -3000;
        w.ShowInTaskbar = false;
        var type = setup.GetNestedType("FileActivity",BindingFlags.NonPublic);
        var activity = Activator.CreateInstance(type,w);
        w.Show();
        var paths=(string[])type.GetField("paths",BindingFlags.NonPublic|BindingFlags.Instance).GetValue(activity);
        type.GetMethod("Receive",BindingFlags.NonPublic|BindingFlags.Instance).Invoke(activity,
            new object[]{IntPtr.Zero,0x8521,new IntPtr(0),new IntPtr(4),false});
        foreach(int code in new[]{2,5,32,112,1150,1223,1603,1618,1633,1638,1001,1002,1003,1004,1005,1006,1007,9999}){
            Exception failed=null;
            bool removal=code==2;
            var timer=new DispatcherTimer { Interval=TimeSpan.FromMilliseconds(75) };
            timer.Tick+=(s,e)=>{
                var popup=w.OwnedWindows.Cast<Window>().FirstOrDefault();
                if(popup==null) return;
                timer.Stop();
                try {
                    var view=(Viewbox)popup.Content;
                    var details=(TextBox)view.FindName("ProblemDetails");
                    var advice=(TextBlock)view.FindName("ProblemAdvice");
                    Require(details.Text.Contains("Setup code: "+code) && details.Text.Contains(paths[0]),"Missing file or code");
                    Require(advice.Text.Length>0,"Missing recovery advice");
                    Require(((Button)view.FindName("ProblemOpen")).IsEnabled,"Missing folder action");
                    Require(((Button)view.FindName("ProblemCopy")).IsEnabled,"Missing copy action");
                    if(code==1002 || code==2){
                        popup.UpdateLayout();
                        var frame=new RenderTargetBitmap((int)view.ActualWidth,(int)view.ActualHeight,96,96,PixelFormats.Pbgra32);
                        frame.Render(view);
                        var png=new PngBitmapEncoder();
                        png.Frames.Add(BitmapFrame.Create(frame));
                        using(var file=File.Create("build/qa-setup-blocker-"+code+".png")) png.Save(file);
                    }
                    if(code==1618){
                        ((Button)view.FindName("ProblemReload")).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
                        return;
                    }
                } catch(Exception ex){ failed=ex; }
                popup.Close();
            };
            timer.Start();
            var error=Activator.CreateInstance(setup.GetNestedType("SetupStopped",BindingFlags.NonPublic),code);
            bool reload=(bool)setup.GetMethod("ShowProblem",flags).Invoke(null,new object[]{w,
                Path.GetTempPath(),error,activity,removal,false});
            timer.Stop();
            if(failed!=null)throw failed;
            Require(reload==(code==1618),"Refresh action result");
        }
        w.Close();
        Console.WriteLine("Blocker dialogs show diagnostics and recovery for 18 engine outcomes");
    }
    [STAThread] static int Main(string[] args)
    {
        if(args[0]=="window"){
            var fixture=new Window { Left=-3000, Top=0, WindowStyle=WindowStyle.ToolWindow, ShowActivated=false, Width=100, Height=100 };
            var timeout=new DispatcherTimer {Interval=TimeSpan.FromSeconds(30)};
            timeout.Tick+=(s,e)=>fixture.Close();
            timeout.Start();
            fixture.ShowDialog();
            return 0;
        }
        if(args[0]=="fixture" || args[0]=="mcp") { Console.ReadLine(); return 0; }
        var asm=Assembly.LoadFile(Path.GetFullPath(args[0]));
        if(args[1]=="extract"){
            using(var payload=asm.GetManifestResourceStream("installer"))
            using(var stream=File.Create(args[2])) payload.CopyTo(stream);
            return 0;
        }
        var main=asm.GetType("Setup");
        string scenario=args[1];
        var app=new Application { ShutdownMode=ShutdownMode.OnExplicitShutdown };
        if(scenario=="switches"){
            try { TestSwitches(main); return 0; }
            catch(Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }
        if(scenario=="problem"){
            try { TestProblems(main); return 0; }
            catch(Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }
        if(scenario=="blockers"){
            try { TestBlockers(main); return 0; }
            catch(Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }
        if(scenario=="activity"){
            try { TestActivity(main); return 0; }
            catch(Exception ex) { Console.Error.WriteLine(ex); return 1; }
        }
        bool started=false, done=false;
        bool deleting=scenario.StartsWith("remove");
        var timer=new DispatcherTimer{Interval=TimeSpan.FromMilliseconds(100)};
        timer.Tick+=(sender,e)=>{
            try {
                w=app.Windows.OfType<Window>().FirstOrDefault(x=>x.IsLoaded);
                if(w==null) return;
                if(!started){
                    started=true;
                    if(scenario=="preview" || scenario=="back"){
                        Require(Get("Uninstall").IsVisible,"Missing maintenance action");
                        if(scenario=="preview") Shot("setup");
                        Click("Uninstall");
                        Require(Get("RemovalChoices").IsVisible && !((Button)Get("Primary")).IsDefault,"Unsafe default action");
                        Require(((CheckBox)Get("DeleteSettings")).IsChecked==false && ((CheckBox)Get("DeleteIndex")).IsChecked==false,"Unsafe defaults");
                        if(scenario=="preview") Shot("removal");
                        Click("DeleteSettings");
                        Require(((CheckBox)Get("DeleteSettings")).IsChecked==true,"Selection failed");
                        Click("Cancel");
                        Require(Get("Location").IsVisible,"Back failed");
                        Click("Uninstall");
                        Require(((CheckBox)Get("DeleteSettings")).IsChecked==false,"Stale cleanup choice");
                        Click("Cancel"); done=true; w.Close(); return;
                    }
                    Require(Path.GetDirectoryName(asm.Location)==AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\')
                            && new DirectoryInfo(AppDomain.CurrentDomain.BaseDirectory).Name.StartsWith("MDS-fixture-"),
                            "Transactions require the isolated build");
                    if(deleting){
                        if(!Get("RemovalChoices").IsVisible) Click("Uninstall");
                        if(scenario=="remove-foreign") Require(!Get("DeleteIndex").IsEnabled,"Unverified index");
                        if(scenario.Contains("settings"))Click("DeleteSettings");
                        if(scenario.Contains("index"))Click("DeleteIndex");
                    } else {
                        bool clean=Text("Heading").StartsWith("Install");
                        Require(clean==scenario.StartsWith("fresh"),"Unexpected mode "+Text("Heading"));
                        Require(Get("Uninstall").IsVisible!=clean,"Wrong uninstall visibility");
                        if(scenario=="fresh-custom"){
                            Click("StandaloneButton");
                            Click("Standalone"); Click("StartMenu");
                            Shot("standalone-switches");
                            Click("Primary");
                            Click("McpButton"); Click("Mcp");
                            Shot("mcp-switch");
                            Click("Primary");
                        }
                        if(scenario=="repair") Require((string)((Button)Get("Primary")).Content=="_Repair","Repair not detected");
                        if(scenario=="drop-mcp"){
                            Click("McpButton");
                            Require(((CheckBox)Get("Mcp")).IsChecked==true,"Existing MCP must start on");
                            Click("Mcp");
                            Shot("mcp-switch-update");
                            Click("Primary");
                        }
                    }
                    Click("Primary");
                    return;
                }
                if(Get("Notice").IsVisible) throw new Exception(Text("Notice"));
                if((string)((Button)Get("Primary")).Content!="_Finish" || !Get("Footer").IsVisible)return;
                Require(deleting ? Text("Heading").Contains("removed") : Get("ResultsPage").IsVisible,"Wrong result");
                Require(((TextBox)Get("ActivityLog")).Text.Length>0,"Missing file activity");
                Console.WriteLine(scenario+" OK "+Text("ActivityCount"));
                done=true;
                Click("Primary");
            }catch(Exception ex){Console.Error.WriteLine(ex.Message); Environment.Exit(3);}
        };
        timer.Start();
        main.GetMethod("Main").Invoke(null,new object[]{new string[0]});
        return done?0:2;
    }
}
