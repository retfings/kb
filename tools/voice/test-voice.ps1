# Smoke test for kb-voice: synthesize a Chinese phrase with the built-in Huihui
# TTS voice and feed the WAV back through the SAPI recognizer (no microphone).
$ErrorActionPreference = "Stop"
$Here = $PSScriptRoot
$exe = Join-Path $Here "bin\kb-voice.exe"
if (-not (Test-Path -LiteralPath $exe)) {
  & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Here "build-voice.ps1")
}
Add-Type -AssemblyName System.Speech
$wav = Join-Path ([IO.Path]::GetTempPath()) ("kb-voice-test-" + [guid]::NewGuid().ToString("N") + ".wav")
try {
  $synth = New-Object System.Speech.Synthesis.SpeechSynthesizer
  try {
    $voice = $synth.GetInstalledVoices() | Where-Object { $_.VoiceInfo.Culture.Name -like "zh-*" } | Select-Object -First 1
    if (-not $voice) { throw "no Chinese TTS voice installed for the test" }
    $synth.SelectVoice($voice.VoiceInfo.Name)
    $synth.SetOutputToWaveFile($wav)
    $synth.Speak("向下滚动")
  } finally { $synth.Dispose() }
  $out = & $exe --wav $wav --once 2>&1 | Out-String
  if ($LASTEXITCODE -ne 0) { throw "kb-voice exited $LASTEXITCODE`n$out" }
  if ($out -notmatch '"type":"final"') { throw "no final recognition result`n$out" }
  if ($out -notmatch '向下滚动') { throw "final transcript did not contain 向下滚动`n$out" }
  Write-Host "OK: kb-voice recognized 向下滚动"
} finally {
  Remove-Item -LiteralPath $wav -Force -ErrorAction SilentlyContinue
}
