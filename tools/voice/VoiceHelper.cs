// kb-voice: local Windows speech input helper for kb (Klein Bottle).
//
// Uses the built-in Windows SAPI desktop speech recognizer (System.Speech) so
// voice stays local and offline. It speaks newline-delimited JSON on stdout
// and accepts JSON commands on stdin.
//
// Events:
//   {"type":"ready","engine":"sapi","culture":"zh-CN",...}
//   {"type":"state","listening":true}
//   {"type":"speech.start"}
//   {"type":"level","value":0..100}
//   {"type":"hypothesis","text":"...","confidence":0.12}
//   {"type":"final","text":"...","confidence":0.9,"grammar":"..."}
//   {"type":"error","message":"..."}
//
// Commands:
//   {"cmd":"start"} | {"cmd":"stop"} | {"cmd":"shutdown"} | {"cmd":"speak","text":"..."}
//
// Test helper: kb-voice.exe --wav FILE --once

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Speech.Recognition;
using System.Speech.Synthesis;
using System.Text;
using System.Threading;

namespace KbVoice {
  internal static class Program {
    static readonly object OutLock = new object();
    static SpeechRecognitionEngine engine;
    static SpeechSynthesizer synth;
    static bool listening = false;
    static bool speaking = false;
    static string wavPath = null;
    static bool once = false;
    static string preferredCulture = "zh-CN";
    static DateTime lastLevel = DateTime.MinValue;
    static string lastHyp = "";
    static DateTime lastHypTime = DateTime.MinValue;

    static string J(string s) {
      if (s == null) return "";
      StringBuilder b = new StringBuilder();
      for (int i = 0; i < s.Length; i++) {
        char c = s[i];
        switch (c) {
          case '"': b.Append("\\\""); break;
          case '\\': b.Append("\\\\"); break;
          case '\n': b.Append("\\n"); break;
          case '\r': b.Append("\\r"); break;
          case '\t': b.Append("\\t"); break;
          default:
            if (c < 32) b.Append("\\u").Append(((int)c).ToString("x4"));
            else b.Append(c);
            break;
        }
      }
      return b.ToString();
    }

    static void Emit(string line) {
      lock (OutLock) {
        Console.Out.Write(line);
        Console.Out.Write("\n");
        Console.Out.Flush();
      }
    }

    static void EmitError(string msg) {
      Emit("{\"type\":\"error\",\"message\":\"" + J(msg) + "\"}");
    }

    static double Num(double x) {
      return Math.Round(x, 3);
    }

    static RecognizerInfo PickRecognizer(string culture) {
      RecognizerInfo best = null;
      foreach (RecognizerInfo ri in SpeechRecognitionEngine.InstalledRecognizers()) {
        if (ri.Culture != null && ri.Culture.Name.Equals(culture, StringComparison.OrdinalIgnoreCase)) {
          return ri;
        }
        if (best == null) best = ri;
      }
      return best;
    }

    static void SetupEngine() {
      if (engine != null) return;
      RecognizerInfo ri = PickRecognizer(preferredCulture);
      if (ri == null) {
        throw new InvalidOperationException("no Windows SAPI speech recognizer is installed");
      }
      if (ri.Culture != null) preferredCulture = ri.Culture.Name;
      engine = new SpeechRecognitionEngine(ri);
      engine.LoadGrammar(new DictationGrammar());

      // High-confidence commands for the handful of control phrases that must
      // never be lost to low-confidence dictation results.
      string[] phrases = new string[] {
        "停止", "停", "暂停", "继续", "恢复", "取消", "确认", "确定",
        "向下滚动", "往下滚", "向上滚动", "往上滚", "滚动",
        "静音", "取消静音", "增大音量", "减小音量", "截图",
        "停止聆听", "开始聆听",
        "你好", "你好 kb", "嗨", "嗨 kb",
        "我现在是在哪个屏幕上面", "我现在在哪个屏幕上面", "我在哪个屏幕上面",
        "我现在在哪个屏幕", "我在哪个屏幕", "现在是什么屏幕",
        "我现在在哪个窗口", "我在哪个窗口", "现在是什么窗口",
        "当前窗口是什么", "当前是什么应用", "我现在在哪个应用",
        "这是什么界面", "现在是什么界面"
      };
      try {
        Choices choices = new Choices(phrases);
        GrammarBuilder gb = new GrammarBuilder(choices);
        gb.Culture = ri.Culture;
        Grammar cmd = new Grammar(gb);
        cmd.Name = "kb-commands";
        engine.LoadGrammar(cmd);
      } catch (Exception ex) {
        Emit("{\"type\":\"warn\",\"message\":\"" + J("command grammar: " + ex.Message) + "\"}");
      }

      engine.SpeechDetected += delegate(object sender, SpeechDetectedEventArgs e) {
        if (speaking) return;
        Emit("{\"type\":\"speech.start\"}");
      };
      engine.SpeechHypothesized += delegate(object sender, SpeechHypothesizedEventArgs e) {
        if (speaking || e.Result == null) return;
        string text = e.Result.Text ?? "";
        if (text.Length == 0) return;
        DateTime now = DateTime.UtcNow;
        if (text == lastHyp && (now - lastHypTime).TotalMilliseconds < 220) return;
        lastHyp = text;
        lastHypTime = now;
        Emit("{\"type\":\"hypothesis\",\"text\":\"" + J(text) + "\",\"confidence\":" +
             Num(e.Result.Confidence).ToString(CultureInfo.InvariantCulture) + "}");
      };
      engine.SpeechRecognized += delegate(object sender, SpeechRecognizedEventArgs e) {
        if (speaking || e.Result == null) return;
        string text = e.Result.Text ?? "";
        if (text.Length == 0) return;
        string grammar = e.Result.Grammar != null ? (e.Result.Grammar.Name ?? "") : "";
        Emit("{\"type\":\"final\",\"text\":\"" + J(text) + "\",\"confidence\":" +
             Num(e.Result.Confidence).ToString(CultureInfo.InvariantCulture) +
             ",\"grammar\":\"" + J(grammar) + "\"}");
        lastHyp = "";
      };
      engine.SpeechRecognitionRejected += delegate(object sender, SpeechRecognitionRejectedEventArgs e) {
        if (speaking) return;
        Emit("{\"type\":\"speech.rejected\"}");
      };
      engine.AudioLevelUpdated += delegate(object sender, AudioLevelUpdatedEventArgs e) {
        DateTime now = DateTime.UtcNow;
        if ((now - lastLevel).TotalMilliseconds < 60) return;
        lastLevel = now;
        int lvl = e.AudioLevel;
        if (lvl < 0) lvl = 0;
        if (lvl > 100) lvl = 100;
        Emit("{\"type\":\"level\",\"value\":" + lvl.ToString(CultureInfo.InvariantCulture) + "}");
      };
      engine.RecognizeCompleted += delegate(object sender, RecognizeCompletedEventArgs e) {
        listening = false;
        Emit("{\"type\":\"state\",\"listening\":false}");
        if (e.Error != null) {
          EmitError("recognition error: " + e.Error.Message);
        }
        if (once) {
          Emit("{\"type\":\"done\"}");
          Environment.Exit(0);
        }
      };
    }

    static void StartListening() {
      try {
        SetupEngine();
        if (listening) return;
        if (wavPath != null) {
          engine.SetInputToWaveFile(wavPath);
        } else {
          engine.SetInputToDefaultAudioDevice();
        }
        lastHyp = "";
        listening = true;
        engine.RecognizeAsync(RecognizeMode.Multiple);
        Emit("{\"type\":\"state\",\"listening\":true}");
      } catch (Exception ex) {
        listening = false;
        EmitError(ex.Message);
      }
    }

    static void StopListening() {
      try {
        if (engine != null && listening) {
          engine.RecognizeAsyncStop();
        }
      } catch (Exception ex) {
        EmitError("stop: " + ex.Message);
      }
      listening = false;
      Emit("{\"type\":\"state\",\"listening\":false}");
    }

    static void Speak(string text) {
      try {
        if (synth == null) {
          synth = new SpeechSynthesizer();
          synth.SetOutputToDefaultAudioDevice();
        }
        speaking = true;
        Emit("{\"type\":\"tts.start\",\"text\":\"" + J(text) + "\"}");
        synth.SpeakCompleted += delegate(object sender, SpeakCompletedEventArgs e) {
          speaking = false;
          Emit("{\"type\":\"tts.done\"}");
        };
        synth.SpeakAsyncCancelAll();
        synth.SpeakAsync(text);
      } catch (Exception ex) {
        speaking = false;
        EmitError("speak: " + ex.Message);
      }
    }

    static string ExtractString(string line, string key) {
      string pat = "\"" + key + "\"";
      int i = line.IndexOf(pat, StringComparison.Ordinal);
      if (i < 0) return null;
      i = line.IndexOf(':', i + pat.Length);
      if (i < 0) return null;
      i++;
      while (i < line.Length && char.IsWhiteSpace(line[i])) i++;
      if (i >= line.Length || line[i] != '"') return null;
      i++;
      StringBuilder b = new StringBuilder();
      while (i < line.Length) {
        char c = line[i++];
        if (c == '"') break;
        if (c == '\\' && i < line.Length) {
          char n = line[i++];
          if (n == 'n') b.Append('\n');
          else if (n == 'r') b.Append('\r');
          else if (n == 't') b.Append('\t');
          else if (n == 'u' && i + 4 <= line.Length) {
            try {
              b.Append((char)Convert.ToInt32(line.Substring(i, 4), 16));
              i += 4;
            } catch { }
          } else b.Append(n);
        } else b.Append(c);
      }
      return b.ToString();
    }

    static void HandleCommand(string line) {
      string cmd = ExtractString(line, "cmd");
      if (cmd == null) return;
      if (cmd == "start") {
        string mode = ExtractString(line, "mode");
        if (mode != null && mode == "ptt") { /* same engine, UI stops explicitly */ }
        string culture = ExtractString(line, "culture");
        if (culture != null && culture.Length > 0) preferredCulture = culture;
        StartListening();
      } else if (cmd == "stop") {
        StopListening();
      } else if (cmd == "speak") {
        string text = ExtractString(line, "text");
        if (!string.IsNullOrEmpty(text)) Speak(text);
      } else if (cmd == "shutdown") {
        try { if (engine != null) engine.Dispose(); } catch { }
        Environment.Exit(0);
      }
    }

    static void Main(string[] args) {
      Console.OutputEncoding = new UTF8Encoding(false);
      Console.InputEncoding = new UTF8Encoding(false);
      for (int i = 0; i < args.Length; i++) {
        if (args[i] == "--wav" && i + 1 < args.Length) { wavPath = args[++i]; }
        else if (args[i] == "--once") { once = true; }
        else if (args[i] == "--culture" && i + 1 < args.Length) { preferredCulture = args[++i]; }
      }
      // Test hooks: feed a WAV file through the same SAPI pipeline from the UI.
      string envWav = Environment.GetEnvironmentVariable("KB_VOICE_WAV");
      if (wavPath == null && !string.IsNullOrEmpty(envWav)) { wavPath = envWav; }
      if (Environment.GetEnvironmentVariable("KB_VOICE_ONCE") == "1") { once = true; }
      try {
        SetupEngine();
        string voices = "";
        try {
          SpeechSynthesizer s = new SpeechSynthesizer();
          List<string> names = new List<string>();
          foreach (InstalledVoice v in s.GetInstalledVoices()) names.Add(v.VoiceInfo.Name);
          s.Dispose();
          voices = string.Join(",", names.ToArray());
        } catch { }
        Emit("{\"type\":\"ready\",\"engine\":\"sapi\",\"culture\":\"" + J(preferredCulture) +
             "\",\"recognizer\":\"" + J(engine.RecognizerInfo.Name) + "\",\"voices\":\"" + J(voices) + "\"}");
      } catch (Exception ex) {
        EmitError(ex.Message);
        if (once) Environment.Exit(1);
      }

      if (once) {
        // Test mode: feed a WAV file through the same engine and exit when done.
        Thread.Sleep(80);
        StartListening();
        Thread.Sleep(20000);
        EmitError("wav recognition timed out");
        Environment.Exit(2);
      }

      string line;
      while ((line = Console.In.ReadLine()) != null) {
        if (line.Trim().Length == 0) continue;
        try { HandleCommand(line); }
        catch (Exception ex) { EmitError(ex.Message); }
      }
      try { if (engine != null) engine.Dispose(); } catch { }
    }
  }
}
