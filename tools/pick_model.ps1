# 弹出文件选择框，只把选中的路径输出到 stdout（供 replace.bat 用 for /f 捕获）。
# 用户取消时什么都不输出。
#
# 只接受 VRM / GLB：这两种是自包含的单文件格式，复制一份就能独立运行。
# .gltf 会引用外部的 .bin 和贴图，单独复制过去必然缺资源，所以不在筛选里。

# 正常情况走 Add-Type；极少数受限环境下退回到 LoadWithPartialName
try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop | Out-Null
} catch {
    [void][System.Reflection.Assembly]::LoadWithPartialName('System.Windows.Forms')
}

$dialog = New-Object System.Windows.Forms.OpenFileDialog
$dialog.Title = '选择要替换的木偶模型（VRM / GLB）'
$dialog.Filter = '模型文件 (*.vrm;*.glb)|*.vrm;*.glb|所有文件 (*.*)|*.*'
$dialog.Multiselect = $false
$dialog.CheckFileExists = $true
$dialog.RestoreDirectory = $true

# 让对话框出现在最前面
$top = New-Object System.Windows.Forms.Form
$top.TopMost = $true
$top.WindowState = 'Minimized'
$top.ShowInTaskbar = $false
$top.Show()

$result = $dialog.ShowDialog($top)
$top.Close()

if ($result -eq [System.Windows.Forms.DialogResult]::OK) {
    [Console]::Out.WriteLine($dialog.FileName)
}
