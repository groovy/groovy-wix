using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using Xunit;

namespace GroovyConsoleLauncher.Tests
{
    public class ProgramTests : IDisposable
    {
        private readonly string _tempRoot;

        public ProgramTests()
        {
            _tempRoot = Path.Combine(Path.GetTempPath(), "GroovyConsoleLauncherTests-" + Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(_tempRoot);
        }

        public void Dispose()
        {
            if (Directory.Exists(_tempRoot))
            {
                Directory.Delete(_tempRoot, recursive: true);
            }
        }

        [Theory]
        [InlineData("simple", "simple")]
        [InlineData("", "\"\"")]
        [InlineData("hello world", "\"hello world\"")]
        [InlineData("a&b", "\"a&b\"")]
        [InlineData("a(b)", "\"a(b)\"")]
        [InlineData("a<b|c>d^e@f", "\"a<b|c>d^e@f\"")]
        [InlineData("say \"hi\"", "\"say \\\"hi\\\"\"")]
        [InlineData("C:\\path with spaces\\", "\"C:\\path with spaces\\\\\"")]
        [InlineData("a\\\"b", "\"a\\\\\\\"b\"")]
        public void QuoteArgument_FormatsExpectedString(string input, string expected)
        {
            Assert.Equal(expected, Program.QuoteArgument(input));
        }

        [Fact]
        public void BuildCommandLine_QuotesBatchPathAndArguments()
        {
            string command = Program.BuildCommandLine(
                @"C:\Program Files (x86)\Groovy\bin\groovyConsole.bat",
                new[] { "-Dfoo=bar", @"C:\My Scripts\hello world.groovy" });

            Assert.Equal(
                "\"C:\\Program Files (x86)\\Groovy\\bin\\groovyConsole.bat\" -Dfoo=bar \"C:\\My Scripts\\hello world.groovy\"",
                command);
        }

        [Fact]
        public void AppendLine_IgnoresNullAndCapsAtMaxCapturedChars()
        {
            var buffer = new StringBuilder();
            var syncRoot = new object();

            Program.AppendLine(buffer, syncRoot, null);
            Assert.Equal(string.Empty, Program.GetCapturedText(buffer, syncRoot));

            Program.AppendLine(buffer, syncRoot, "first line");
            Program.AppendLine(buffer, syncRoot, new string('x', Program.MaxCapturedChars + 500));
            Program.AppendLine(buffer, syncRoot, "overflow line");

            string captured = Program.GetCapturedText(buffer, syncRoot);
            Assert.Equal(Program.MaxCapturedChars, captured.Length);
            Assert.StartsWith("first line", captured);
            Assert.DoesNotContain("overflow line", captured);
        }

        [Theory]
        [InlineData(0, 500, "ERROR: JAVA_HOME is not set", true)]
        [InlineData(0, 500, "error: something failed", true)]
        [InlineData(0, Program.QuickExitThresholdMs, "ERROR: late message", false)]
        [InlineData(0, 500, "Started successfully", false)]
        [InlineData(1, 500, "ERROR: non-zero exit", false)]
        public void IsQuickStartupError_EvaluatesThresholdAndOutput(int exitCode, long elapsedMs, string captured, bool expected)
        {
            Assert.Equal(expected, Program.IsQuickStartupError(exitCode, elapsedMs, captured));
        }

        [Fact]
        public void Run_WhenBatchFileMissing_ReportsErrorAndReturnsOne()
        {
            var errors = new List<string>();

            int exitCode = Program.Run(_tempRoot, Array.Empty<string>(), errors.Add);

            Assert.Equal(1, exitCode);
            Assert.Single(errors);
            Assert.Contains("Could not find Groovy Console launcher script", errors[0]);
        }

        [Fact]
        public void Run_WithSpacesAndParenthesesInPath_PassesArgumentsAndSucceeds()
        {
            string baseDir = Path.Combine(_tempRoot, "Program Files (x86)", "Groovy");
            string binDir = Path.Combine(baseDir, "bin");
            Directory.CreateDirectory(binDir);

            string outputFile = Path.Combine(_tempRoot, "received-args.txt");
            File.WriteAllText(
                Path.Combine(binDir, "groovyConsole.bat"),
                "@echo off\r\n> \"" + outputFile + "\" echo %*\r\nexit /b 0\r\n");

            var errors = new List<string>();
            int exitCode = Program.Run(baseDir, new[] { "--flag", "hello world" }, errors.Add);

            Assert.Equal(0, exitCode);
            Assert.Empty(errors);
            string received = File.ReadAllText(outputFile).Trim();
            Assert.Contains("--flag", received);
            Assert.Contains("\"hello world\"", received);
        }

        [Fact]
        public void Run_WhenBatchFailsWithOutput_ReportsCapturedOutputAndExitCode()
        {
            string binDir = Path.Combine(_tempRoot, "bin");
            Directory.CreateDirectory(binDir);
            File.WriteAllText(
                Path.Combine(binDir, "groovyConsole.bat"),
                "@echo off\r\necho Failed to start JVM 1>&2\r\nexit /b 42\r\n");

            var errors = new List<string>();
            int exitCode = Program.Run(_tempRoot, Array.Empty<string>(), errors.Add);

            Assert.Equal(42, exitCode);
            Assert.Single(errors);
            Assert.Contains("Failed to start JVM", errors[0]);
        }

        [Fact]
        public void Run_WhenBatchFailsSilently_ReportsFallbackMessage()
        {
            string binDir = Path.Combine(_tempRoot, "bin");
            Directory.CreateDirectory(binDir);
            File.WriteAllText(
                Path.Combine(binDir, "groovyConsole.bat"),
                "@echo off\r\nexit /b 7\r\n");

            var errors = new List<string>();
            int exitCode = Program.Run(_tempRoot, Array.Empty<string>(), errors.Add);

            Assert.Equal(7, exitCode);
            Assert.Single(errors);
            Assert.Contains("exit code 7", errors[0]);
        }

        [Fact]
        public void Run_WhenBatchExitsZeroQuicklyWithErrorPrefix_ReportsErrorAndReturnsOne()
        {
            string binDir = Path.Combine(_tempRoot, "bin");
            Directory.CreateDirectory(binDir);
            File.WriteAllText(
                Path.Combine(binDir, "groovyConsole.bat"),
                "@echo off\r\necho ERROR: JAVA_HOME is set to an invalid directory\r\nexit /b 0\r\n");

            var errors = new List<string>();
            int exitCode = Program.Run(_tempRoot, Array.Empty<string>(), errors.Add);

            Assert.Equal(1, exitCode);
            Assert.Single(errors);
            Assert.Contains("ERROR: JAVA_HOME", errors[0]);
        }
    }
}
