# test_winrm_final.py
import winrm
import logging

# CẤU HÌNH - Giống Terraform của bạn
WINDOWS_HOST = 'localhost'  # hoặc '127.0.0.1'
WINDOWS_USER = 'admin'
WINDOWS_PASSWORD = '<Your_Password>'  # Thay bằng mật khẩu thật

def test_winrm_connection():
    """Test kết nối WinRM với NTLM (giống Terraform)"""
    
    print("=" * 60)
    print("WINRM CONNECTION TEST (NTLM Authentication)")
    print("=" * 60)
    print(f"Host: {WINDOWS_HOST}")
    print(f"User: {WINDOWS_USER}")
    print(f"Protocol: HTTP (port 5985)")
    print(f"Auth: NTLM (Negotiate)")
    print("-" * 60)
    
    try:
        # Tạo session với NTLM (giống Terraform config)
        session = winrm.Session(
            f'http://{WINDOWS_HOST}:5985/wsman',
            auth=(WINDOWS_USER, WINDOWS_PASSWORD),
            transport='ntlm',  # Quan trọng: dùng NTLM
            server_cert_validation='ignore'
        )
        
        # Test 1: Lấy hostname
        print("\n[Test 1] Getting hostname...")
        result = session.run_cmd('hostname')
        
        if result.status_code == 0:
            hostname = result.std_out.decode().strip()
            print(f"✅ Hostname: {hostname}")
        else:
            print(f"❌ Failed: {result.std_err.decode()}")
            return False
        
        # Test 2: Lấy thông tin IP
        print("\n[Test 2] Getting IP configuration...")
        ip_result = session.run_cmd('ipconfig')
        if ip_result.status_code == 0:
            print("✅ IP Configuration:")
            print("-" * 40)
            # Hiển thị các dòng có IPv4
            lines = ip_result.std_out.decode().split('\n')
            for line in lines:
                if 'IPv4' in line or 'IP Address' in line:
                    print(f"  {line.strip()}")
            print("-" * 40)
        else:
            print("❌ Failed to get IP config")
        
        # Test 3: Lấy thông tin hệ điều hành
        print("\n[Test 3] Getting OS information...")
        os_result = session.run_cmd('systeminfo | findstr /B /C:"OS Name" /C:"OS Version"')
        if os_result.status_code == 0:
            print("✅ OS Information:")
            print(os_result.std_out.decode())
        
        print("\n" + "=" * 60)
        print("✅ ALL TESTS PASSED! WinRM connection successful!")
        print("=" * 60)
        return True
        
    except Exception as e:
        print(f"\n❌ Connection failed: {e}")
        print("\nTroubleshooting:")
        print("1. Check WinRM service: Get-Service WinRM")
        print("2. Check user in Remote Management Users:")
        print("   net localgroup 'Remote Management Users'")
        print("3. Check WinRM config:")
        print("   winrm get winrm/config/service/auth")
        return False

def run_powershell_command(command):
    """Chạy một lệnh PowerShell trên Windows host"""
    try:
        session = winrm.Session(
            f'http://{WINDOWS_HOST}:5985/wsman',
            auth=(WINDOWS_USER, WINDOWS_PASSWORD),
            transport='ntlm',
            server_cert_validation='ignore'
        )
        
        # Sử dụng run_ps cho PowerShell
        result = session.run_ps(command)
        
        if result.status_code == 0:
            return result.std_out.decode()
        else:
            return f"Error: {result.std_err.decode()}"
            
    except Exception as e:
        return f"Exception: {e}"

def test_powershell():
    """Test chạy PowerShell command"""
    print("\n" + "=" * 60)
    print("TEST POWERSHELL COMMANDS")
    print("=" * 60)
    
    commands = [
        "Get-Process | Measure-Object | Select-Object -ExpandProperty Count",
        "Get-Service | Where-Object {$_.Status -eq 'Running'} | Measure-Object | Select-Object -ExpandProperty Count",
        "Get-WmiObject -Class Win32_ComputerSystem | Select-Object Manufacturer, Model, TotalPhysicalMemory"
    ]
    
    for cmd in commands:
        print(f"\n> {cmd}")
        result = run_powershell_command(cmd)
        print(f"  {result.strip()}")

if __name__ == "__main__":
    # Test kết nối cơ bản
    if test_winrm_connection():
        # Test PowerShell commands
        test_powershell()