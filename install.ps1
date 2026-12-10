# Installs px, the command line (`px init <name>`, `px build`...), with uv,
# installing uv first if it's missing:
#   irm https://github.com/byBretema/px/releases/latest/download/install.ps1 | iex
# Options (`-h` lists them), through a script block:
#   & ([scriptblock]::Create((irm https://github.com/byBretema/px/releases/latest/download/install.ps1))) [-t|--tag <version>] [--repo <url>]
# install.sh is the Unix twin: keep both in step.
# In a script block: `return` ends it without closing the session that runs iex.
& {
  $ErrorActionPreference = 'Stop'

  # Set by the release job in the copy it publishes.
  $tag = ''
  $repo = 'https://github.com/byBretema/px.git'

  $usage = @'
px install: [options]
  -t, --tag <ver>    px release: 0.5.0 or v0.5.0 (default: this script's)
  --repo <url>       px repo to install it from (default: the upstream one)
  -h, --help         this help
'@

  for ($i = 0; $i -lt $args.Count; $i++) {
    $arg = "$($args[$i])"
    switch -CaseSensitive ($arg) {
      { $_ -in '-t', '--tag', '--repo' } {
        if ($i + 1 -ge $args.Count) { Write-Host "px: $arg needs a value" -ForegroundColor Red; return }
        $i++
        if ($arg -eq '--repo') { $repo = "$($args[$i])" } else { $tag = "$($args[$i])" }
        break
      }
      { $_ -in '-h', '--help' } { Write-Host $usage; return }
      default { Write-Host "px: unknown argument $arg" -ForegroundColor Red; Write-Host $usage; return }
    }
  }
  if ($tag -match '^[0-9]') { $tag = "v$tag" }
  if (-not $tag) { Write-Host 'px: no release to install: pass -t <version>' -ForegroundColor Red; return }

  foreach ($tool in 'cmake', 'git') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
      Write-Host "px: $tool not found; px needs CMake 3.28+ and git" -ForegroundColor Red
      return
    }
  }

  if (Get-Command uv -ErrorAction SilentlyContinue) {
    $uv = 'uv'
  } else {
    Write-Host 'px: installing uv (https://docs.astral.sh/uv/)'
    Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
    $uv = Join-Path $HOME '.local\bin\uv.exe'
  }

  & $uv tool install --force "git+$repo@$tag"
  if ($LASTEXITCODE) { Write-Host 'px: uv tool install failed' -ForegroundColor Red; return }

  if (Get-Command px -ErrorAction SilentlyContinue) {
    Write-Host 'px: installed. Next: px init <name>'
  } else {
    Write-Host "px: installed, but $(& $uv tool dir --bin) isn't on PATH: run ``$uv tool update-shell`` and open a new shell"
  }
} @args
