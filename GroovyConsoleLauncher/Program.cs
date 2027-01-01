using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

namespace GroovyConsoleLauncher
{
    internal static class Program
    {
        private const uint MbOk = 0x00000000;
        private const uint MbIconError = 0x00000010;
        internal const int MaxCapturedChars = 8192;
        internal const int QuickExitThresholdMs = 10000;

        [DllImport("user32.dll", CharSet = CharSet.Unicode)]
        private static extern int MessageBox(IntPtr hWnd, string text, string caption, uint type);

        [STAThread]
        private static int Main(string[] args)
        {
            return Run(AppDomain.CurrentDomain.BaseDirectory, args, ShowError);
        }

        internal static int Run(string baseDirectory, string[] args, Action<string> showError)
        {
            string batchPath = Path.Combine(baseDirectory, "bin", "groovyConsole.bat");
            if (!File.Exists(batchPath))
            {
                showError("Could not find Groovy Console launcher script:\n" + batchPath);
                return 1;
            }

            string cmdExe = Path.Combine(Environment.SystemDirectory, "cmd.exe");
            string command = BuildCommandLine(batchPath, args);

            // cmd.exe /c strips the outer quote pair when the path contains parentheses (e.g. Program Files (x86)).
            var startInfo = new ProcessStartInfo
            {
                FileName = cmdExe,
                Arguments = "/c \"" + command + "\"",
                UseShellExecute = false,
                CreateNoWindow = true,
                WindowStyle = ProcessWindowStyle.Hidden,
                RedirectStandardOutput = true,
                RedirectStandardError = true
            };

            var output = new StringBuilder();
            var outputLock = new object();
            var stopwatch = Stopwatch.StartNew();

            try
            {
                using (var process = new Process { StartInfo = startInfo })
                {
                    DataReceivedEventHandler capture = (sender, e) => AppendLine(output, outputLock, e.Data);
                    process.OutputDataReceived += capture;
                    process.ErrorDataReceived += capture;

                    process.Start();
                    process.BeginOutputReadLine();
                    process.BeginErrorReadLine();
                    process.WaitForExit();
                    stopwatch.Stop();

                    string captured = GetCapturedText(output, outputLock);
                    bool quickStartupError = IsQuickStartupError(process.ExitCode, stopwatch.ElapsedMilliseconds, captured);

                    if (process.ExitCode != 0 || quickStartupError)
                    {
                        string message = string.IsNullOrEmpty(captured)
                            ? "Groovy Console failed to start (exit code " + process.ExitCode + ")."
                            : captured;
                        showError(message);
                        return process.ExitCode != 0 ? process.ExitCode : 1;
                    }
                }
            }
            catch (Exception ex)
            {
                showError("Failed to launch Groovy Console:\n" + ex.Message);
                return 1;
            }

            return 0;
        }

        internal static bool IsQuickStartupError(int exitCode, long elapsedMilliseconds, string captured)
        {
            return exitCode == 0
                && elapsedMilliseconds < QuickExitThresholdMs
                && captured != null
                && captured.IndexOf("ERROR:", StringComparison.OrdinalIgnoreCase) >= 0;
        }

        internal static void AppendLine(StringBuilder buffer, object syncRoot, string line)
        {
            if (line == null)
            {
                return;
            }

            lock (syncRoot)
            {
                if (buffer.Length >= MaxCapturedChars)
                {
                    return;
                }

                if (buffer.Length > 0)
                {
                    buffer.AppendLine();
                }

                int remaining = MaxCapturedChars - buffer.Length;
                buffer.Append(line.Length <= remaining ? line : line.Substring(0, remaining));
            }
        }

        internal static string GetCapturedText(StringBuilder buffer, object syncRoot)
        {
            lock (syncRoot)
            {
                return buffer.ToString().Trim();
            }
        }

        private static void ShowError(string message)
        {
            MessageBox(IntPtr.Zero, message, "Groovy Console", MbOk | MbIconError);
        }

        internal static string BuildCommandLine(string batchPath, string[] args)
        {
            var sb = new StringBuilder();
            sb.Append('"').Append(batchPath).Append('"');

            foreach (string arg in args)
            {
                sb.Append(' ').Append(QuoteArgument(arg));
            }

            return sb.ToString();
        }

        internal static string QuoteArgument(string arg)
        {
            if (string.IsNullOrEmpty(arg))
            {
                return "\"\"";
            }

            bool needsQuotes = false;
            foreach (char c in arg)
            {
                if (char.IsWhiteSpace(c) || c == '"' || "&<>()@^|".IndexOf(c) >= 0)
                {
                    needsQuotes = true;
                    break;
                }
            }

            if (!needsQuotes)
            {
                return arg;
            }

            var sb = new StringBuilder();
            sb.Append('"');
            int backslashes = 0;

            foreach (char c in arg)
            {
                if (c == '\\')
                {
                    backslashes++;
                }
                else if (c == '"')
                {
                    sb.Append('\\', backslashes * 2 + 1);
                    sb.Append('"');
                    backslashes = 0;
                }
                else
                {
                    sb.Append('\\', backslashes);
                    sb.Append(c);
                    backslashes = 0;
                }
            }

            sb.Append('\\', backslashes * 2);
            sb.Append('"');
            return sb.ToString();
        }
    }
}
