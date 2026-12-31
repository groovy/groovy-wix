using System;
using System.Diagnostics;
using System.IO;
using System.Text;

namespace GroovyConsoleLauncher
{
    internal static class Program
    {
        [STAThread]
        private static int Main(string[] args)
        {
            string batchPath = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "bin", "groovyConsole.bat");
            if (!File.Exists(batchPath))
            {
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
                WindowStyle = ProcessWindowStyle.Hidden
            };

            Process.Start(startInfo);
            return 0;
        }

        private static string BuildCommandLine(string batchPath, string[] args)
        {
            var sb = new StringBuilder();
            sb.Append('"').Append(batchPath).Append('"');

            foreach (string arg in args)
            {
                sb.Append(' ').Append(QuoteArgument(arg));
            }

            return sb.ToString();
        }

        private static string QuoteArgument(string arg)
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
