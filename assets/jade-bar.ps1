param(
  [int]$DwellMs = 500,
  [int]$IntervalMs = 120,
  [int]$HideMs = 250,
  [string]$Log = "$env:TEMP\jade-bar.log",
  [switch]$SelfTest,
  [int]$TestX = 40,
  [int]$TestY = 160,
  [switch]$ForceShow,
  [string]$ForceName = 'ALL',
  [ValidateSet('auto','dark','light')][string]$Theme = 'dark',
  [int]$ParentPid = 0,
  [int]$FadeMs = 3000,
  [double]$FadeTo = 0.2,
  [ValidateSet('raw','scaled')][string]$CoordMode = 'raw',
  [switch]$ForcePin,
  [switch]$ForceFade,
  [switch]$Acrylic,
  [ValidateSet('elide','marquee','fit')][string]$Overflow = 'fit',
  [switch]$ForcePreview,
  [string]$PreviewPath = '',
  [switch]$Toast,
  [string]$ToastTitle = 'DSH',
  [string]$ToastBody = '',
  [int]$ToastMs = 4000,
  [switch]$OnlyIfBackground,
  [string]$ToastFile = '',
  [switch]$NoSound,
  [switch]$NoFlash
)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

$accAsm = [System.Reflection.Assembly]::LoadWithPartialName('Accessibility').Location

$cs = @'
using System;
using System.Text;
using System.Runtime.InteropServices;
using Accessibility;

public class JadeWin {
  [DllImport("user32.dll")] public static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder sb, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct TSIZE { public int cx; public int cy; }
  [ComImport, Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IShellItemImageFactory { void GetImage(TSIZE size, int flags, out IntPtr phbm); }
  [DllImport("shell32.dll", CharSet=CharSet.Unicode)]
  static extern int SHCreateItemFromParsingName(string path, IntPtr pbc, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object ppv);
  [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr h);
  static IntPtr GetShellImage(string path, int w, int h, int flags) {
    try {
      Guid iid = new Guid("bcc18b79-ba16-442f-80c4-8a59c30c463b");
      object o;
      int hr = SHCreateItemFromParsingName(path, IntPtr.Zero, ref iid, out o);
      if (hr != 0 || o == null) return IntPtr.Zero;
      var f = (IShellItemImageFactory)o;
      var sz = new TSIZE(); sz.cx = w; sz.cy = h;
      IntPtr hbm;
      f.GetImage(sz, flags, out hbm);
      return hbm;
    } catch { return IntPtr.Zero; }
  }

  public static IntPtr Thumb(string path, int w, int h) {
    return GetShellImage(path, w, h, 0x9);
  }

  public static IntPtr IconOf(string path, int w, int h) {
    return GetShellImage(path, w, h, 0x5);
  }


  [StructLayout(LayoutKind.Sequential)] public struct AccentPolicy { public int AccentState; public int AccentFlags; public int GradientColor; public int AnimationId; }
  [StructLayout(LayoutKind.Sequential)] public struct CompositionData { public int Attribute; public IntPtr Data; public int SizeOfData; }
  [DllImport("user32.dll")] static extern int SetWindowCompositionAttribute(IntPtr hwnd, ref CompositionData data);
  public static void EnableAcrylic(IntPtr hwnd, bool on) {
    var policy = new AccentPolicy();
    policy.AccentState = on ? 4 : 0;
    policy.AccentFlags = 2;
    policy.GradientColor = unchecked((int)0x96101014);
    int size = Marshal.SizeOf(policy);
    IntPtr ptr = Marshal.AllocHGlobal(size);
    Marshal.StructureToPtr(policy, ptr, false);
    var data = new CompositionData();
    data.Attribute = 19;
    data.Data = ptr;
    data.SizeOfData = size;
    try { SetWindowCompositionAttribute(hwnd, ref data); }
    finally { Marshal.FreeHGlobal(ptr); }
  }
  public static void SendToBottom(IntPtr h) { SetWindowPos(h, new IntPtr(1), 0, 0, 0, 0, 0x0013); }
  public static void BringToTop(IntPtr h) { SetWindowPos(h, new IntPtr(-1), 0, 0, 0, 0, 0x0013); }
  [DllImport("user32.dll")] public static extern IntPtr GetWindowLongPtr(IntPtr h, int idx);
  [DllImport("user32.dll")] public static extern IntPtr SetWindowLongPtr(IntPtr h, int idx, IntPtr v);
  [DllImport("oleacc.dll")]
  static extern int AccessibleObjectFromWindow(IntPtr hwnd, uint dwId, ref Guid riid, [MarshalAs(UnmanagedType.Interface)] out object ppv);
  [DllImport("user32.dll")] public static extern bool ScreenToClient(IntPtr h, ref POINT p);

  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }

  public static string Cls(IntPtr h) {
    var sb = new StringBuilder(256);
    GetClassName(h, sb, 256);
    return sb.ToString();
  }

  public static bool HitTest(IntPtr hwnd, int x, int y, out string name, out int rx, out int ry, out int rw, out int rh) {
    name = null; rx = ry = rw = rh = 0;
    Guid iid = new Guid("618736E0-3C3D-11CF-810C-00AA00389B71");
    object o;
    if (AccessibleObjectFromWindow(hwnd, 0xFFFFFFFC, ref iid, out o) != 0 || o == null) return false;
    IAccessible acc = (IAccessible)o;
    POINT p = new POINT(); p.X = x; p.Y = y;
    ScreenToClient(hwnd, ref p);
    object child = acc.accHitTest(p.X, p.Y);
    if (child == null) return false;
    try { name = acc.get_accName(child); } catch { }
    try { acc.accLocation(out rx, out ry, out rw, out rh, child); } catch { }
    return name != null && name.Length > 0;
  }

  [DllImport("user32.dll")] public static extern bool FlashWindowEx(ref FLASHWINFO fw);
  [StructLayout(LayoutKind.Sequential)]
  public struct FLASHWINFO {
    public uint cbSize; public IntPtr hwnd; public uint dwFlags; public uint uCount; public uint dwTimeout;
  }
  public static void FlashTaskbar(IntPtr h) {
    try {
      var fw = new FLASHWINFO();
      fw.cbSize = (uint)Marshal.SizeOf(typeof(FLASHWINFO));
      fw.hwnd = h;
      fw.dwFlags = 0x00000002 | 0x0000000C; // FLASHW_ALL | FLASHW_TIMERNOFG
      fw.uCount = 6;
      fw.dwTimeout = 0;
      FlashWindowEx(ref fw);
    } catch { }
  }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, ref uint pid);

  public static string ForegroundProcessName() {
    try {
      IntPtr h = GetForegroundWindow();
      if (h == IntPtr.Zero) return "";
      uint pid = 0;
      GetWindowThreadProcessId(h, ref pid);
      if (pid == 0) return "";
      var pr = System.Diagnostics.Process.GetProcessById((int)pid);
      return pr.ProcessName;
    } catch { return ""; }
  }

  [DllImport("user32.dll")] public static extern short GetAsyncKeyState(int vk);
  [DllImport("user32.dll")] public static extern IntPtr GetThreadDpiAwarenessContext();
  [DllImport("user32.dll")] public static extern int GetAwarenessFromDpiAwarenessContext(IntPtr ctx);

  public static int Awareness() {
    try { return GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext()); } catch { return 0; }
  }

  public static bool MiddlePressed() {
    short m = GetAsyncKeyState(0x04);
    return (m & 0x0001) != 0;
  }

  public static bool ComboPressed() {
    short c = GetAsyncKeyState(0x43);
    if ((c & 0x0001) == 0) return false;
    return (GetAsyncKeyState(0x11) & 0x8000) != 0 && (GetAsyncKeyState(0x12) & 0x8000) != 0;
  }

  public static double Luma(int x, int y, int w, int h) {
    if (w <= 0 || h <= 0) return -1;
    try {
      using (var bmp = new System.Drawing.Bitmap(w, h)) {
        using (var g = System.Drawing.Graphics.FromImage(bmp))
          g.CopyFromScreen(x, y, 0, 0, new System.Drawing.Size(w, h), System.Drawing.CopyPixelOperation.SourceCopy);
        long sum = 0; int n = 0;
        for (int j = 0; j < h; j += 2)
          for (int i = 0; i < w; i += 2) {
            var c = bmp.GetPixel(i, j);
            sum += (long)(0.2126 * c.R + 0.7152 * c.G + 0.0722 * c.B);
            n++;
          }
        return n == 0 ? -1 : (double)sum / n / 255.0;
      }
    } catch { return -1; }
  }
}

public class JadeMeta {
  public static string DirStats(string path) {
    int files = 0, dirs = 0;
    long bytes = 0;
    try {
      foreach (var f in System.IO.Directory.EnumerateFiles(path)) {
        files++;
        try { bytes += new System.IO.FileInfo(f).Length; } catch { }
      }
      foreach (var d in System.IO.Directory.EnumerateDirectories(path)) { dirs++; }
    } catch { }
    return files + "|" + dirs + "|" + bytes;
  }
}
'@
Add-Type -TypeDefinition $cs -Language CSharp -ReferencedAssemblies $accAsm, 'System.Drawing'

Add-Type -AssemblyName System.IO.Compression.FileSystem | Out-Null

function Get-OfficeText([string]$path) {
  $entryName = $null
  $paraTag = $null
  $ext = [IO.Path]::GetExtension($path).ToLower()
  if ($ext -eq '.docx') { $entryName = 'word/document.xml'; $paraTag = '</w:p>' }
  elseif ($ext -eq '.odt') { $entryName = 'content.xml'; $paraTag = '</text:p>' }
  else { return $null }
  $zip = $null
  try {
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    $e = $zip.GetEntry($entryName)
    if ($null -eq $e) { return $null }
    $sr = New-Object System.IO.StreamReader($e.Open(), [System.Text.Encoding]::UTF8)
    try { $xml = $sr.ReadToEnd() } finally { $sr.Dispose() }
    $xml = $xml.Replace($paraTag, "`n")
    $sb = New-Object System.Text.StringBuilder
    $inTag = $false
    foreach ($ch in $xml.ToCharArray()) {
      if ($ch -eq '<') { $inTag = $true; continue }
      if ($ch -eq '>') { $inTag = $false; continue }
      if (-not $inTag) { [void]$sb.Append($ch) }
    }
    return [System.Net.WebUtility]::HtmlDecode($sb.ToString())
  } catch { return $null }
  finally { if ($null -ne $zip) { $zip.Dispose() } }
}

function LogIt([string]$s) {
  try { [IO.File]::AppendAllText($Log, ((Get-Date -Format 'HH:mm:ss.fff') + '  ' + $s + "`r`n"), [Text.Encoding]::UTF8) } catch { }
}

if (-not $ForceShow -and -not $Toast) {
  $created = $false
  $script:mutex = New-Object System.Threading.Mutex($true, 'Local\DSHJadeTips', [ref]$created)
  if (-not $created) {
    LogIt 'another instance is already running, exiting'
    exit
  }
}

# ---------- locate desktop list view ----------
function Find-DesktopList {
  $root = [System.Windows.Automation.AutomationElement]::RootElement
  $kids = $root.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)
  $desk = $null
  foreach ($k in $kids) { try { if ($k.Current.ClassName -eq 'Progman') { $desk = $k } } catch { } }
  if ($null -eq $desk) { return [IntPtr]::Zero }
  $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ClassNameProperty, "SysListView32")
  $list = $desk.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
  if ($null -eq $list) { return [IntPtr]::Zero }
  return [IntPtr]$list.Current.NativeWindowHandle
}

$script:listHwnd = Find-DesktopList
$script:progman = [IntPtr]::Zero
$script:desktopMap = @{}
$script:mapAt = [DateTime]::MinValue

LogIt ("start pid=$PID listHwnd=$($script:listHwnd)")

function Refresh-DesktopMap {
  if (((Get-Date) - $script:mapAt).TotalSeconds -lt 5) { return }
  $map = @{}
  try {
    $shell = New-Object -ComObject Shell.Application
    $ns = $shell.Namespace(0)
    if ($null -ne $ns) {
      foreach ($it in $ns.Items()) {
        try { $map[[string]$it.Name] = [string]$it.Path } catch { }
      }
    }
  } catch { }
  $script:desktopMap = $map
  $script:mapAt = Get-Date
}

function Fmt-Size([long]$b) {
  if ($b -ge 1GB) { return ('{0:N1} GB' -f ($b / 1GB)) }
  if ($b -ge 1MB) { return ('{0:N1} MB' -f ($b / 1MB)) }
  if ($b -ge 1KB) { return ('{0:N0} KB' -f ($b / 1KB)) }
  return "$b B"
}


function Build-Card([string]$name, [string]$forcedPath = '') {
  $path = $forcedPath
  if ([string]::IsNullOrEmpty($path)) {
    Refresh-DesktopMap
    $path = $script:desktopMap[$name]
  }
  if ([string]::IsNullOrEmpty($path)) { return $null }

  $title = $name
  $kind = ''
  $sub = $path
  $meta = ''
  $copy = $path
  $previewable = $true

  if ($path.StartsWith('::')) {
    $kind = '系统项'
    $sub = ''
    $meta = '系统项目，没有对应的文件路径'
    if ($path -match '645FF040') {
      try {
        $rb = (New-Object -ComObject Shell.Application).Namespace(10)
        $rf = 0; $rd = 0
        foreach ($it in $rb.Items()) {
          if ($it.IsFolder) { $rd = $rd + 1 } else { $rf = $rf + 1 }
        }
        if (($rf + $rd) -eq 0) {
          $meta = '空'
          $previewable = $false
        } else {
          $parts = @()
          if ($rf -gt 0) { $parts += ('{0} 个文件' -f $rf) }
          if ($rd -gt 0) { $parts += ('{0} 个文件夹' -f $rd) }
          $meta = ($parts -join ' · ')
        }
        LogIt ('recycle meta: ' + $meta)
      } catch { LogIt ('recycle error: ' + $_.Exception.Message) }
    }
  }
  elseif ($path -like '*.lnk') {
    $kind = '快捷方式'
    try {
      $ws = New-Object -ComObject WScript.Shell
      $sc = $ws.CreateShortcut($path)
      $sub = $sc.TargetPath
      if (-not [string]::IsNullOrEmpty($sc.TargetPath)) { $copy = $sc.TargetPath }
      if ($sc.Arguments) { $sub = $sub + ' ' + $sc.Arguments }
      $meta = '工作目录 ' + $sc.WorkingDirectory
    } catch { $meta = '快捷方式无法解析' }
  }
  elseif (Test-Path -LiteralPath $path -PathType Container) {
    $kind = '文件夹'
    $stats = [JadeMeta]::DirStats($path)
    $p = $stats.Split('|')
    $files = [int]$p[0]; $dirs = [int]$p[1]
    $w = (Get-Item -LiteralPath $path -ErrorAction SilentlyContinue).LastWriteTime
    if ($files -eq 0 -and $dirs -eq 0) {
      $meta = '空'
      $previewable = $false
    } else {
      $parts = @()
      if ($files -gt 0) { $parts += ('{0} 个文件' -f $files) }
      if ($dirs -gt 0) { $parts += ('{0} 个子文件夹' -f $dirs) }
      $label = '统计'
      if ($dirs -gt 0) { $label = '顶层统计' }
      $meta = ('{0}：{1} · 修改于 {2}' -f $label, ($parts -join ' · '), $w.ToString('yyyy-MM-dd HH:mm'))
    }
    LogIt ('dir meta: ' + $meta)
  }
  elseif (Test-Path -LiteralPath $path) {
    $kind = '文件'
    $fi = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
    if ($null -ne $fi) {
      $meta = ('{0} · 修改于 {1}' -f (Fmt-Size $fi.Length), $fi.LastWriteTime.ToString('yyyy-MM-dd HH:mm'))
    }
  }
  else {
    $kind = '未知'
  }

  $risk = ''
  $exePath = ''
  if ($path -like '*.exe' -or $path -like '*.com') { $exePath = $path }
  elseif ($copy -like '*.exe' -or $copy -like '*.com') { $exePath = $copy }
  if (-not [string]::IsNullOrEmpty($exePath)) {
    try {
      $rq = Get-ExeRisk $exePath -Quick
      $risk = [string]$rq.level
    } catch { }
  }
  $card = @{ title = $title; kind = $kind; sub = $sub; meta = $meta; copy = $copy; risk = $risk; previewable = $previewable }
  return $card
}

if ($SelfTest) {
  $tn = $null; $a = 0; $b = 0; $c = 0; $d = 0
  $hit = $false
  try { $hit = [JadeWin]::HitTest($script:listHwnd, $TestX, $TestY, [ref]$tn, [ref]$a, [ref]$b, [ref]$c, [ref]$d) } catch { }
  LogIt ('selftest at ' + $TestX + ',' + $TestY + ' hit=' + $hit + ' name=[' + $tn + '] rect=' + $a + ',' + $b + ' ' + $c + 'x' + $d)
  if ($hit -and $tn) {
    $card = Build-Card $tn
    if ($null -eq $card) { LogIt 'selftest card=NULL (no path in desktop map)' }
    else { LogIt ('selftest card: title=[' + $card.title + '] kind=[' + $card.kind + '] sub=[' + $card.sub + '] meta=[' + $card.meta + ']') }
  }
  LogIt ('selftest map keys: ' + (($script:desktopMap.Keys | Sort-Object) -join ' | '))
  exit
}

# ---------- WPF ----------
$brush = { param($hex) ([System.Windows.Media.BrushConverter]::new()).ConvertFromString($hex) }
$font = New-Object System.Windows.Media.FontFamily 'Microsoft YaHei UI'

$app = New-Object System.Windows.Application
$app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown

$panel = New-Object System.Windows.Controls.StackPanel
$panel.Margin = New-Object System.Windows.Thickness 0

$border = New-Object System.Windows.Controls.Border
$border.CornerRadius = New-Object System.Windows.CornerRadius 12
$border.Background = & $brush '#D0121216'
$border.BorderBrush = & $brush '#2AFFFFFF'
$border.BorderThickness = New-Object System.Windows.Thickness 1
$border.Padding = New-Object System.Windows.Thickness 18, 12, 18, 12
$border.Margin = New-Object System.Windows.Thickness 18
$border.Child = $panel

$window = New-Object System.Windows.Window
$window.WindowStyle = 'None'
$window.AllowsTransparency = $true
$window.Background = (& $brush '#00000000')
$window.Topmost = $true
$window.ShowInTaskbar = $false
$window.ShowActivated = $false
$window.ResizeMode = 'NoResize'
$window.Width = 656
$window.SizeToContent = 'Height'
$window.MaxHeight = 240
$window.WindowStartupLocation = 'Manual'
$window.Content = $border

$wa = [System.Windows.SystemParameters]::WorkArea
$window.Left = $wa.Left + (($wa.Width - 656) / 2)
$window.Top = $wa.Top - 4

$script:faded = $false
$script:pinned = $false
$script:lastMoveAt = Get-Date
$script:lastX = -1
$script:lastY = -1

$script:dpiScale = 1.0
try {
  $dpiInfo = [System.Windows.Media.VisualTreeHelper]::GetDpi($window)
  if ($dpiInfo.DpiScaleX -gt 0) { $script:dpiScale = [double]$dpiInfo.DpiScaleX }
} catch { }
$script:aware = 0
try { $script:aware = [JadeWin]::Awareness() } catch { }
LogIt ('dpi scale=' + $script:dpiScale + ' awareness=' + $script:aware)

$shadow = New-Object System.Windows.Media.Effects.DropShadowEffect
$shadow.BlurRadius = 24
$shadow.ShadowDepth = 0
$shadow.Opacity = 0.55
$shadow.Color = [System.Windows.Media.Colors]::Black
$border.Effect = $shadow

$script:cBg = '#D0121216'
$script:cBorder = '#33FFFFFF'
$script:cTitle = '#FFFFFFFF'
$script:cSub = '#B4FFFFFF'
$script:cMeta = '#78FFFFFF'
$script:cHint = '#59FFFFFF'
$script:cOk = '#FF8FD8A6'
$script:cWarn = '#FFE8B45C'

function Apply-Theme([bool]$dark) {
  if ($dark) {
    $script:cBg = '#D8121216'; $script:cBorder = '#55FFFFFF'
    $script:cTitle = '#FFFFFFFF'; $script:cSub = '#B8FFFFFF'; $script:cMeta = '#80FFFFFF'; $script:cHint = '#59FFFFFF'
    $script:cOk = '#FF8FD8A6'; $script:cWarn = '#FFE8B45C'
    $shadow.Color = [System.Windows.Media.Color]::FromRgb(226, 236, 255)
    $shadow.Opacity = 0.55
    $shadow.BlurRadius = 10
  } else {
    $script:cBg = '#F4F5F8FC'; $script:cBorder = '#2E000000'
    $script:cTitle = '#FF121216'; $script:cSub = '#FF3A3A44'; $script:cMeta = '#FF71717C'; $script:cHint = '#66000000'
    $script:cOk = '#FF2E7D4F'; $script:cWarn = '#FFB4611F'
    $shadow.Color = [System.Windows.Media.Colors]::Black
    $shadow.Opacity = 0.70
    $shadow.BlurRadius = 24
  }
  if ($Acrylic) {
    if ($dark) { $script:cBg = '#40101014' } else { $script:cBg = '#5CFFFFFF' }
  }
  $border.Background = & $brush $script:cBg
  $border.BorderBrush = & $brush $script:cBorder
  $script:darkNow = $dark
}

function Apply-AutoTheme {
  if ($Theme -ne 'auto') { Apply-Theme ($Theme -eq 'dark'); return }
  $scale = $script:dpiScale
  $x = [int]($window.Left * $scale)
  $y = [int]($window.Top * $scale)
  $w = [int]($window.Width * $scale)
  $l = -1
  try { $l = [JadeWin]::Luma($x, $y, $w, 110) } catch { }
  LogIt ('luma=' + [math]::Round($l, 3) + ' scale=' + $scale)
  if ($l -lt 0) { Apply-Theme $true; return }
  Apply-Theme ($l -gt 0.42)
}

$script:shown = $false
$script:lastKey = ''
$script:since = Get-Date
$script:goneAt = Get-Date

$script:lineWidth = 584.0
$script:minCardWidth = 240.0
$script:maxCardWidth = 620.0
$script:lastCopyPath = ''
$script:metaTb = $null
$script:metaText = ''
$script:hintTb = $null
$script:previewBox = $null
$script:previewOn = $false
$script:cardWinW = 700.0
$script:cardLines = @()
$script:subTb = $null
$script:subFull = ''
$script:currentCard = $null
$script:copyTimer = $null

function Text-Width([string]$t, [double]$size, [bool]$bold) {
  if ([string]::IsNullOrEmpty($t)) { return 0.0 }
  try {
    $weight = [System.Windows.FontWeights]::Normal
    if ($bold) { $weight = [System.Windows.FontWeights]::SemiBold }
    $tf = [System.Windows.Media.Typeface]::new('Microsoft YaHei UI', [System.Windows.FontStyles]::Normal, $weight, [System.Windows.FontStretches]::Normal)
    $ppd = 1.0
    if ($script:dpiScale -gt 0) { $ppd = $script:dpiScale }
    $ft = [System.Windows.Media.FormattedText]::new($t, [System.Globalization.CultureInfo]::CurrentUICulture, [System.Windows.FlowDirection]::LeftToRight, $tf, [double]$size, [System.Windows.Media.Brushes]::White, [double]$ppd)
    return [double]$ft.WidthIncludingTrailingWhitespace
  } catch { LogIt ('measure error: ' + $_.Exception.Message); return 0.0 }
}

function Fit-TailText([string]$t, [double]$size, [bool]$bold, [double]$avail) {
  if ((Text-Width $t $size $bold) -le $avail) { return $t }
  $lo = 0
  $hi = $t.Length
  for ($i = 0; $i -lt 24; $i++) {
    $mid = [int](($lo + $hi) / 2)
    $cand = [string]::Concat([char]0x2026, $t.Substring($mid))
    if ((Text-Width $cand $size $bold) -le $avail) { $hi = $mid } else { $lo = $mid }
    if (($hi - $lo) -le 1) { break }
  }
  if ($hi -ge $t.Length) { $hi = $t.Length - 1 }
  return [string]::Concat([char]0x2026, $t.Substring($hi))
}


function New-CardLine($text, $size, $color, $bold, $top, $suffix, $suffixColor) {
  $grid = New-Object System.Windows.Controls.Grid
  $grid.ClipToBounds = $true
  $grid.Margin = New-Object System.Windows.Thickness 0, $top, 0, 0
  $tb = New-Object System.Windows.Controls.TextBlock
  $tb.FontFamily = $font
  $tb.FontSize = $size
  $tb.TextWrapping = 'NoWrap'
  $tb.TextTrimming = 'None'
  if ($bold) { $tb.FontWeight = 'SemiBold' }
  $tb.Foreground = & $brush $color
  $run = New-Object System.Windows.Documents.Run -ArgumentList $text
  [void]$tb.Inlines.Add($run)
  if (-not [string]::IsNullOrEmpty($suffix)) {
    $run2 = New-Object System.Windows.Documents.Run -ArgumentList $suffix
    $run2.Foreground = & $brush $suffixColor
    [void]$tb.Inlines.Add($run2)
  }
  $w = 0.0
  try {
    $tb.Measure([System.Windows.Size]::new([double]::PositiveInfinity, [double]::PositiveInfinity))
    $w = [double]$tb.DesiredSize.Width
  } catch { $w = 0.0 }
  if ($w -le 0) {
    $w = Text-Width $text $size $bold
    if (-not [string]::IsNullOrEmpty($suffix)) { $w = $w + (Text-Width $suffix 11.5 $false) }
  }
  [void]$grid.Children.Add($tb)
  return @{ grid = $grid; text = $tb; width = $w }
}

function Update-Hint {
  if ($null -eq $script:hintTb) { return }
  if ($script:toastMode) { $script:hintTb.Text = ''; return }
  if (-not $script:pinned) { $script:hintTb.Text = '中键锁定'; return }
  if ($script:previewable -eq $false) { $script:hintTb.Text = '中键解除'; return }
  if ($script:previewOn) { $script:hintTb.Text = '收起 ▸ · 中键解除' } else { $script:hintTb.Text = '预览 ▸ · 中键解除' }
}

function Set-CardView($card) {
  Stop-DescWatch
  $script:currentCard = $card
  $script:previewable = ($card.previewable -ne $false)
  $script:subTb = $null
  $script:subFull = ''
  $script:currentCard = $card
  $panel.Children.Clear()
  $script:lastCopyPath = [string]$card.copy
  LogIt ('card: ' + $card.title + ' | copy=' + $script:lastCopyPath)

  $hintText = $(if ($script:toastMode) { '' } else { '中键锁定' })
  $hintW = Text-Width $hintText 10 $false
  $hintPinned = Text-Width '预览 ▸ · 中键解除' 10 $false
  if ($hintPinned -gt $hintW) { $hintW = $hintPinned }
  $reserve = 16.0 + $hintW + 8.0
  if ($script:toastMode) { $reserve = 12.0 }

  $items = @()

  $row1 = New-Object System.Windows.Controls.Grid
  $col0 = New-Object System.Windows.Controls.ColumnDefinition
  $col0.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
  $col1 = New-Object System.Windows.Controls.ColumnDefinition
  $col1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Auto)
  [void]$row1.ColumnDefinitions.Add($col0)
  [void]$row1.ColumnDefinitions.Add($col1)

  $l1 = New-CardLine $card.title 15 $script:cTitle $true 0 ('   ' + $card.kind) $script:cMeta
  [System.Windows.Controls.Grid]::SetColumn($l1.grid, 0)
  [void]$row1.Children.Add($l1.grid)

  $hint = New-Object System.Windows.Controls.TextBlock
  $hint.Text = $hintText
  $hint.FontFamily = $font
  $hint.FontSize = 10
  $hint.TextWrapping = 'NoWrap'
  $hint.Foreground = & $brush $script:cHint
  $hint.VerticalAlignment = 'Center'
  $hint.Cursor = 'Hand'
  $hint.Padding = New-Object System.Windows.Thickness 4, 2, 4, 2
  $hint.Add_MouseLeftButtonUp({ if ($script:pinned) { Toggle-Preview } })
  $hint.Add_MouseEnter({ param($sender, $e) if ($script:pinned) { $sender.Background = (& $brush '#1FFFFFFF') } })
  $hint.Add_MouseLeave({ param($sender, $e) $sender.Background = [System.Windows.Media.Brushes]::Transparent })
  $hint.Margin = New-Object System.Windows.Thickness 16, 0, 0, 0
  [System.Windows.Controls.Grid]::SetColumn($hint, 1)
  [void]$row1.Children.Add($hint)

  [void]$panel.Children.Add($row1)
  $items += @{ tb = $l1.text; width = $l1.width; gap = $reserve; size = 15.0 }
  $script:hintTb = $hint

  if ($card.sub) {
    $l2 = New-CardLine $card.sub 12 $script:cSub $false 5 '' $null
    $l2.text.Cursor = 'Hand'
    $l2.grid.Background = [System.Windows.Media.Brushes]::Transparent
    $l2.grid.Add_MouseEnter({
      param($sender, $e)
      if ($script:pinned) { $sender.Background = (& $brush '#24FFFFFF') }
    })
    $l2.grid.Add_MouseLeave({
      param($sender, $e)
      $sender.Background = [System.Windows.Media.Brushes]::Transparent
    })
    $l2.grid.Add_MouseLeftButtonUp({ if ($script:pinned) { Copy-CurrentPath } })
    [void]$panel.Children.Add($l2.grid)
    $items += @{ tb = $l2.text; width = $l2.width; gap = 0.0; size = 12.0 }
    $script:subTb = $l2.text
    $script:subFull = [string]$card.sub
  }

  $script:metaTb = $null
  $script:metaText = ''
  if ($card.meta) {
    $l3 = New-CardLine $card.meta 11.5 $script:cMeta $false 4 '' $null
    if ([string]$card.risk -eq 'risky') {
      $dot = New-Object System.Windows.Documents.Run
      $dot.Text = [string][char]0x25CF + '  '
      $dot.FontSize = 9
      $dot.Foreground = & $brush $script:cWarn
      $l3.text.Inlines.InsertBefore($l3.text.Inlines.FirstInline, $dot)
      $l3.width = $l3.width + 18.0
    }
    [void]$panel.Children.Add($l3.grid)
    $items += @{ tb = $l3.text; width = $l3.width; gap = 0.0; size = 11.5 }
    $script:metaTb = $l3.text
    $script:metaText = [string]$card.meta
  }

  $maxW = 0.0
  foreach ($it in $items) { $w = $it.width + $it.gap; if ($w -gt $maxW) { $maxW = $w } }
  $cardW = [Math]::Min($script:maxCardWidth, [Math]::Max($script:minCardWidth, $maxW + 44.0))
  $script:lineWidth = $cardW - 36.0
  $winW = $cardW + 36.0
  $script:cardWinW = $winW
  $script:previewOn = $false
  $script:previewBox = $null
  $wa2 = [System.Windows.SystemParameters]::WorkArea
  $window.Width = $winW
  $window.Left = $wa2.Left + (($wa2.Width - $winW) / 2)

  if ($script:pinned) {
    foreach ($it in $items) {
      $it.tb.TextWrapping = 'Wrap'
      $it.tb.TextTrimming = 'None'
    }
  } elseif ($Overflow -eq 'marquee') {
    $maxD = 0.0
    foreach ($it in $items) {
      $it.tb.TextWrapping = 'NoWrap'
      $it.tb.TextTrimming = 'None'
      $it.tb.Width = $it.width + 4.0
      $d = $it.width - ($script:lineWidth - $it.gap)
      if ($d -gt $maxD) { $maxD = $d }
    }
    if ($maxD -gt 0) {
      $travel = [Math]::Max(1.6, $maxD / 55.0)
      foreach ($it in $items) {
        $d = $it.width - ($script:lineWidth - $it.gap)
        if ($d -gt 0) { Start-Marquee $it.tb $d $travel }
      }
    }
  } elseif ($Overflow -eq 'fit') {
    foreach ($it in $items) {
      $it.tb.TextWrapping = 'NoWrap'
      $it.tb.TextTrimming = 'None'
      $avail = $script:lineWidth - $it.gap
      if ($it.width -le ($avail + 1)) { continue }
      $scale = ($avail - 3.0) / $it.width
      LogIt ('fit w=' + [math]::Round($it.width, 0) + ' avail=' + [math]::Round($avail, 0) + ' scale=' + [math]::Round($scale, 2))
      if ($scale -ge 0.72) {
        $it.tb.LayoutTransform = New-Object System.Windows.Media.ScaleTransform($scale, $scale)
      } else {
        $it.tb.TextTrimming = 'CharacterEllipsis'
        if ($null -ne $script:subTb -and $it.tb -eq $script:subTb -and -not [string]::IsNullOrEmpty($script:subFull)) {
          $it.tb.TextTrimming = 'None'
          $it.tb.Text = (Fit-TailText $script:subFull [double]$it.size $false $avail)
        }
      }
    }
  } else {
    foreach ($it in $items) {
      $it.tb.TextWrapping = 'NoWrap'
      $it.tb.TextTrimming = 'CharacterEllipsis'
    }
    if ($null -ne $script:subTb -and -not [string]::IsNullOrEmpty($script:subFull)) {
      if ((Text-Width $script:subFull 12 $false) -gt $script:lineWidth) {
        $script:subTb.TextTrimming = 'None'
        $script:subTb.Text = (Fit-TailText $script:subFull 12 $false $script:lineWidth)
      }
    }
  }
  LogIt ('layout pinned=' + $script:pinned + ' lineW=' + [math]::Round($script:lineWidth, 0))
}

function Copy-CurrentPath {
  $target = $script:lastCopyPath
  if ([string]::IsNullOrEmpty($target)) { return }
  for ($i = 0; $i -lt 3; $i++) {
    try {
      [System.Windows.Clipboard]::SetText($target)
      LogIt ('clipboard: ' + $target)
      if ($script:shown -and $null -ne $script:metaTb) { $script:metaTb.Text = '✓ 已复制到剪贴板' }
      if ($null -ne $script:copyTimer) { $script:copyTimer.Stop() }
      $script:copyTimer = New-Object System.Windows.Threading.DispatcherTimer
      $script:copyTimer.Interval = [TimeSpan]::FromMilliseconds(1500)
      $script:copyTimer.Add_Tick({
        $script:copyTimer.Stop()
        if ($null -ne $script:metaTb) { $script:metaTb.Text = $script:metaText }
      })
      $script:copyTimer.Start()
      return
    } catch {
      Start-Sleep -Milliseconds 60
    }
  }
  LogIt 'clipboard: failed'
}

function Set-Acrylic([bool]$on) {
  try {
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    [JadeWin]::EnableAcrylic($h, $on)
    LogIt ('acrylic=' + $on)
  } catch { LogIt ('acrylic error: ' + $_.Exception.Message) }
}

function Enter-Fade {
  $window.Opacity = $FadeTo
  $border.Effect = $null
  $window.Topmost = $false
  try {
    $fh = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    [JadeWin]::SendToBottom($fh)
  } catch { }
  $script:faded = $true
}

function Exit-Fade {
  $window.Opacity = 1.0
  $border.Effect = $shadow
  $window.Topmost = $true
  try {
    $fh = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    [JadeWin]::BringToTop($fh)
  } catch { }
  $script:faded = $false
}

function Get-PreviewImage([string]$path, [int]$w, [int]$h, [switch]$Icon) {
  $hbm = [IntPtr]::Zero
  if ($Icon) { $hbm = [JadeWin]::IconOf($path, $w, $h) } else { $hbm = [JadeWin]::Thumb($path, $w, $h) }
  if ($hbm -eq [IntPtr]::Zero) { return $null }
  try {
    $src = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHBitmap($hbm, [IntPtr]::Zero, [System.Windows.Int32Rect]::Empty, [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions())
    $src.Freeze()
    return $src
  } catch { return $null }
  finally { [void][JadeWin]::DeleteObject($hbm) }
}

function Read-PreviewText([string]$path, [int]$maxLines) {
  $buf = New-Object byte[] 8192
  $n = 0
  $fs = $null
  try {
    $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
    $n = $fs.Read($buf, 0, $buf.Length)
  } catch { return @() }
  finally { if ($null -ne $fs) { $fs.Dispose() } }
  if ($n -le 0) { return @() }

  $enc = $null
  $start = 0
  if ($n -ge 3 -and $buf[0] -eq 0xEF -and $buf[1] -eq 0xBB -and $buf[2] -eq 0xBF) {
    $enc = [System.Text.Encoding]::UTF8; $start = 3
  } elseif ($n -ge 2 -and $buf[0] -eq 0xFF -and $buf[1] -eq 0xFE) {
    $enc = [System.Text.Encoding]::Unicode; $start = 2
  } elseif ($n -ge 2 -and $buf[0] -eq 0xFE -and $buf[1] -eq 0xFF) {
    $enc = [System.Text.Encoding]::BigEndianUnicode; $start = 2
  } else {
    try {
      $strict = New-Object System.Text.UTF8Encoding($false, $true)
      [void]$strict.GetString($buf, 0, $n)
      $enc = [System.Text.Encoding]::UTF8
    } catch {
      $enc = [System.Text.Encoding]::GetEncoding(936)
    }
  }

  $text = $enc.GetString($buf, $start, $n - $start)
  $lines = $text -split "`r?`n"
  if ($n -ge $buf.Length -and $lines.Count -gt 1) { $lines = $lines[0..($lines.Count - 2)] }
  if ($lines.Count -gt $maxLines) { $lines = $lines[0..($maxLines - 1)] }
  return $lines
}

function New-PreviewTextBlock($lines, [switch]$Wrap) {
  $t = New-Object System.Windows.Controls.TextBlock
  $t.Text = ($lines -join "`n")
  if ($Wrap) {
    $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Microsoft YaHei UI'
    $t.FontSize = 11
    $t.TextWrapping = 'Wrap'
  } else {
    $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'
    $t.FontSize = 10.5
    $t.TextWrapping = 'NoWrap'
  }
  $t.Foreground = & $brush $script:cSub
  return $t
}

function Get-ExeInfo([string]$path) {
  try {
    $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($path)
    return @{
      desc = ([string]$vi.FileDescription).Trim()
      product = ([string]$vi.ProductName).Trim()
      company = ([string]$vi.CompanyName).Trim()
      version = ([string]$vi.FileVersion).Trim()
    }
  } catch { return $null }
}

function Test-MeanText([string]$text, [string]$fileName) {
  if ([string]::IsNullOrWhiteSpace($text)) { return $false }
  $t = $text.Trim().ToLower()
  $junk = @('application', 'program', 'app', '文件', '应用程序', '程序', 'executable', 'setup')
  if ($junk -contains $t) { return $false }
  if ($t -eq $fileName.Trim().ToLower()) { return $false }
  return $true
}

$script:identCache = @{}

function Get-AssemblyName([string]$path) {
  try {
    $an = [Reflection.AssemblyName]::GetAssemblyName($path)
    if (-not [string]::IsNullOrWhiteSpace($an.Name)) {
      return @{ name = $an.Name; version = [string]$an.Version }
    }
  } catch { }
  return $null
}

function Find-RepoIdentity([string]$path) {
  try {
    $fs = [IO.File]::OpenRead($path)
    try {
      $len = [Math]::Min(3145728, $fs.Length)
      $buf = New-Object byte[] $len
      [void]$fs.Read($buf, 0, $len)
      $ascii = [Text.Encoding]::ASCII.GetString($buf)
      $uni = [Text.Encoding]::Unicode.GetString($buf)
      $rx = '(?i)(?:github\.com|gitlab\.com|gitee\.com)/[A-Za-z0-9_.-]+/([A-Za-z0-9_.-]{2,60})'
      foreach ($text in @($ascii, $uni)) {
        $m = [regex]::Match($text, $rx)
        if ($m.Success) {
          $repo = $m.Groups[1].Value
          $repo = $repo -replace '\.git$', ''
          if ($repo.Length -ge 3) { return $repo }
        }
      }
    } finally { $fs.Dispose() }
  } catch { }
  return $null
}

function Resolve-ExeIdentity([string]$path) {
  $key = $path.ToLower()
  if ($script:identCache.ContainsKey($key)) { return $script:identCache[$key] }
  $result = $null

  $vi = Get-ExeInfo $path
  $fileName = [IO.Path]::GetFileNameWithoutExtension($path)

  $asm = Get-AssemblyName $path
  if ($null -ne $asm -and (Test-MeanText $asm.name $fileName)) {
    $result = @{ display = $asm.name; source = '程序集'; version = $asm.version; product = ''; company = '' }
  }
  if ($null -eq $result -and $null -ne $vi) {
    if (Test-MeanText $vi.desc $fileName) {
      $result = @{ display = $vi.desc; source = '版本信息'; version = $vi.version; product = $vi.product; company = $vi.company }
    } elseif (Test-MeanText $vi.product $fileName) {
      $result = @{ display = $vi.product; source = '版本信息'; version = $vi.version; product = $vi.product; company = $vi.company }
    }
  }
  if ($null -eq $result) {
    $repo = Find-RepoIdentity $path
    if (-not [string]::IsNullOrWhiteSpace($repo)) {
      $result = @{ display = $repo; source = '仓库'; version = ''; product = ''; company = '' }
    }
  }
  if ($null -eq $result) {
    $result = @{ display = $fileName; source = '命名推测'; version = ''; product = ''; company = '' }
  }
  LogIt ('identity: ' + [IO.Path]::GetFileName($path) + ' -> [' + $result.display + '] src=' + $result.source)
  $script:identCache[$key] = $result
  return $result
}

$script:riskCache = @{}
$script:mpCmdRun = 'unset'

function Get-MpCmdRunPath {
  if ($script:mpCmdRun -ne 'unset') { return $script:mpCmdRun }
  $script:mpCmdRun = $null
  try {
    $c1 = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
    if (Test-Path -LiteralPath $c1) { $script:mpCmdRun = $c1; return $c1 }
    $base = Join-Path $env:ProgramData 'Microsoft\Windows Defender\Platform'
    $d = Get-ChildItem -LiteralPath $base -Directory -ErrorAction Stop | Sort-Object Name -Descending | Select-Object -First 1
    if ($null -ne $d) {
      $p2 = Join-Path $d.FullName 'MpCmdRun.exe'
      if (Test-Path -LiteralPath $p2) { $script:mpCmdRun = $p2 }
    }
  } catch { }
  return $script:mpCmdRun
}

function Test-DefenderClean([string]$path) {
  $exe = Get-MpCmdRunPath
  if ($null -eq $exe) { return $null }
  try {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = '-Scan -ScanType 3 -File "' + $path + '" -DisableRemediation'
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $done = $proc.WaitForExit(6000)
    if (-not $done) {
      try { $proc.Kill() } catch { }
      LogIt 'defender: timeout'
      return $null
    }
    [void]$proc.WaitForExit()
    $code = $proc.ExitCode
    try { [void]$proc.StandardOutput.ReadToEnd() } catch { }
    if ($code -eq 0) { return $true }
    if ($code -eq 2) { return $false }
    LogIt ('defender: unexpected exit ' + $code)
    return $null
  } catch {
    LogIt ('defender error: ' + $_.Exception.Message)
    return $null
  }
}

function Get-ExeRisk([string]$path, [switch]$Quick) {
  $fi = $null
  try { $fi = Get-Item -LiteralPath $path -ErrorAction Stop } catch { }
  $key = $path.ToLower()
  if ($null -ne $fi) { $key = $key + '|' + $fi.Length + '|' + $fi.LastWriteTimeUtc.Ticks }
  if ($Quick) { $key = 'q|' + $key }
  if ($script:riskCache.ContainsKey($key)) { return $script:riskCache[$key] }

  $reasons = @()
  $sigStatus = 'Unknown'
  $publisher = ''
  try {
    $sig = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
    $sigStatus = [string]$sig.Status
    if ($null -ne $sig.SignerCertificate) {
      $publisher = [regex]::Match($sig.SignerCertificate.Subject, 'CN=([^,]+)').Groups[1].Value.Trim()
    }
  } catch { }

  $id = Resolve-ExeIdentity $path
  $level = 'unknown'
  if ($sigStatus -eq 'Valid') {
    $level = 'trusted'
  } elseif ($id.source -eq '命名推测') {
    $level = 'risky'
  }

  $low = $path.ToLower()
  try { if ($low.StartsWith($env:TEMP.ToLower())) { $reasons += '临时目录' } } catch { }
  if ($low.Contains('\downloads\')) { $reasons += '下载目录' }
  if ($null -ne $fi -and (($fi.Attributes -band [IO.FileAttributes]::Hidden) -ne 0)) { $reasons += '隐藏文件' }
  try {
    [void](Get-Item -LiteralPath $path -Stream Zone.Identifier -ErrorAction Stop)
    $reasons += '网络下载'
  } catch { }

  $clean = $null
  if (-not $Quick -and $level -ne 'trusted') {
    $clean = Test-DefenderClean $path
    if ($clean -eq $false) {
      $level = 'risky'
      $reasons = @('Defender 报警') + $reasons
    }
  }

  $text = ''
  if ($level -eq 'trusted') {
    if ([string]::IsNullOrWhiteSpace($publisher)) { $text = '可信 · 已签名' } else { $text = '可信 · ' + $publisher }
  } elseif ($level -eq 'unknown') {
    if ($clean -eq $true) { $text = '未签名 · 扫描无威胁' } else { $text = '未签名' }
  } else {
    $text = '来源未知'
    if ($clean -eq $true) { $text = $text + ' · 扫描无威胁' }
    if ($reasons.Count -gt 0) { $text = $text + ' · ' + ($reasons -join '、') }
  }

  $res = @{ level = $level; text = $text; pub = $publisher; reasons = $reasons }
  LogIt ('risk: ' + [IO.Path]::GetFileName($path) + ' level=' + $level + ' sig=' + $sigStatus + ' clean=' + $clean + ' [' + $text + ']')
  $script:riskCache[$key] = $res
  return $res
}

$script:dataDir = Join-Path $env:LOCALAPPDATA 'dsh-jade-tips'
$script:descFile = Join-Path $script:dataDir 'descriptions.json'
$script:queueFile = Join-Path $script:dataDir 'queue.txt'

$script:pendingSince = @{}
$script:descTimer = $null
$script:descTb = $null
$script:descPath = ''
$script:descStartTick = 0
$script:toastMode = $false
$script:utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Read-ExeDescCache([string]$path) {
  $key = $path.ToLower()
  $cache = $null
  try {
    if (Test-Path -LiteralPath $script:descFile) {
      $cache = Get-Content -LiteralPath $script:descFile -Raw -Encoding UTF8 | ConvertFrom-Json
    }
  } catch { }
  if ($null -ne $cache) {
    try {
      $entry = $cache.PSObject.Properties[$key]
      if ($null -ne $entry -and $null -ne $entry.Value) {
        $text = [string]$entry.Value.desc
        if (-not [string]::IsNullOrWhiteSpace($text)) {
          if ($text -eq '未知') { return @{ state = 'unknown'; desc = '未知' } }
          return @{ state = 'ok'; desc = $text }
        }
      }
    } catch { }
  }
  return $null
}

function Get-ExeDesc([string]$path) {
  $key = $path.ToLower()
  $hit = Read-ExeDescCache $path
  if ($null -ne $hit) { return $hit }
  try {
    if (-not (Test-Path -LiteralPath $script:dataDir)) { New-Item -ItemType Directory -Force -Path $script:dataDir | Out-Null }
    $already = $false
    if (Test-Path -LiteralPath $script:queueFile) {
      $queued = Get-Content -LiteralPath $script:queueFile -Raw -Encoding UTF8
      if ($queued -and $queued.Contains($path)) { $already = $true }
    }
    if (-not $already) {
      $id = Resolve-ExeIdentity $path
      [IO.File]::AppendAllText($script:queueFile, $path + "`t" + [string]$id.display + "`n", $script:utf8NoBom)
      $script:pendingSince[$key] = [DateTime]::UtcNow
      LogIt ('queued for lookup: ' + $path)
    }
  } catch { LogIt ('queue error: ' + $_.Exception.Message) }
  if ($script:pendingSince.ContainsKey($key)) {
    $waited = ([DateTime]::UtcNow - $script:pendingSince[$key]).TotalSeconds
    if ($waited -gt 90) {
      return @{ state = 'timeout'; desc = '未知' }
    }
  }
  return @{ state = 'pending'; desc = '' }
}

function Stop-DescWatch {
  if ($null -ne $script:descTimer) {
    $script:descTimer.Stop()
    $script:descTimer = $null
  }
  $script:descTb = $null
  $script:descPath = ''
}

function Start-DescWatch([string]$path, $tb) {
  Stop-DescWatch
  $script:descTb = $tb
  $script:descPath = $path
  $script:descStartTick = [Environment]::TickCount
  $timer = New-Object System.Windows.Threading.DispatcherTimer
  $timer.Interval = [TimeSpan]::FromMilliseconds(2000)
  $timer.Add_Tick({
    try {
      if ($null -eq $script:descTb) { Stop-DescWatch; return }
      $hit = Read-ExeDescCache $script:descPath
      if ($null -ne $hit -and $hit.state -eq 'ok') {
        $script:descTb.Text = [string]$hit.desc
        $script:descTb.Foreground = & $brush $script:cSub
        LogIt ('desc arrived: ' + $script:descPath)
        Stop-DescWatch
        return
      }
      if ($null -ne $hit -and $hit.state -eq 'unknown') {
        $script:descTb.Text = '未知 · 未能查明用途'
        $script:descTb.Foreground = & $brush $script:cMeta
        Stop-DescWatch
        return
      }
      if (([Environment]::TickCount - $script:descStartTick) -gt 90000) {
        $script:descTb.Text = '未知 · 查询超时'
        $script:descTb.Foreground = & $brush $script:cMeta
        Stop-DescWatch
      }
    } catch { LogIt ('desc watch error: ' + $_.Exception.Message) }
  })
  $timer.Start()
  $script:descTimer = $timer
}

function New-ExeBlock([string]$path) {
  $id = Resolve-ExeIdentity $path
  $row = New-Object System.Windows.Controls.StackPanel
  $row.Orientation = 'Horizontal'
  $ico = Get-PreviewImage $path 48 48 -Icon
  if ($null -ne $ico) {
    $ie = New-Object System.Windows.Controls.Image
    $ie.Source = $ico
    $ie.Width = 34
    $ie.Height = 34
    $ie.Stretch = 'Uniform'
    $ie.VerticalAlignment = 'Top'
    $ie.Margin = New-Object System.Windows.Thickness 0, 2, 12, 0
    [void]$row.Children.Add($ie)
  }
  $col = New-Object System.Windows.Controls.StackPanel
  $col.Orientation = 'Vertical'
  $maxTxt = $script:lineWidth - 60.0
  if ($maxTxt -lt 120) { $maxTxt = 120 }

  $t1 = New-Object System.Windows.Controls.TextBlock
  $t1.TextWrapping = 'Wrap'
  $t1.MaxWidth = $maxTxt
  $r1 = New-Object System.Windows.Documents.Run
  $r1.Text = [string]$id.display
  $r1.FontSize = 12.5
  $r1.Foreground = & $brush $script:cTitle
  [void]$t1.Inlines.Add($r1)
  $metaParts = @()
  if (-not [string]::IsNullOrWhiteSpace($id.version)) {
    $vShort = ([string]$id.version -split ' ')[0]
    $metaParts += ('v' + $vShort)
  }
  $tag = [string]$id.source
  if ($tag -eq '程序集' -or $tag -eq '仓库' -or $tag -eq '命名推测') { $metaParts += $tag }
  if ($metaParts.Count -gt 0) {
    $r2 = New-Object System.Windows.Documents.Run
    $r2.Text = '   ' + ($metaParts -join ' · ')
    $r2.FontSize = 10
    $r2.Foreground = & $brush $script:cMeta
    [void]$t1.Inlines.Add($r2)
  }
  [void]$col.Children.Add($t1)

  $d = Get-ExeDesc $path
  $t2 = New-Object System.Windows.Controls.TextBlock
  $t2.FontSize = 11.5
  $t2.TextWrapping = 'Wrap'
  $t2.MaxWidth = $maxTxt
  $t2.Margin = New-Object System.Windows.Thickness 0, 3, 0, 0
  if ($d.state -eq 'ok') {
    $t2.Text = [string]$d.desc
    $t2.Foreground = & $brush $script:cSub
  } elseif ($d.state -eq 'unknown') {
    $t2.Text = '未知 · 未能查明用途'
    $t2.Foreground = & $brush $script:cMeta
  } elseif ($d.state -eq 'timeout') {
    $t2.Text = '未知 · 查询超时'
    $t2.Foreground = & $brush $script:cMeta
  } else {
    $t2.Text = '正在查询用途…'
    $t2.Foreground = & $brush $script:cHint
    Start-DescWatch $path $t2
  }
  [void]$col.Children.Add($t2)

  $risk = Get-ExeRisk $path
  if ($null -ne $risk -and -not [string]::IsNullOrWhiteSpace($risk.text)) {
    $t3 = New-Object System.Windows.Controls.TextBlock
    $t3.Text = [string][char]0x25CF + ' ' + $risk.text
    $t3.FontSize = 10
    if ($risk.level -eq 'trusted') { $t3.Foreground = & $brush $script:cOk }
    elseif ($risk.level -eq 'risky') { $t3.Foreground = & $brush $script:cWarn }
    else { $t3.Foreground = & $brush $script:cMeta }
    $t3.TextWrapping = 'Wrap'
    $t3.MaxWidth = $maxTxt
    $t3.Margin = New-Object System.Windows.Thickness 0, 4, 0, 0
    [void]$col.Children.Add($t3)
  }
  [void]$row.Children.Add($col)
  return $row
}

function Get-FolderEntries([string]$path) {
  $entries = @()
  try {
    foreach ($p in [System.IO.Directory]::EnumerateFileSystemEntries($path)) {
      $entries += [pscustomobject]@{ Name = [IO.Path]::GetFileName($p); Dir = [IO.Directory]::Exists($p) }
      if ($entries.Count -ge 60) { break }
    }
  } catch { }
  return $entries
}

function Get-RecycleEntries {
  $entries = @()
  try {
    $rb = (New-Object -ComObject Shell.Application).Namespace(10)
    foreach ($it in $rb.Items()) {
      $entries += [pscustomobject]@{ Name = [string]$it.Name; Dir = [bool]$it.IsFolder }
      if ($entries.Count -ge 60) { break }
    }
  } catch { }
  return $entries
}

function Get-PreviewEntries([string]$path) {
  if ($path -match '645FF040') { return @{ list = @(Get-RecycleEntries) } }
  try {
    if (Test-Path -LiteralPath $path -PathType Container) { return @{ list = @(Get-FolderEntries $path) } }
  } catch { }
  return $null
}

function Ensure-PreviewMinWidth([double]$minWin) {
  $need = [Math]::Min($script:maxCardWidth + 36.0, $minWin)
  if ($need -gt ($script:cardWinW + 2.0)) {
    $script:cardWinW = $need
    $script:lineWidth = $need - 72.0
    $window.Width = $need
    Update-Layout
    LogIt ('preview width: ' + [math]::Round($need, 0))
  }
}

function Ensure-ListWidth($entries) {
  $maxW = 0.0
  foreach ($e in $entries) {
    $w = Text-Width ([string]$e.Name) 11.5 $false
    if ($w -gt $maxW) { $maxW = $w }
  }
  if ($maxW -le 0) { return }
  $needWin = [Math]::Min($script:maxCardWidth + 36.0, (2.0 * ($maxW + 22.0)) + 72.0)
  Ensure-PreviewMinWidth $needWin
}

function New-FolderCell($e) {
  $t = New-Object System.Windows.Controls.TextBlock
  $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Microsoft YaHei UI'
  $t.FontSize = 11.5
  $t.TextWrapping = 'Wrap'
  $mark = New-Object System.Windows.Documents.Run
  if ($e.Dir) { $mark.Text = [string][char]0x25B8 + ' ' } else { $mark.Text = [string][char]0x00B7 + ' ' }
  $mark.FontSize = 10
  $mark.Foreground = & $brush $script:cMeta
  [void]$t.Inlines.Add($mark)
  $nm = New-Object System.Windows.Documents.Run
  $nm.Text = [string]$e.Name
  if ($e.Dir) { $nm.Foreground = & $brush $script:cTitle } else { $nm.Foreground = & $brush $script:cSub }
  [void]$t.Inlines.Add($nm)
  return $t
}

function New-EntryListBlock($entries, [string]$emptyText) {
  if ($entries.Count -eq 0) {
    $t0 = New-Object System.Windows.Controls.TextBlock
    $t0.Text = $emptyText
    $t0.FontSize = 11.5
    $t0.Foreground = & $brush $script:cMeta
    return $t0
  }
  $dirs = @($entries | Where-Object { $_.Dir } | Sort-Object Name)
  $files = @($entries | Where-Object { -not $_.Dir } | Sort-Object Name)
  $ordered = @($dirs) + @($files)

  $half = ($script:lineWidth / 2.0) - 16.0
  $short = 0
  if ($half -gt 40) {
    foreach ($e in $ordered) {
      if ((Text-Width ([string]$e.Name) 11.5 $false) -le $half) { $short = $short + 1 }
    }
  }
  $cols = 1
  if ($ordered.Count -gt 0 -and $short -ge [Math]::Ceiling($ordered.Count * 0.65)) { $cols = 2 }
  $limit = 18
  if ($cols -eq 2) { $limit = 24 }
  $shown = @($ordered | Select-Object -First $limit)
  $hasMore = ($ordered.Count -gt $limit) -or ($entries.Count -ge 60)

  if ($cols -eq 2) {
    $ug = New-Object System.Windows.Controls.Primitives.UniformGrid
    $ug.Columns = 2
    foreach ($e in $shown) {
      $cell = New-FolderCell $e
      $cell.Margin = New-Object System.Windows.Thickness 0, 1, 12, 1
      [void]$ug.Children.Add($cell)
    }
    if ($hasMore) {
      $more = New-Object System.Windows.Controls.TextBlock
      $more.Text = [string][char]0x2026
      $more.FontSize = 11.5
      $more.Foreground = & $brush $script:cMeta
      [void]$ug.Children.Add($more)
    }
    LogIt ('list preview: cols=' + $cols + ' shown=' + $shown.Count + ' lineW=' + [math]::Round($script:lineWidth, 0) + ' short=' + $short + '/' + $ordered.Count)
    return $ug
  }

  $t = New-Object System.Windows.Controls.TextBlock
  $t.FontFamily = New-Object System.Windows.Media.FontFamily 'Microsoft YaHei UI'
  $t.FontSize = 11.5
  $t.TextWrapping = 'Wrap'
  $first = $true
  foreach ($e in $shown) {
    if (-not $first) { [void]$t.Inlines.Add((New-Object System.Windows.Documents.LineBreak)) }
    $first = $false
    $cell = New-FolderCell $e
    foreach ($inline in @($cell.Inlines)) { [void]$t.Inlines.Add($inline) }
  }
  if ($hasMore) {
    [void]$t.Inlines.Add((New-Object System.Windows.Documents.LineBreak))
    $more = New-Object System.Windows.Documents.Run
    $more.Text = [string][char]0x2026
    $more.Foreground = & $brush $script:cMeta
    [void]$t.Inlines.Add($more)
  }
  LogIt ('list preview: cols=' + $cols + ' shown=' + $shown.Count + ' lineW=' + [math]::Round($script:lineWidth, 0) + ' short=' + $short + '/' + $ordered.Count)
  return $t
}

function Build-PreviewElement([string]$path, $entries, [bool]$isList) {
  if ($isList) {
    if ($path -match '645FF040') { return (New-EntryListBlock $entries '空回收站') }
    return (New-EntryListBlock $entries '空文件夹')
  }
  $ext = [IO.Path]::GetExtension($path).ToLower()
  if ($ext -eq '.exe' -or $ext -eq '.com') { return (New-ExeBlock $path) }
  $textExt = @('.txt','.md','.json','.log','.csv','.xml','.yml','.yaml','.ini','.cfg','.js','.ts','.py','.ps1','.bat','.cmd','.cs','.java','.c','.h','.cpp','.hpp','.css','.html','.sql','.toml','.env')
  if ($textExt -contains $ext) {
    return (New-PreviewTextBlock (Read-PreviewText $path 12))
  }
  $img = Get-PreviewImage $path 320 180
  if ($null -eq $img -and ($ext -eq '.docx' -or $ext -eq '.odt')) {
    $raw = $null
    try {
      $raw = Get-OfficeText $path
      if ($null -eq $raw) { LogIt 'office text: null' } else { LogIt ('office text len=' + $raw.Length) }
    } catch { LogIt ('office text err: ' + $_.Exception.Message) }
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
      $lines = @($raw -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 } | Select-Object -First 8)
      if ($lines.Count -gt 0) { return (New-PreviewTextBlock $lines -Wrap) }
    }
  }
  if ($null -eq $img) { $img = Get-PreviewImage $path 64 64 -Icon }
  if ($null -eq $img) {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = '没有可用的预览'
    $t.FontSize = 11
    $t.Foreground = & $brush $script:cMeta
    return $t
  }
  $ie = New-Object System.Windows.Controls.Image
  $ie.Source = $img
  $ie.Stretch = 'Uniform'
  $ie.HorizontalAlignment = 'Left'
  if ($img.PixelWidth -eq $img.PixelHeight -and $img.PixelWidth -le 256) {
    $ie.MaxWidth = 110
    $ie.MaxHeight = 110
  } else {
    $ie.MaxWidth = 320
    $ie.MaxHeight = 180
  }
  return $ie
}

function Update-Layout {
  $w = $script:cardWinW
  if ($script:previewOn) { $w = [Math]::Max($w, 400.0) }
  $window.Width = $w
  $wa3 = [System.Windows.SystemParameters]::WorkArea
  $window.Left = $wa3.Left + (($wa3.Width - $w) / 2)
}



function Start-Marquee($tb, [double]$dist, [double]$travel) {
  try {
    $hold = 0.9
    $tt = New-Object System.Windows.Media.TranslateTransform
    $tb.RenderTransform = $tt
    $anim = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
    $anim.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
    $points = @(
      @(0.0, 0.0),
      @($hold, 0.0),
      @(($hold + $travel), (-$dist)),
      @(($hold * 2 + $travel), (-$dist)),
      @(($hold * 2 + $travel * 2), 0.0)
    )
    foreach ($pt in $points) {
      $kf = [System.Windows.Media.Animation.LinearDoubleKeyFrame]::new([double]$pt[1], [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromSeconds([double]$pt[0])))
      [void]$anim.KeyFrames.Add($kf)
    }
    $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $anim)
  } catch { }
}

function Add-PreviewBox {
  $srcPath = $script:lastCopyPath
  $found = $null
  try { $found = Get-PreviewEntries $srcPath } catch { }
  $entries = $null
  if ($null -ne $found) { $entries = @($found.list) }
  if ($null -ne $found) { Ensure-ListWidth $entries }
  elseif ($srcPath -match '\.(exe|com)$') { Ensure-PreviewMinWidth 430.0 }
  $el = Build-PreviewElement $srcPath $entries ($null -ne $found)
  $b = New-Object System.Windows.Controls.Border
  $b.Margin = New-Object System.Windows.Thickness 0, 8, 0, 0
  $b.ClipToBounds = $true
  $b.Child = $el
  [void]$panel.Children.Add($b)
  $script:previewBox = $b
  $script:previewOn = $true
}

function Toggle-Preview {
  if (-not $script:pinned) { return }
  if ($script:previewable -eq $false) { return }
  if ($script:previewOn) {
    if ($null -ne $script:currentCard) { Set-CardView $script:currentCard }
    Update-Hint
    Update-Layout
    return
  }
  Add-PreviewBox
  $window.MaxHeight = 520
  Update-Layout

  Update-Hint
  LogIt ('preview on: ' + $script:lastCopyPath)
}

function Toggle-Pin {
  $wasPreview = $script:previewOn
  $script:pinned = -not $script:pinned
  $h = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
  $ex = [JadeWin]::GetWindowLongPtr($h, -20).ToInt64()
  if ($script:pinned) {
    $ex = $ex -band (-bnot 0x00000020)
    if ($script:faded) { Exit-Fade }
  } else {
    $ex = $ex -bor 0x00000020
  }
  [void][JadeWin]::SetWindowLongPtr($h, -20, [IntPtr]$ex)
  $after = [JadeWin]::GetWindowLongPtr($h, -20).ToInt64()
  if ($null -ne $script:currentCard) { Set-CardView $script:currentCard }
  if ($wasPreview -and $script:pinned) { Add-PreviewBox }
  if ($null -ne $script:hintTb) {
    Update-Hint
  }
  Update-Layout
  LogIt ('pin=' + $script:pinned + ' hwnd=' + $h + ' ex=' + $ex + ' after=' + $after)
}

function Show-Bar {
  if (-not $script:shown) {
    $window.Show()
    $h = (New-Object System.Windows.Interop.WindowInteropHelper($window)).Handle
    $ex = [JadeWin]::GetWindowLongPtr($h, -20).ToInt64()
    $ex = $ex -bor 0x08000000 -bor 0x00000020 -bor 0x00000080
    [void][JadeWin]::SetWindowLongPtr($h, -20, [IntPtr]$ex)
    if ($script:cardOffscreen -or $window.Top -lt ($script:waTop - 40)) {
      $script:cardOffscreen = $false
      $window.Top = $script:waTop - 4
    }
    $script:shown = $true
    $script:faded = $false
    $window.Opacity = 1.0
    $border.Effect = $shadow
    $script:lastMoveAt = Get-Date
    $script:lastX = -1
    $script:lastY = -1
    if ($Acrylic) { Set-Acrylic $true }
    LogIt ('show: ' + $script:lastKey)
  }
  $window.Topmost = $true
}

function Hide-Bar {
  if ($script:toastOpen) { return }
  if ($script:pinned) { return }
  if ($script:shown) {
    $window.Hide()
    $script:shown = $false
    $script:faded = $false
    $window.Opacity = 1.0
    $border.Effect = $shadow
    $window.Topmost = $true
    LogIt 'hide'
  }
}

# ---------- explorer support ----------
$script:shellApp = $null
$script:explRoot = [IntPtr]::Zero

function Get-ExplorerFolder([IntPtr]$rootHwnd) {
  try {
    if ($null -eq $script:shellApp) { $script:shellApp = New-Object -ComObject Shell.Application }
    foreach ($w in $script:shellApp.Windows()) {
      try { if ([int]$w.HWND -eq [int]$rootHwnd) { return [string]$w.Document.Folder.Self.Path } } catch { }
    }
  } catch { }
  return $null
}

function Get-ExplorerTarget([int]$x, [int]$y) {
  try {
    $pt = New-Object System.Windows.Point -ArgumentList $x, $y
    $cur = [System.Windows.Automation.AutomationElement]::FromPoint($pt)
    for ($i = 0; $i -lt 10 -and $null -ne $cur; $i++) {
      if ($cur.Current.ControlType.ProgrammaticName -eq 'ControlType.ListItem') {
        $nm = [string]$cur.Current.Name
        if (-not [string]::IsNullOrEmpty($nm)) { return @{ Name = $nm } }
        return $null
      }
      $cur = [System.Windows.Automation.TreeWalker]::ControlViewWalker.GetParent($cur)
    }
  } catch { }
  return $null
}

function Resolve-ExplorerPath([IntPtr]$rootHwnd, [string]$name) {
  $folder = Get-ExplorerFolder $rootHwnd
  if ([string]::IsNullOrEmpty($folder)) { return $null }
  $full = Join-Path $folder $name
  if (Test-Path -LiteralPath $full) { return $full }
  try {
    $hit = Get-ChildItem -LiteralPath $folder -Force -ErrorAction Stop |
      Where-Object { $_.Name -eq $name -or $_.BaseName -eq $name } |
      Select-Object -First 1
    if ($null -ne $hit) { return $hit.FullName }
  } catch { }
  return $null
}

# ---------- in-process toast (command file) ----------
$script:toastWin = $null
$script:toastHold = $null
$script:shakeTimer = $null
$script:shakeSeq = @()
$script:shakeStep = 0
$script:shakeCenter = 0.0
$script:toastRestore = $null
$script:toastOpen = $false
$script:toastStartTick = 0
$script:savedCard = $null
$script:toastKey = ''
$script:currentCard = $null
$script:toastPayload = $null
$script:slideTimer = $null
$script:slideStep = 0
$script:slideFrom = 0.0
$script:slideTo = 0.0
$script:slideTotal = 12
$script:cardOffscreen = $false
$script:waTop = [System.Windows.SystemParameters]::WorkArea.Top
$script:toastTimer = $null
$script:lastToastTs = 0

function Slide-CardTo([double]$targetTop, [int]$ms) {
  try {
    $fromTop = $window.Top
    $total = [Math]::Max(6, [int]($ms / 16))
    $script:slideStep = 0
    $script:slideFrom = $fromTop
    $script:slideTo = $targetTop
    $script:slideTotal = $total
    if ($null -eq $script:slideTimer) {
      $script:slideTimer = New-Object System.Windows.Threading.DispatcherTimer
      $script:slideTimer.Interval = [TimeSpan]::FromMilliseconds(16)
      $script:slideTimer.Add_Tick({
        try {
          $script:slideStep = $script:slideStep + 1
          $p = [Math]::Min(1.0, $script:slideStep / [double]$script:slideTotal)
          $e = 1.0 - [Math]::Pow(1.0 - $p, 2)
          $window.Top = $script:slideFrom + ($script:slideTo - $script:slideFrom) * $e
          if ($script:slideStep -ge $script:slideTotal) { $script:slideTimer.Stop() }
        } catch { $script:slideTimer.Stop() }
      })
    }
    $script:slideTimer.Start()
    LogIt ('slide: ' + [int]$fromTop + ' -> ' + [int]$targetTop)
  } catch {
    LogIt ('slide error: ' + $_.Exception.Message)
  }
}

function Invoke-ToastCue([switch]$NoSound, [switch]$NoFlash) {
  try {
    if (-not $NoSound) {
      try { [System.Media.SystemSounds]::Asterisk.Play() } catch { }
    }
    if (-not $NoFlash) {
      try {
        $p = Get-Process 'DeepSeek Harness' -ErrorAction SilentlyContinue | Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
        if ($null -ne $p) { [JadeWin]::FlashTaskbar($p.MainWindowHandle); LogIt 'toast: taskbar flash' }
      } catch { }
    }
  } catch {
    LogIt ('cue error: ' + $_.Exception.Message)
  }
}

function Start-Shake {
  try {
    $script:shakeCenter = $window.Left
    # 前 5 个 0 = 约 225ms 等待滑入结束，然后左右抖三下
    $script:shakeSeq = @(0, 0, 0, 0, 0, -14, 14, -10, 10, -6, 6, 0)
    $script:shakeStep = 0
    if ($null -eq $script:shakeTimer) {
      $script:shakeTimer = New-Object System.Windows.Threading.DispatcherTimer
      $script:shakeTimer.Interval = [TimeSpan]::FromMilliseconds(45)
      $script:shakeTimer.Add_Tick({
        try {
          if ($null -eq $script:shakeTimer) { return }
          $script:shakeStep = $script:shakeStep + 1
          if ($script:shakeStep -ge $script:shakeSeq.Count) {
            $script:shakeTimer.Stop()
            $window.Left = $script:shakeCenter
            return
          }
          $window.Left = $script:shakeCenter + $script:shakeSeq[$script:shakeStep]
        } catch {
          if ($null -ne $script:shakeTimer) { $script:shakeTimer.Stop() }
        }
      })
    }
    $script:shakeTimer.Start()
    LogIt 'toast: shake'
  } catch {
    LogIt ('shake error: ' + $_.Exception.Message)
  }
}

function Hide-CardForToast {
  if (-not $script:shown) { return $false }
  $h = 0
  try { $h = $window.ActualHeight } catch { }
  if ($h -le 0) { $h = 140 }
  $script:cardOffscreen = $true
  Slide-CardTo ($script:waTop - $h - 24) 240
  return $true
}

function Restore-CardAfterToast {
  if (-not $script:cardOffscreen) { return }
  $script:cardOffscreen = $false
  if ($script:shown) {
    Slide-CardTo ($script:waTop - 4) 240
  } else {
    $window.Top = $script:waTop - 4
  }
}

function Close-ToastWindow {
  if ($null -ne $script:toastTimer) {
    try { $script:toastTimer.Stop() } catch { }
    $script:toastTimer = $null
  }
  if ($null -ne $script:toastWin) {
    try { $script:toastWin.Close() } catch { }
    $script:toastWin = $null
  }
}

function Close-ToastCard {
  try {
    if ($null -ne $script:toastHold) { try { $script:toastHold.Stop() } catch { }; $script:toastHold = $null }
    if ($null -ne $script:toastTimer) { try { $script:toastTimer.Stop() } catch { }; $script:toastTimer = $null }
    if (-not $script:toastOpen) { return }
    $script:toastOpen = $false
    $h = 0
    try { $h = $window.ActualHeight } catch { }
    if ($h -le 0) { $h = 140 }
    Slide-CardTo ($script:waTop - $h - 30) 160
    $rt = New-Object System.Windows.Threading.DispatcherTimer
    $rt.Interval = [TimeSpan]::FromMilliseconds(180)
    $script:toastRestore = $rt
    $rt.Add_Tick({
      try {
        if ($null -ne $script:toastRestore) { $script:toastRestore.Stop() }
        $sameTarget = ([string]$script:lastKey -eq [string]$script:toastKey)
        if ($script:pinned) { $sameTarget = $true }
        if ($null -ne $script:savedCard -and $script:shown -and $sameTarget) {
          $script:toastMode = $false
          Set-CardView $script:savedCard
          Slide-CardTo ($script:waTop - 4) 200
          LogIt 'toast: card restored'
        } else {
          Hide-Bar
          # 消息卡结束后不再等 500ms 驻留：把计时提前作废，下一次命中立刻出卡
          $script:since = (Get-Date).AddMilliseconds(-1 * ($DwellMs + 50))
          LogIt ('toast: hidden after toast (sameTarget=' + $sameTarget + ' key=[' + $script:lastKey + '])')
        }
      } catch {
        LogIt ('toast restore error: ' + $_.Exception.Message)
      }
    })
    $rt.Start()
  } catch {
    LogIt ('toast close error: ' + $_.Exception.Message)
  }
}

function Show-ToastCard([string]$title, [string]$body) {
  try {
    Close-ToastWindow
    if (-not $script:toastOpen) {
      $script:savedCard = $script:currentCard
      $script:toastKey = $script:lastKey
    }
    $script:toastOpen = $true
    $script:toastStartTick = [Environment]::TickCount
    $h = 0
    try { $h = $window.ActualHeight } catch { }
    if ($h -le 0) { $h = 140 }
    $script:toastPayload = @{ title = $title; body = $body }
    Slide-CardTo ($script:waTop - $h - 30) 160
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(180)
    $script:toastTimer = $t
    $t.Add_Tick({
      try {
        if ($null -ne $script:toastTimer) { $script:toastTimer.Stop() }
        if ($script:faded) { Exit-Fade }
        $script:toastMode = $true
        Set-CardView @{ title = $script:toastPayload.title; kind = ''; sub = ''; meta = $script:toastPayload.body; copy = '' }
        $script:toastMode = $false
        if (-not $script:shown) { Show-Bar }
        $window.Top = $script:waTop - 44
        Slide-CardTo ($script:waTop - 4) 200
        Invoke-ToastCue -NoSound:$NoSound -NoFlash:$NoFlash
        Start-Shake
        $ht = New-Object System.Windows.Threading.DispatcherTimer
        $ht.Interval = [TimeSpan]::FromMilliseconds($ToastMs)
        $script:toastHold = $ht
        $ht.Add_Tick({
          try {
            if ($null -ne $script:toastHold) { $script:toastHold.Stop() }
            Close-ToastCard
          } catch {
            LogIt ('toast hold error: ' + $_.Exception.Message)
          }
        })
        $ht.Start()
        LogIt ('toast shown: ' + $title + ' | ' + $body)
      } catch {
        LogIt ('toast swap error: ' + $_.Exception.Message)
      }
    })
    $t.Start()
  } catch {
    LogIt ('toast error: ' + $_.Exception.Message)
  }
}

function Poll-ToastFile {
  try {
    if (-not (Test-Path -LiteralPath $ToastFile)) { return }
    $raw = ''
    try { $raw = [IO.File]::ReadAllText($ToastFile) } catch { return }
    if ([string]::IsNullOrWhiteSpace($raw)) { return }
    $obj = $null
    try { $obj = $raw | ConvertFrom-Json } catch { return }
    if ($null -eq $obj) { return }
    $ts = 0
    try { $ts = [int64]$obj.ts } catch { }
    if ($ts -le $script:lastToastTs) { return }
    $script:lastToastTs = $ts
    $fgName = ''
    try { $fgName = [JadeWin]::ForegroundProcessName() } catch { }
    LogIt ('toast: foreground=[' + $fgName + ']')
    if ($fgName -eq 'DeepSeek Harness') {
      LogIt 'toast skipped: DSH is foreground'
      return
    }
    Hide-CardForToast | Out-Null
    Show-ToastCard ([string]$obj.title) ([string]$obj.body)
  } catch {
    LogIt ('toast poll error: ' + $_.Exception.Message)
  }
}

# ---------- poll loop ----------
$script:timer = New-Object System.Windows.Threading.DispatcherTimer
$script:timer.Interval = [TimeSpan]::FromMilliseconds($IntervalMs)

$script:n = 0
$tick = {
  try {
  $script:n = $script:n + 1

  if (($script:n % 10) -eq 0) {
    $valid = $false
    try { $valid = [JadeWin]::IsWindow($script:listHwnd) } catch { }
    if (-not $valid) {
      $nh = Find-DesktopList
      if ($nh -ne [IntPtr]::Zero) {
        $script:listHwnd = $nh
        LogIt ('desktop listview re-acquired: ' + $nh)
      }
    }
  }

  if (($script:n % 40) -eq 0) {
    try {
      $d = [System.Windows.Media.VisualTreeHelper]::GetDpi($window)
      if ($d.DpiScaleX -gt 0 -and [math]::Abs($d.DpiScaleX - $script:dpiScale) -gt 0.01) {
        $script:dpiScale = [double]$d.DpiScaleX
        LogIt ('dpi changed -> ' + $script:dpiScale)
        if ($script:shown) { Update-Layout }
      }
    } catch { }
  }

  try { if ([JadeWin]::ComboPressed()) { LogIt 'combo detected'; Copy-CurrentPath } } catch { LogIt ('combo error: ' + $_.Exception.Message) }
  try { if ($script:shown -and [JadeWin]::MiddlePressed()) { Toggle-Pin } } catch { }
  if (($script:n % 40) -eq 0) {
    LogIt ('tick ' + $script:n + ' shown=' + $script:shown + ' key=' + $script:lastKey + ' | ' + $script:dbg)
    if ($ParentPid -gt 0) {
      $alive = $null
      try { $alive = Get-Process -Id $ParentPid -ErrorAction SilentlyContinue } catch { }
      if ($null -eq $alive) { LogIt 'parent gone, exiting'; $app.Shutdown(); return }
    }
  }
  $pt = [JadeWin+POINT]::new()
  [void][JadeWin]::GetCursorPos([ref]$pt)
  $hwnd = [JadeWin]::WindowFromPoint($pt)
  $cls = ''
  try { $cls = [JadeWin]::Cls($hwnd) } catch { }

  $isDesktop = ($hwnd -eq $script:listHwnd) -or ($cls -eq 'SysListView32' -and $hwnd -eq $script:listHwnd) -or ($cls -eq 'Progman') -or ($cls -eq 'WorkerW') -or ($cls -eq 'SHELLDLL_DefView')
  $isExplorer = $false
  $explRoot = [IntPtr]::Zero
  if (-not $isDesktop) {
    try {
      $root = [JadeWin]::GetAncestor($hwnd, 2)
      if ([JadeWin]::Cls($root) -eq 'CabinetWClass') { $isExplorer = $true; $explRoot = $root }
    } catch { }
  }
  $script:dbg = 'xy=' + $pt.X + ',' + $pt.Y + ' hwnd=' + $hwnd + ' list=' + $script:listHwnd + ' cls=' + $cls + ' desk=' + $isDesktop + ' expl=' + $isExplorer

  if (-not $isDesktop -and -not $isExplorer) {
    if ($script:shown) {
      if (((Get-Date) - $script:goneAt).TotalMilliseconds -gt $HideMs) { Hide-Bar }
    }
    $script:lastKey = ''
    return
  }

  $name = $null; $rx = 0; $ry = 0; $rw = 0; $rh = 0
  $ok = $false
  $lx = $pt.X
  $ly = $pt.Y
  if ($CoordMode -eq 'scaled' -and $script:dpiScale -gt 0) {
    $lx = [int]($pt.X / $script:dpiScale)
    $ly = [int]($pt.Y / $script:dpiScale)
  }
  if ($isExplorer) {
    $script:explRoot = $explRoot
    $ex = Get-ExplorerTarget $lx $ly
    if ($null -ne $ex) { $name = $ex.Name; $ok = $true }
  } else {
    try { $ok = [JadeWin]::HitTest($script:listHwnd, $lx, $ly, [ref]$name, [ref]$rx, [ref]$ry, [ref]$rw, [ref]$rh) } catch { }
  }

  if (-not $ok -or [string]::IsNullOrEmpty($name) -or $name -eq '桌面') {
    $script:dbg = $script:dbg + ' ok=' + $ok + ' name=[' + $name + ']'
    if ($script:shown) {
      if (((Get-Date) - $script:goneAt).TotalMilliseconds -gt $HideMs) { Hide-Bar }
    }
    $script:lastKey = ''
    return
  }

  if ($name -ne $script:lastKey) {
    $script:lastKey = $name
    $script:since = Get-Date
    if ($script:shown) { Hide-Bar }
    $script:goneAt = Get-Date
    $script:goneAt = Get-Date
    return
  }

  $script:goneAt = Get-Date

  if ($script:toastOpen -and (([Environment]::TickCount - $script:toastStartTick)) -gt 15000) {
    LogIt 'toast: watchdog reset (state stuck)'
    $script:toastOpen = $false
  }
  if ($script:toastOpen) { return }
  if ($script:shown -and (-not $script:pinned)) {
    if (($pt.X -ne $script:lastX) -or ($pt.Y -ne $script:lastY)) {
      $script:lastX = $pt.X
      $script:lastY = $pt.Y
      $script:lastMoveAt = Get-Date
      if ($script:faded) { Exit-Fade }
    } elseif ((-not $script:faded) -and (((Get-Date) - $script:lastMoveAt).TotalMilliseconds -ge $FadeMs)) {
      Enter-Fade
      LogIt ('fade: idle ' + $FadeMs + 'ms')
    }
  }

  if (-not $script:shown -and ((Get-Date) - $script:since).TotalMilliseconds -ge $DwellMs) {
    try {
      $pn1 = $null; $pn2 = $null; $pa = 0; $pb = 0; $pc = 0; $pd = 0
      $h1 = [JadeWin]::HitTest($script:listHwnd, $pt.X, $pt.Y, [ref]$pn1, [ref]$pa, [ref]$pb, [ref]$pc, [ref]$pd)
      $h2 = [JadeWin]::HitTest($script:listHwnd, [int]($pt.X / $script:dpiScale), [int]($pt.Y / $script:dpiScale), [ref]$pn2, [ref]$pa, [ref]$pb, [ref]$pc, [ref]$pd)
      LogIt ('probe xy=' + $pt.X + ',' + $pt.Y + ' raw=[' + $pn1 + '] scaled=[' + $pn2 + ']')
    } catch { }
    $card = $null
    if ($isExplorer) {
      $fp = Resolve-ExplorerPath $script:explRoot $name
      if (-not [string]::IsNullOrEmpty($fp)) { $card = Build-Card $name $fp }
    } else {
      $card = Build-Card $name
    }
    if ($null -ne $card) {
      if ($script:shown) { Hide-Bar }
      Apply-AutoTheme
      Set-CardView $card
      Show-Bar
    }
  }
  } catch { LogIt ('tick error: ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptLineNumber) }
}

$script:timer.Add_Tick($tick)

if ($Toast) {
  $skip = $false
  if ($OnlyIfBackground) {
    $fg = ''
    try { $fg = [JadeWin]::ForegroundProcessName() } catch { }
    LogIt ('toast: foreground=' + $fg)
    if ($fg -eq 'DeepSeek Harness') { $skip = $true }
  }
  if ($skip) {
    LogIt 'toast: skipped (DSH is foreground)'
    try { $app.Shutdown() } catch { }
  } else {
    LogIt ('toast: ' + $ToastTitle + ' | ' + $ToastBody)
    $script:toastMode = $true
    $card = @{ title = $ToastTitle; kind = ''; sub = $ToastBody; meta = ''; copy = '' }
    Apply-AutoTheme
    Set-CardView $card
    Show-Bar
    $tt = New-Object System.Windows.Threading.DispatcherTimer
    $tt.Interval = [TimeSpan]::FromMilliseconds($ToastMs)
    $tt.Add_Tick({
      $tt.Stop()
      try { $script:window.Close() } catch { }
    })
    $tt.Start()
  }
} elseif ($ForceShow) {
  $card = $null
  if (-not [string]::IsNullOrEmpty($PreviewPath)) {
    $card = @{ title = [IO.Path]::GetFileName($PreviewPath); kind = '文件'; sub = $PreviewPath; meta = ''; copy = $PreviewPath }
  } else {
    $card = Build-Card $ForceName
  }
  if ($null -ne $card) {
    Apply-AutoTheme; Set-CardView $card; Show-Bar
    if ($ForcePin) {
      Toggle-Pin
      if ($ForcePreview) { Toggle-Preview }
    }
    if ($ForceFade) {
      $ft = New-Object System.Windows.Threading.DispatcherTimer
      $ft.Interval = [TimeSpan]::FromMilliseconds(1200)
      $ft.Add_Tick({ $ft.Stop(); Enter-Fade; LogIt 'force-fade done' })
      $ft.Start()
    }
  } else { LogIt ('ForceShow: no card for ' + $ForceName) }
} else {
  $script:timer.Start()
}

function Start-ToastPolling {
  if ([string]::IsNullOrEmpty($ToastFile)) { return }
  if (Test-Path -LiteralPath $ToastFile) {
    try {
      $pre = [IO.File]::ReadAllText($ToastFile) | ConvertFrom-Json
      if ($null -ne $pre) { $script:lastToastTs = [int64]$pre.ts }
    } catch { }
  }
  $script:toastPoll = New-Object System.Windows.Threading.DispatcherTimer
  $script:toastPoll.Interval = [TimeSpan]::FromMilliseconds(400)
  $script:toastPoll.Add_Tick({ Poll-ToastFile })
  $script:toastPoll.Start()
  LogIt ('toast file polling: ' + $ToastFile)
}

if (-not $Toast) { Start-ToastPolling }

LogIt 'ui ready'
try { $app.Run() } catch { LogIt ('app.Run failed: ' + $_.Exception.Message) }
