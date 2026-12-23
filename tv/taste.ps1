# The start button: runs hidden from Windows start and waits for a key combination nobody types
# (Ctrl+Alt+Shift+F12, sent by Play/Pause on the remote). TV closed: starts it. TV open: tells it Play/Pause, as F9 does.
# Not F24: Flirc's keyboard only reports keys up to code 101, and Windows drops F24 (115).
# A script and not a program file, because Smart App Control blocks unsigned programs. setup.ps1 starts it.
param([string]$Mpv = 'C:\Program Files\MPV Player\mpv.exe', [string]$Key = 'Ctrl+Alt+Shift+F12')

Add-Type -ReferencedAssemblies System.Windows.Forms -TypeDefinition @'
using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

public static class Taste {
    // Same name as input-ipc-server in mpv.conf.
    const string Pipe = "zap-tv";
    const int WM_HOTKEY = 0x312, MOD_NOREPEAT = 0x4000;
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr window, int id, int modifiers, int key);
    [DllImport("user32.dll")] static extern int GetMessage(out Message message, IntPtr window, int min, int max);

    [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern int GetClassName(IntPtr window, System.Text.StringBuilder name, int max);
    [DllImport("user32.dll")] static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] static extern void keybd_event(byte key, byte scan, int flags, UIntPtr extra);

    // Search, start menu, notification area: all are this kind of window, the TV and normal programs are not.
    static bool SearchOpen() {
        var name = new System.Text.StringBuilder(64);
        GetClassName(GetForegroundWindow(), name, 64);
        return name.ToString() == "Windows.UI.Core.CoreWindow";
    }

    // Windows search and the start menu cover even a fullscreen window and take its keys, and Windows does not let
    // the TV take the focus from them. So close them with Esc, but only while they are in front: Esc quits the TV.
    static void CloseSearch() {
        for (int i = 0; i < 5 && SearchOpen(); i++) { // the first Esc may only clear the typed text
            // With Ctrl and Shift still down, Esc would open the task manager.
            for (int j = 0; j < 100 && (GetAsyncKeyState(0x10) < 0 || GetAsyncKeyState(0x11) < 0 || GetAsyncKeyState(0x12) < 0); j++) Thread.Sleep(20);
            if (!SearchOpen()) return;
            keybd_event(0x1B, 0, 0, UIntPtr.Zero);
            keybd_event(0x1B, 0, 2, UIntPtr.Zero);
            Thread.Sleep(400);
        }
    }

    // keyName: a key with optional modifiers, like Ctrl+Alt+Shift+F12
    public static int Run(string mpv, string folder, string keyName) {
        int modifiers = MOD_NOREPEAT;
        Keys key = Keys.None;
        foreach (string part in keyName.Split('+')) {
            switch (part.Trim().ToLowerInvariant()) {
                case "alt": modifiers |= 1; break;
                case "ctrl": modifiers |= 2; break;
                case "shift": modifiers |= 4; break;
                case "win": modifiers |= 8; break;
                default: key = (Keys)Enum.Parse(typeof(Keys), part.Trim(), true); break;
            }
        }
        bool first;
        // Only one: a second start (setup again, a new login) ends at once.
        using (new Mutex(true, @"Local\zap-tv-taste", out first)) {
            if (!first) return 0;
            if (!RegisterHotKey(IntPtr.Zero, 1, modifiers, (int)key)) return 1;
            Message message;
            while (GetMessage(out message, IntPtr.Zero, 0, 0) > 0) {
                if (message.Msg == WM_HOTKEY) Press(mpv, folder);
            }
        }
        return 0;
    }

    static void Press(string mpv, string folder) {
        CloseSearch();
        try {
            using (var pipe = new NamedPipeClientStream(".", Pipe, PipeDirection.Out)) {
                pipe.Connect(500);
                var line = System.Text.Encoding.UTF8.GetBytes("script-binding tv/power\n");
                pipe.Write(line, 0, line.Length);
                return;
            }
        } catch (TimeoutException) {
        } catch (IOException) {
        }
        // No TV is listening (closed, or still starting): start one. tv.lua replaces any older one.
        Process.Start(new ProcessStartInfo(mpv, "\"--config-dir=" + folder + "\"") {
            WorkingDirectory = folder, UseShellExecute = false
        });
    }
}
'@
exit [Taste]::Run($Mpv, $PSScriptRoot, $Key)
