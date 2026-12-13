param(
    [string]$RustDir = "$PSScriptRoot\..\android\native\rust",
    [string]$JniLibsDir = "$PSScriptRoot\..\android\app\src\main\jniLibs",
    [switch]$Arm64Only
)

$ErrorActionPreference = "Stop"
$env:Path = "$env:USERPROFILE\.cargo\bin;" + $env:Path

$ndkBin = "$env:LOCALAPPDATA\Android\Sdk\ndk\28.2.13676358\toolchains\llvm\prebuilt\windows-x86_64\bin"
if (-not (Test-Path $ndkBin)) {
    throw "Android NDK 28.2.13676358 not found at $ndkBin"
}

$env:CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER = "$ndkBin\aarch64-linux-android24-clang.cmd"
$env:CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER = "$ndkBin\armv7a-linux-androideabi24-clang.cmd"
$env:CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER = "$ndkBin\x86_64-linux-android24-clang.cmd"

$targets = @(
    @{ Target = "aarch64-linux-android"; Abi = "arm64-v8a" }
)

if (-not $Arm64Only) {
    $targets += @(
        @{ Target = "armv7-linux-androideabi"; Abi = "armeabi-v7a" },
        @{ Target = "x86_64-linux-android"; Abi = "x86_64" }
    )
}

Push-Location $RustDir
try {
    foreach ($t in $targets) {
        Write-Host "Building Rust library for $($t.Target) ($($t.Abi))..."
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        & cargo build --release --target $t.Target 2>&1 | ForEach-Object { Write-Host $_ }
        $rc = $LASTEXITCODE
        $ErrorActionPreference = $prevPref
        if ($rc -ne 0) {
            throw "Cargo build failed for $($t.Target)"
        }
        $outDir = Join-Path $JniLibsDir $t.Abi
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
        $srcSo = Join-Path $RustDir "target\$($t.Target)\release\libai_sub_rust.so"
        $dstSo = Join-Path $outDir "libai_sub_rust.so"
        Copy-Item $srcSo $dstSo -Force
        $size = (Get-Item $dstSo).Length
        Write-Host "  -> $dstSo ($size bytes)"
    }
} finally {
    Pop-Location
}
