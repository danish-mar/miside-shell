// miside_app_bridge_win.cs - Windows offscreen app capture + input bridge for MiSide Shell
// Compile:
//   C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /optimize+ /out:project\bin\miside_app_bridge.exe tools\miside_app_bridge_win.cs

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.IO.MemoryMappedFiles;
using System.Net;
using System.Net.Sockets;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

namespace MisideAppBridge
{
    internal static class Native
    {
        public delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

        [StructLayout(LayoutKind.Sequential)]
        public struct RECT { public int Left, Top, Right, Bottom; }

        [StructLayout(LayoutKind.Sequential)]
        public struct POINT { public int X, Y; }

        [StructLayout(LayoutKind.Sequential)]
        public struct BITMAPINFOHEADER
        {
            public uint biSize;
            public int biWidth;
            public int biHeight;
            public ushort biPlanes;
            public ushort biBitCount;
            public uint biCompression;
            public uint biSizeImage;
            public int biXPelsPerMeter;
            public int biYPelsPerMeter;
            public uint biClrUsed;
            public uint biClrImportant;
        }

        [StructLayout(LayoutKind.Sequential)]
        public struct BITMAPINFO
        {
            public BITMAPINFOHEADER bmiHeader;
        }

        public const int GWL_STYLE = -16;
        public const int GWL_EXSTYLE = -20;
        public const long WS_EX_TOOLWINDOW = 0x00000080L;
        public const long WS_EX_NOACTIVATE = 0x08000000L;
        public const long WS_EX_LAYERED = 0x00080000L;
        public const long WS_EX_APPWINDOW = 0x00040000L;

        public const uint SWP_NOACTIVATE = 0x0010;
        public const uint SWP_SHOWWINDOW = 0x0040;
        public const uint SWP_NOSENDCHANGING = 0x0400;
        public static readonly IntPtr HWND_BOTTOM = new IntPtr(1);

        public const uint PW_RENDERFULLCONTENT = 0x00000002;
        public const uint SRCCOPY = 0x00CC0020;

        public const uint WM_MOUSEMOVE = 0x0200;
        public const uint WM_LBUTTONDOWN = 0x0201;
        public const uint WM_LBUTTONUP = 0x0202;
        public const uint WM_RBUTTONDOWN = 0x0204;
        public const uint WM_RBUTTONUP = 0x0205;
        public const uint WM_MBUTTONDOWN = 0x0207;
        public const uint WM_MBUTTONUP = 0x0208;
        public const uint WM_MOUSEWHEEL = 0x020A;
        public const uint WM_KEYDOWN = 0x0100;
        public const uint WM_KEYUP = 0x0101;
        public const uint WM_CHAR = 0x0102;
        public const uint WM_ACTIVATE = 0x0006;

        public const int MK_LBUTTON = 0x0001;
        public const int MK_RBUTTON = 0x0002;
        public const int MK_MBUTTON = 0x0010;

        [DllImport("user32.dll")] public static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern int GetWindowTextLength(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
        [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
        [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);
        [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr hWnd, ref POINT lpPoint);
        [DllImport("user32.dll")] public static extern IntPtr ChildWindowFromPointEx(IntPtr hwndParent, POINT pt, uint flags);
        [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr hWnd, uint uCmd);
        [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
        [DllImport("user32.dll", EntryPoint = "GetWindowLongPtrW")] public static extern IntPtr GetWindowLongPtr(IntPtr hWnd, int nIndex);
        [DllImport("user32.dll", EntryPoint = "SetWindowLongPtrW")] public static extern IntPtr SetWindowLongPtr(IntPtr hWnd, int nIndex, IntPtr dwNewLong);
        [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr hWnd, IntPtr hdcBlt, uint nFlags);
        [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hWnd);
        [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
        [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
        [DllImport("user32.dll")] public static extern uint MapVirtualKey(uint uCode, uint uMapType);
        [DllImport("user32.dll")] public static extern short VkKeyScan(char ch);
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();

        [DllImport("gdi32.dll")] public static extern IntPtr CreateCompatibleDC(IntPtr hdc);
        [DllImport("gdi32.dll")] public static extern bool DeleteDC(IntPtr hdc);
        [DllImport("gdi32.dll")] public static extern IntPtr CreateDIBSection(IntPtr hdc, [In] ref BITMAPINFO pbmi, uint iUsage, out IntPtr ppvBits, IntPtr hSection, uint dwOffset);
        [DllImport("gdi32.dll")] public static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);
        [DllImport("gdi32.dll")] public static extern bool DeleteObject(IntPtr hObject);
    }

    internal static class Program
    {
        private const uint MAGIC_MISD = 0x4D495344u;
        private static volatile bool _running = true;
        private static int _width = 960;
        private static int _height = 720;
        private static int _mouseButtons = 0;
        private static int _lastX = 0;
        private static int _lastY = 0;

        private static int Main(string[] args)
        {
            Native.SetProcessDPIAware();

            // Helper mode: extract exe icon to PNG:
            //   miside_app_bridge.exe --extract-icon <exe_path> <out_png>
            if (args.Length >= 3 && args[0] == "--extract-icon")
            {
                return ExtractIconPng(args[1], args[2]) ? 0 : 1;
            }

            // Bridge mode:
            //   miside_app_bridge.exe <disp_num> <width> <height> <shm_path> <port> -- <cmd> [args...]
            int sep = Array.IndexOf(args, "--");
            if (sep < 5 || sep + 1 >= args.Length)
            {
                Console.Error.WriteLine("Usage: miside_app_bridge <disp> <w> <h> <shm_path> <port> -- <cmd> [args...]");
                return 1;
            }

            int port;
            if (!int.TryParse(args[1], out _width) || !int.TryParse(args[2], out _height) || !int.TryParse(args[4], out port))
                return 1;
            string shmPath = args[3];
            if (_width < 64 || _height < 64 || port <= 0)
                return 1;

            string cmdExe = args[sep + 1];
            string cmdArgs = JoinArgs(args, sep + 2);

            string shmDir = Path.GetDirectoryName(shmPath);
            if (!string.IsNullOrEmpty(shmDir)) Directory.CreateDirectory(shmDir);

            long shmBytes = 16L + (long)_width * _height * 4L;
            FileStream shmFs = null;
            MemoryMappedFile mmf = null;
            MemoryMappedViewAccessor view = null;
            TcpListener listener = null;
            Process appProc = null;

            try
            {
                shmFs = new FileStream(shmPath, FileMode.Create, FileAccess.ReadWrite, FileShare.ReadWrite | FileShare.Delete);
                shmFs.SetLength(shmBytes);
                mmf = MemoryMappedFile.CreateFromFile(shmFs, null, shmBytes, MemoryMappedFileAccess.ReadWrite, null, HandleInheritability.None, false);
                view = mmf.CreateViewAccessor(0, shmBytes, MemoryMappedFileAccess.ReadWrite);
                view.Write(0, MAGIC_MISD);
                view.Write(4, 0u);
                view.Write(8, (uint)_width);
                view.Write(12, (uint)_height);

                listener = new TcpListener(IPAddress.Loopback, port);
                listener.Start(4);

                var preHwnds = SnapshotVisibleHwnds();

                var psi = new ProcessStartInfo
                {
                    FileName = cmdExe,
                    Arguments = cmdArgs,
                    UseShellExecute = false,
                    WindowStyle = ProcessWindowStyle.Normal
                };
                try
                {
                    appProc = Process.Start(psi);
                }
                catch (Exception ex)
                {
                    Console.Error.WriteLine("Process.Start failed: " + ex.Message);
                    return 2;
                }
                if (appProc == null)
                    return 2;

                string targetProcName = Path.GetFileNameWithoutExtension(cmdExe).ToLowerInvariant();
                IntPtr activeWin = IntPtr.Zero;
                byte[] rgbaBuf = new byte[_width * _height * 4];
                byte[] bgraBuf = new byte[_width * _height * 4];

                IntPtr screenDc = Native.GetDC(IntPtr.Zero);
                IntPtr memDc = Native.CreateCompatibleDC(screenDc);
                var bmi = new Native.BITMAPINFO();
                bmi.bmiHeader.biSize = (uint)Marshal.SizeOf(typeof(Native.BITMAPINFOHEADER));
                bmi.bmiHeader.biWidth = _width;
                bmi.bmiHeader.biHeight = -_height; // top-down
                bmi.bmiHeader.biPlanes = 1;
                bmi.bmiHeader.biBitCount = 32;
                bmi.bmiHeader.biCompression = 0; // BI_RGB

                IntPtr dibBits;
                IntPtr dibBmp = Native.CreateDIBSection(screenDc, ref bmi, 0, out dibBits, IntPtr.Zero, 0);
                IntPtr oldBmp = Native.SelectObject(memDc, dibBmp);

                TcpClient client = null;
                NetworkStream netStream = null;
                var cmdAccum = new StringBuilder();
                byte[] rxTmp = new byte[4096];

                uint seq = 0;
                var sw = Stopwatch.StartNew();
                long lastCapMs = -100;
                long startMs = sw.ElapsedMilliseconds;
                bool everHadWindow = false;
                long windowLostMs = 0;

                while (_running)
                {
                    // Accept / poll TCP commands
                    if (client == null && listener.Pending())
                    {
                        client = listener.AcceptTcpClient();
                        client.NoDelay = true;
                        netStream = client.GetStream();
                    }
                    if (netStream != null)
                    {
                        try
                        {
                            while (client.Available > 0)
                            {
                                int nr = netStream.Read(rxTmp, 0, Math.Min(rxTmp.Length, client.Available));
                                if (nr <= 0) break;
                                cmdAccum.Append(Encoding.UTF8.GetString(rxTmp, 0, nr));
                            }
                            string s = cmdAccum.ToString();
                            int nl;
                            while ((nl = s.IndexOf('\n')) >= 0)
                            {
                                string line = s.Substring(0, nl).Trim();
                                s = s.Substring(nl + 1);
                                if (line.Length > 0)
                                    HandleCmd(activeWin, line);
                            }
                            cmdAccum.Clear();
                            cmdAccum.Append(s);
                        }
                        catch
                        {
                            try { client.Close(); } catch { }
                            client = null;
                            netStream = null;
                        }
                    }

                    // Discover / maintain target window
                    if (activeWin == IntPtr.Zero || !Native.IsWindow(activeWin) || !Native.IsWindowVisible(activeWin))
                    {
                        IntPtr found = FindTargetWindow(appProc.Id, targetProcName, preHwnds);
                        if (found != IntPtr.Zero)
                        {
                            activeWin = found;
                            everHadWindow = true;
                            windowLostMs = 0;
                            ConfigureEmbeddedWindow(activeWin);
                        }
                        else if (everHadWindow)
                        {
                            if (windowLostMs == 0) windowLostMs = sw.ElapsedMilliseconds;
                            if (sw.ElapsedMilliseconds - windowLostMs > 1200)
                                break;
                        }
                        else if (appProc.HasExited && sw.ElapsedMilliseconds - startMs > 4000)
                        {
                            // Launcher exited without leaving a visible window
                            IntPtr retry = FindTargetWindow(-1, targetProcName, preHwnds);
                            if (retry != IntPtr.Zero)
                            {
                                activeWin = retry;
                                everHadWindow = true;
                                ConfigureEmbeddedWindow(activeWin);
                            }
                            else
                            {
                                break;
                            }
                        }
                    }
                    else
                    {
                        KeepWindowSizedAndBottom(activeWin);
                    }

                    // Capture at ~30 FPS
                    long nowMs = sw.ElapsedMilliseconds;
                    if (activeWin != IntPtr.Zero && nowMs - lastCapMs >= 33)
                    {
                        lastCapMs = nowMs;
                        if (Native.PrintWindow(activeWin, memDc, Native.PW_RENDERFULLCONTENT))
                        {
                            Marshal.Copy(dibBits, bgraBuf, 0, bgraBuf.Length);
                            ConvertBgraToRgbaOpaque(bgraBuf, rgbaBuf);
                            view.WriteArray(16, rgbaBuf, 0, rgbaBuf.Length);
                            seq++;
                            view.Write(4, seq);
                        }
                    }

                    Thread.Sleep(8);
                }

                Native.SelectObject(memDc, oldBmp);
                Native.DeleteObject(dibBmp);
                Native.DeleteDC(memDc);
                Native.ReleaseDC(IntPtr.Zero, screenDc);

                try { if (client != null) client.Close(); } catch { }
                try
                {
                    if (activeWin != IntPtr.Zero && Native.IsWindow(activeWin))
                    {
                        uint wpid;
                        Native.GetWindowThreadProcessId(activeWin, out wpid);
                        if (wpid != 0)
                        {
                            try { Process.GetProcessById((int)wpid).Kill(); } catch { }
                        }
                    }
                }
                catch { }
                try { if (appProc != null && !appProc.HasExited) appProc.Kill(); } catch { }
            }
            finally
            {
                try { if (listener != null) listener.Stop(); } catch { }
                try { if (view != null) view.Dispose(); } catch { }
                try { if (mmf != null) mmf.Dispose(); } catch { }
                try { if (shmFs != null) shmFs.Dispose(); } catch { }
                try { if (File.Exists(shmPath)) File.Delete(shmPath); } catch { }
            }
            return 0;
        }

        private static bool ExtractIconPng(string exePath, string outPng)
        {
            try
            {
                if (!File.Exists(exePath)) return false;
                using (Icon ico = Icon.ExtractAssociatedIcon(exePath))
                {
                    if (ico == null) return false;
                    string dir = Path.GetDirectoryName(outPng);
                    if (!string.IsNullOrEmpty(dir)) Directory.CreateDirectory(dir);
                    using (Bitmap bmp = ico.ToBitmap())
                    {
                        bmp.Save(outPng, ImageFormat.Png);
                    }
                    return File.Exists(outPng);
                }
            }
            catch { return false; }
        }

        private static string JoinArgs(string[] args, int startIdx)
        {
            var sb = new StringBuilder();
            for (int i = startIdx; i < args.Length; i++)
            {
                if (i > startIdx) sb.Append(' ');
                string a = args[i];
                if (a.Length == 0 || a.IndexOfAny(new[] { ' ', '\t', '"' }) >= 0)
                    sb.Append('"').Append(a.Replace("\"", "\\\"")).Append('"');
                else
                    sb.Append(a);
            }
            return sb.ToString();
        }

        private static HashSet<IntPtr> SnapshotVisibleHwnds()
        {
            var set = new HashSet<IntPtr>();
            Native.EnumWindows((h, lp) =>
            {
                if (Native.IsWindowVisible(h)) set.Add(h);
                return true;
            }, IntPtr.Zero);
            return set;
        }

        private static IntPtr FindTargetWindow(int rootPid, string procNameHint, HashSet<IntPtr> preExisting)
        {
            IntPtr pidMatch = IntPtr.Zero;
            IntPtr nameMatch = IntPtr.Zero;

            Native.EnumWindows((h, lp) =>
            {
                if (!Native.IsWindowVisible(h)) return true;
                Native.RECT r;
                if (!Native.GetWindowRect(h, out r) || (r.Right - r.Left) < 80 || (r.Bottom - r.Top) < 80)
                    return true;
                if (Native.GetWindowTextLength(h) == 0 && preExisting.Contains(h))
                    return true;

                uint pid;
                Native.GetWindowThreadProcessId(h, out pid);
                if (rootPid > 0 && (int)pid == rootPid)
                {
                    pidMatch = h;
                    return false;
                }

                if (!preExisting.Contains(h))
                {
                    try
                    {
                        string pname = Process.GetProcessById((int)pid).ProcessName.ToLowerInvariant();
                        if (pname == procNameHint ||
                            (procNameHint == "wt" && pname == "windowsterminal") ||
                            (procNameHint == "code" && pname == "code") ||
                            (procNameHint == "powershell" && (pname == "powershell" || pname == "conhost" || pname == "windowsterminal")) ||
                            (procNameHint == "cmd" && (pname == "cmd" || pname == "conhost" || pname == "windowsterminal")))
                        {
                            nameMatch = h;
                        }
                    }
                    catch { }
                }
                return true;
            }, IntPtr.Zero);

            return pidMatch != IntPtr.Zero ? pidMatch : nameMatch;
        }

        private static void ConfigureEmbeddedWindow(IntPtr hwnd)
        {
            long ex = Native.GetWindowLongPtr(hwnd, Native.GWL_EXSTYLE).ToInt64();
            ex |= Native.WS_EX_TOOLWINDOW | Native.WS_EX_NOACTIVATE;
            ex &= ~Native.WS_EX_APPWINDOW;
            Native.SetWindowLongPtr(hwnd, Native.GWL_EXSTYLE, new IntPtr(ex));
            Native.SetWindowPos(hwnd, Native.HWND_BOTTOM, 0, 0, _width, _height,
                Native.SWP_NOACTIVATE | Native.SWP_SHOWWINDOW | Native.SWP_NOSENDCHANGING);
        }

        private static void KeepWindowSizedAndBottom(IntPtr hwnd)
        {
            Native.RECT r;
            if (Native.GetWindowRect(hwnd, out r))
            {
                if (r.Left != 0 || r.Top != 0 || (r.Right - r.Left) != _width || (r.Bottom - r.Top) != _height)
                {
                    Native.SetWindowPos(hwnd, Native.HWND_BOTTOM, 0, 0, _width, _height,
                        Native.SWP_NOACTIVATE | Native.SWP_NOSENDCHANGING);
                }
            }
        }

        private static void ConvertBgraToRgbaOpaque(byte[] bgra, byte[] rgba)
        {
            int len = bgra.Length;
            for (int i = 0; i < len; i += 4)
            {
                rgba[i + 0] = bgra[i + 2]; // R
                rgba[i + 1] = bgra[i + 1]; // G
                rgba[i + 2] = bgra[i + 0]; // B
                rgba[i + 3] = 255;         // A
            }
        }

        private static IntPtr ResolveTargetChild(IntPtr rootHwnd, int x, int y, out int childX, out int childY)
        {
            var pt = new Native.POINT { X = x, Y = y };
            Native.ClientToScreen(rootHwnd, ref pt);
            IntPtr cur = rootHwnd;
            for (int depth = 0; depth < 6; depth++)
            {
                Native.POINT localPt = pt;
                Native.RECT cr;
                Native.GetWindowRect(cur, out cr);
                localPt.X = pt.X - cr.Left;
                localPt.Y = pt.Y - cr.Top;
                IntPtr child = Native.ChildWindowFromPointEx(cur, localPt, 0x0003); // skip invisible/disabled
                if (child == IntPtr.Zero || child == cur) break;
                cur = child;
            }
            Native.RECT targetRect;
            Native.GetWindowRect(cur, out targetRect);
            childX = pt.X - targetRect.Left;
            childY = pt.Y - targetRect.Top;
            return cur;
        }

        private static IntPtr MakeLParam(int lo, int hi)
        {
            return new IntPtr(((hi & 0xFFFF) << 16) | (lo & 0xFFFF));
        }

        private static void HandleCmd(IntPtr activeWin, string line)
        {
            if (line == "Q")
            {
                _running = false;
                return;
            }
            if (activeWin == IntPtr.Zero || !Native.IsWindow(activeWin))
                return;

            string[] parts = line.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
            if (parts.Length == 0) return;

            if (parts[0] == "M" && parts.Length >= 3)
            {
                int x, y;
                if (int.TryParse(parts[1], out x) && int.TryParse(parts[2], out y))
                {
                    _lastX = Math.Max(0, Math.Min(_width - 1, x));
                    _lastY = Math.Max(0, Math.Min(_height - 1, y));
                    int cx, cy;
                    IntPtr target = ResolveTargetChild(activeWin, _lastX, _lastY, out cx, out cy);
                    Native.PostMessage(target, Native.WM_MOUSEMOVE, new IntPtr(_mouseButtons), MakeLParam(cx, cy));
                }
            }
            else if (parts[0] == "B" && parts.Length >= 3)
            {
                int btn, downInt;
                if (int.TryParse(parts[1], out btn) && int.TryParse(parts[2], out downInt))
                {
                    bool down = downInt != 0;
                    int cx, cy;
                    IntPtr target = ResolveTargetChild(activeWin, _lastX, _lastY, out cx, out cy);
                    IntPtr lp = MakeLParam(cx, cy);

                    if (btn == 4 || btn == 5)
                    {
                        if (down)
                        {
                            int delta = (btn == 4) ? 120 : -120;
                            var spt = new Native.POINT { X = _lastX, Y = _lastY };
                            Native.ClientToScreen(activeWin, ref spt);
                            IntPtr wp = new IntPtr((delta << 16) | (_mouseButtons & 0xFFFF));
                            Native.PostMessage(target, Native.WM_MOUSEWHEEL, wp, MakeLParam(spt.X, spt.Y));
                        }
                        return;
                    }

                    int mk = (btn == 1) ? Native.MK_LBUTTON : (btn == 2) ? Native.MK_MBUTTON : Native.MK_RBUTTON;
                    if (down) _mouseButtons |= mk; else _mouseButtons &= ~mk;

                    uint msg = (btn == 1) ? (down ? Native.WM_LBUTTONDOWN : Native.WM_LBUTTONUP)
                             : (btn == 2) ? (down ? Native.WM_MBUTTONDOWN : Native.WM_MBUTTONUP)
                             : (down ? Native.WM_RBUTTONDOWN : Native.WM_RBUTTONUP);
                    Native.PostMessage(target, msg, new IntPtr(_mouseButtons), lp);
                }
            }
            else if (parts[0] == "K" && parts.Length >= 3)
            {
                uint ks;
                int downInt;
                if (uint.TryParse(parts[1], System.Globalization.NumberStyles.HexNumber, null, out ks) &&
                    int.TryParse(parts[2], out downInt))
                {
                    bool down = downInt != 0;
                    int cx, cy;
                    IntPtr target = ResolveTargetChild(activeWin, _lastX, _lastY, out cx, out cy);
                    int vk = X11KeysymToVk(ks);
                    if (vk != 0)
                    {
                        uint scan = Native.MapVirtualKey((uint)vk, 0);
                        uint lparam = 1u | (scan << 16) | (down ? 0u : 0xC0000000u);
                        Native.PostMessage(target, down ? Native.WM_KEYDOWN : Native.WM_KEYUP, new IntPtr(vk), new IntPtr(unchecked((int)lparam)));
                    }
                    if (down && ks >= 0x20 && ks <= 0x7E)
                    {
                        Native.PostMessage(target, Native.WM_CHAR, new IntPtr((int)ks), new IntPtr(1));
                    }
                    else if (down && ks == 0xFF0D)
                    {
                        Native.PostMessage(target, Native.WM_CHAR, new IntPtr(13), new IntPtr(1));
                    }
                }
            }
        }

        private static int X11KeysymToVk(uint ks)
        {
            if (ks >= 0x0061 && ks <= 0x007A) return (int)('A' + (ks - 0x0061)); // a-z
            if (ks >= 0x0041 && ks <= 0x005A) return (int)ks;                     // A-Z
            if (ks >= 0x0030 && ks <= 0x0039) return (int)ks;                     // 0-9
            if (ks >= 0xFFBE && ks <= 0xFFC9) return 0x70 + (int)(ks - 0xFFBE);   // F1-F12
            if (ks >= 0x20 && ks <= 0x7E)
            {
                short v = Native.VkKeyScan((char)ks);
                if (v != -1) return v & 0xFF;
            }
            switch (ks)
            {
                case 0xFF0D: return 0x0D; // VK_RETURN
                case 0xFF08: return 0x08; // VK_BACK
                case 0xFF09: return 0x09; // VK_TAB
                case 0xFF1B: return 0x1B; // VK_ESCAPE
                case 0xFFFF: return 0x2E; // VK_DELETE
                case 0xFF63: return 0x2D; // VK_INSERT
                case 0xFF50: return 0x24; // VK_HOME
                case 0xFF57: return 0x23; // VK_END
                case 0xFF55: return 0x21; // VK_PRIOR (PageUp)
                case 0xFF56: return 0x22; // VK_NEXT (PageDown)
                case 0xFF51: return 0x25; // VK_LEFT
                case 0xFF52: return 0x26; // VK_UP
                case 0xFF53: return 0x27; // VK_RIGHT
                case 0xFF54: return 0x28; // VK_DOWN
                case 0xFFE1: return 0x10; // VK_SHIFT
                case 0xFFE3: return 0x11; // VK_CONTROL
                case 0xFFE9: return 0x12; // VK_MENU
                case 0xFFEB: return 0x5B; // VK_LWIN
                case 0xFFE5: return 0x14; // VK_CAPITAL
                default: return 0;
            }
        }
    }
}
