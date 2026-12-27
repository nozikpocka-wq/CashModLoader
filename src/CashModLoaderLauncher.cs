// Обёртка CashModLoader.exe: запускает CashModLoader.ps1 рядом с собой и передаёт перетащенные файлы/папки.
// Так перетаскивание на .exe работает надёжнее, чем на .cmd (cmd ломает пути с & и хвостовым "\").
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;

static class Program
{
    // Разбираем исходную командную строку сами: путь к папке от проводника заканчивается на "\",
    // и стандартный разбор .NET ("\" — экранированная кавычка) съедает кавычки у следующих аргументов.
    static List<string> ParseDropped(string commandLine)
    {
        List<string> result = new List<string>();
        int i = 0;
        while (i < commandLine.Length && char.IsWhiteSpace(commandLine[i])) i++;
        if (i < commandLine.Length && commandLine[i] == '"')
        {
            i++;
            while (i < commandLine.Length && commandLine[i] != '"') i++;
            i++;
        }
        else
        {
            while (i < commandLine.Length && !char.IsWhiteSpace(commandLine[i])) i++;
        }
        string rest = i < commandLine.Length ? commandLine.Substring(i) : "";
        foreach (Match m in Regex.Matches(rest, "\"([^\"]+)\"|(\\S+)"))
        {
            result.Add(m.Groups[1].Success ? m.Groups[1].Value : m.Groups[2].Value);
        }
        return result;
    }

    static string Quote(string arg)
    {
        return "\"" + arg.Replace("\"", "\\\"") + "\"";
    }

    static int Main(string[] args)
    {
        string exeDir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(exeDir, "CashModLoader.ps1");
        if (!File.Exists(script))
        {
            Console.WriteLine("Не найден CashModLoader.ps1 рядом с CashModLoader.exe: " + script);
            Pause();
            return 1;
        }

        List<string> cleaned = new List<string>();
        foreach (string raw in ParseDropped(Environment.CommandLine))
        {
            string s = raw.Trim().Trim('"').Trim();
            if (s.Length == 0) continue;
            bool isDriveRoot = s.Length <= 3 && s.Length >= 2 && s[1] == ':';
            if (!isDriveRoot) s = s.TrimEnd('\\', '/');
            if (s.Length > 0) cleaned.Add(s);
        }

        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File " + Quote(script);
        psi.UseShellExecute = false;
        psi.WorkingDirectory = exeDir;

        if (cleaned.Count > 0)
        {
            StringBuilder sb = new StringBuilder();
            foreach (string a in cleaned)
            {
                if (sb.Length > 0) sb.Append(' ');
                sb.Append(Quote(a));
            }
            psi.EnvironmentVariables["CASHMODLOADER_DROP"] = sb.ToString();
        }
        else
        {
            psi.EnvironmentVariables.Remove("CASHMODLOADER_DROP");
        }

        Process p = Process.Start(psi);
        p.WaitForExit();
        int code = p.ExitCode;
        if (code != 0)
        {
            Console.WriteLine();
            Console.WriteLine("[CashModLoader] Завершился с ошибкой, код " + code + ". Подробности: " + Path.Combine(exeDir, "loader.log"));
        }
        Pause();
        return code;
    }

    static void Pause()
    {
        if (Environment.GetEnvironmentVariable("CASHMODLOADER_NOPAUSE") == "1") return;
        Console.WriteLine();
        Console.WriteLine("Нажмите любую клавишу, чтобы закрыть окно...");
        try { Console.ReadKey(true); } catch { }
    }
}
