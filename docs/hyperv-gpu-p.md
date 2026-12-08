# Hyper-V GPU-P (Arch guest)

## Guest kernel

`install.zsh` does not manage kernels. `dxgkrnl` tracks `linux-msft-wsl-6.18.y`, so install and boot `linux-lts` before running `install.zsh`:

```sh
sudo pacman -Syu linux-lts linux-lts-headers
```

(Mainline `linux` 7.x may fail to build `dxgkrnl`.)

## 1. Windows host VM config

PowerShell (Admin), VM powered off, Gen 2:

```powershell
$vm = "vm-name"

Set-VMFirmware -VMName $vm -EnableSecureBoot Off
Set-VMMemory -VMName $vm -DynamicMemoryEnabled $false
Set-VMVideo -VMName $vm -HorizontalResolution 1920 -VerticalResolution 1080 -ResolutionType Single
Set-VM -VMName $vm `
  -AutomaticCheckpointsEnabled $false `
  -GuestControlledCacheTypes $true `
  -LowMemoryMappedIoSpace 1GB `
  -HighMemoryMappedIoSpace 32GB

Remove-VMGpuPartitionAdapter -VMName $vm -ErrorAction SilentlyContinue
Get-VMHostPartitionableGpu | ForEach-Object {
  Add-VMGpuPartitionAdapter -VMName $vm -InstancePath $_.Name
}

Start-VM -VMName $vm
```

(Optionally cap partition shares with `Set-VMGpuPartitionAdapter` using the ranges reported by `Get-VMHostPartitionableGpu | Format-List`.)

## 2. Copy host GPU + WSL libs to guest

Requires WSL2 installed on the Windows host (provides `libd3d12*.so`, `libdxcore.so`, and vendor user-mode libs for NVIDIA/AMD/Intel).

```powershell
$user = "chleb"
$ip = "<vm-ip>"

ssh ${user}@${ip} "mkdir -p ~/wsl/drivers ~/wsl/lib"

(Get-CimInstance Win32_VideoController).InstalledDisplayDrivers |
  Select-String 'C:\\Windows\\System32\\DriverStore\\FileRepository\\[^\\]+' |
  ForEach-Object {
    scp -r $_.Matches[0].Value "${user}@${ip}:~/wsl/drivers/"
  }

if (Test-Path "C:\Windows\System32\lxss\lib") { scp -r "C:\Windows\System32\lxss\lib\*" "${user}@${ip}:~/wsl/lib/" }
if (Test-Path "C:\Program Files\WSL\lib")    { scp -r "C:\Program Files\WSL\lib\*" "${user}@${ip}:~/wsl/lib/" }
```

## 3. Guest install & verify

Run `./install.zsh` inside the VM (re-run anytime if you copied `~/wsl` afterward), then reboot.

```sh
ls -l /dev/dxg
MESA_LOADER_DRIVER_OVERRIDE=d3d12 glxinfo -B
```
