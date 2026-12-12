$ErrorActionPreference = 'Stop'
$log = 'C:\neptune-unattended.log'
Start-Transcript -Path $log -Append

try {
    $toolsVolume = Get-Volume | Where-Object {
        $_.DriveLetter -and (Test-Path "$($_.DriveLetter):\Drivers\viogpu3d\w11\amd64\viogpu3d.inf")
    } | Select-Object -First 1

    if (-not $toolsVolume) {
        throw 'UTM guest-tools volume containing viogpu3d was not found.'
    }

    $graphics = Get-Volume -FileSystemLabel NEPTUNE_GPU | Where-Object DriveLetter
    if (@($graphics).Count -ne 1) {
        throw 'Expected one Neptune graphics disc.'
    }
    $source = "$($graphics.DriveLetter):\"
    $driver = "$($toolsVolume.DriveLetter):\Drivers\viogpu3d\w11\amd64\viogpu3d.inf"
    & pnputil.exe /add-driver $driver /install
    # pnputil returns 259 when no device needs an update. Verify the active driver below.
    if ($LASTEXITCODE -notin 0, 259) {
        throw "pnputil failed with exit code $LASTEXITCODE"
    }

    # Register only the x64 ICDs on this adapter. Leave the signed driver
    # package, Windows loaders and any WOW64 registrations intact.
    $adapter = @(Get-PnpDevice -PresentOnly -Class Display | Where-Object {
        $_.InstanceId -like 'PCI\VEN_1AF4&DEV_1050*'
    })
    if ($adapter.Count -ne 1) { throw 'Could not identify the VirtIO display adapter.' }
    $driverKey = (Get-PnpDeviceProperty -InstanceId $adapter[0].InstanceId -KeyName DEVPKEY_Device_Driver).Data
    $key = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\$driverKey"
    if ((Get-ItemPropertyValue -LiteralPath $key -Name InfSection) -ne 'VioGpu3D_Inst') {
        throw 'The VirtIO display adapter is not using viogpu3d.'
    }
    $folder = Join-Path $env:ProgramFiles 'Neptune\Graphics'
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    foreach ($file in 'vulkan_virtio.dll','neptune_gl.dll') {
        Copy-Item -LiteralPath (Join-Path $source $file) -Destination $folder -Force
    }
    $manifest = Join-Path $folder 'virtio_icd.json'
    $icd = @{
        library_arch = '64'
        api_version = '1.4.340'
        library_path = Join-Path $folder 'vulkan_virtio.dll'
    }
    [IO.File]::WriteAllText($manifest, (@{file_format_version = '1.0.1'; ICD = $icd} | ConvertTo-Json))
    New-ItemProperty $key VulkanDriverName -PropertyType String -Value $manifest -Force | Out-Null
    New-ItemProperty $key OpenGLDriverName -PropertyType String -Value (Join-Path $folder 'neptune_gl.dll') -Force | Out-Null
    New-ItemProperty $key OpenGLVersion -PropertyType DWord -Value 1 -Force | Out-Null
    New-ItemProperty $key OpenGLFlags -PropertyType DWord -Value 1 -Force | Out-Null

    powercfg.exe /hibernate off
    Set-Content -Path 'C:\neptune-install-complete.txt' -Value @(
        "Completed: $(Get-Date -Format o)"
        "Driver: $driver"
        "Graphics: $folder"
    )
    Set-Content -Path 'A:\complete.txt' -Value "Completed: $(Get-Date -Format o)"
    Stop-Transcript
    shutdown.exe /s /t 5 /c 'Unattended Windows and viogpu3d installation complete'
} catch {
    Write-Host ($_ | Out-String)
    Set-Content -Path 'A:\failed.txt' -Value $_.Exception.Message -Encoding UTF8
    Stop-Transcript -ErrorAction SilentlyContinue
    shutdown.exe /s /t 5 /c 'Neptune guest setup failed'
    throw
}
