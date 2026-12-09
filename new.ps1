# Makes a px project in <name>/, or in the current dir, named after its dir,
# with new.cmake from the same px release:
#   mkdir hello; cd hello; irm https://github.com/byBretema/px/releases/latest/download/new.ps1 | iex
# Options (`-h` lists them), through a script block:
#   & ([scriptblock]::Create((irm https://github.com/byBretema/px/releases/latest/download/new.ps1))) [<name>] [-f|--force] [-t|--tag <version>] [--repo <url>]
# new.sh is the Unix twin: keep both in step.
# The release job pins the URL below to its own release.
# In a script block: `return` ends it without closing the session that runs iex.
& {
  $ErrorActionPreference = 'Stop'

  $url = 'https://github.com/byBretema/px/releases/latest/download/new.cmake'

  $usage = @'
px new project: [<name>] [options]
  <name>             made in <name>/, which also names it and its lib
                     namespace (default: the current dir, by its name)
  -f, --force        go on in a dir that isn't empty, replacing files named
                     like the template's
  -t, --tag <ver>    px release to start from: 0.2.0 or v0.2.0 (default:
                     this script's release)
  --repo <url>       px repo to fetch it from (default: the upstream one)
  -h, --help         this help
'@

  $name = ''; $force = $false; $tag = ''; $repo = ''
  for ($i = 0; $i -lt $args.Count; $i++) {
    $arg = "$($args[$i])"
    switch -CaseSensitive ($arg) {
      { $_ -in '-f', '--force' } { $force = $true; break }
      { $_ -in '-t', '--tag', '--repo' } {
        if ($i + 1 -ge $args.Count) { Write-Host "px: $arg needs a value" -ForegroundColor Red; return }
        $i++
        if ($arg -eq '--repo') { $repo = "$($args[$i])" } else { $tag = "$($args[$i])" }
        break
      }
      { $_ -in '-h', '--help' } { Write-Host $usage; return }
      { $_ -like '-*' } { Write-Host "px: unknown option $arg" -ForegroundColor Red; Write-Host $usage; return }
      default {
        if ($name) { Write-Host "px: one name only, got '$name' and '$arg'" -ForegroundColor Red; return }
        $name = $arg
      }
    }
  }
  if ($tag -match '^[0-9]') { $tag = "v$tag" }

  foreach ($tool in 'cmake', 'git') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
      Write-Host "px: $tool not found; px needs CMake 3.28+ and git" -ForegroundColor Red
      return
    }
  }

  if ($name) {
    New-Item -ItemType Directory -Force $name | Out-Null
    Set-Location $name
  }

  # new.cmake refuses a non-empty dir without FORCE; ask here, as CMake can't.
  if (-not $force -and (Get-ChildItem -Force | Where-Object Name -ne '.git')) {
    try {
      $answer = Read-Host "px: $PWD isn't empty; files named like the template's will be replaced. Continue? [y/N]"
    } catch {
      Write-Host "px: no terminal to ask on; pass --force (the [scriptblock] form above)" -ForegroundColor Red
      return
    }
    if ($answer -notmatch '^[yY]') {
      Write-Host 'px: aborted'
      return
    }
    $force = $true
  }

  $cmakeArgs = @()
  if ($force) { $cmakeArgs += '-D', 'FORCE=ON' }
  if ($tag) { $cmakeArgs += '-D', "PX_GIT_TAG=$tag" }
  if ($repo) { $cmakeArgs += '-D', "PX_GIT_REPOSITORY=$repo" }

  $script = Join-Path ([IO.Path]::GetTempPath()) "px-new-$PID.cmake"
  try {
    Invoke-RestMethod -Uri $url -OutFile $script
    cmake @cmakeArgs -P $script
  } finally {
    Remove-Item -Force -ErrorAction SilentlyContinue $script
  }
} @args
