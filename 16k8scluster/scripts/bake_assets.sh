#!/bin/bash
set -e

# 1. Load các biến cấu hình
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ ! -f "${SCRIPT_DIR}/../config/config.env" ]; then
    echo "❌ Lỗi: Không tìm thấy file config/config.env!"
    exit 1
fi
source "${SCRIPT_DIR}/../config/config.env"

PROJECT_ROOT="${SCRIPT_DIR}/.."
ISO_OUT_DIR="${PROJECT_ROOT}/iso-outputs"
CLOUD_INIT_DIR="${PROJECT_ROOT}/cloud-init"

echo "========================================================="
echo "🚀 BẮT ĐẦU GIAI ĐOẠN 1 NÂNG CAO: TỰ ĐỘNG HÓA TOÀN PHẦN"
echo "========================================================="

# 2. Kiểm tra và tự động tạo SSH Key nếu chưa có
echo "🔑 Kiểm tra cấu hình SSH Key..."
if [ ! -f "${SSH_PUB_KEY_PATH}" ]; then
    echo "⚠️  Không tìm thấy SSH Public Key tại ${SSH_PUB_KEY_PATH}."
    echo "🔄 Đang tự động khởi tạo cặp SSH Key mới (RSA 4096)..."
    mkdir -p "$HOME/.ssh"
    ssh-keygen -t rsa -b 4096 -f "$HOME/.ssh/id_rsa" -N ""
    echo "✅ Đã tạo thành công SSH Key."
else
    echo "✅ Tìm thấy SSH Public Key sẵn có."
fi
SSH_KEY_CONTENT=$(cat "${SSH_PUB_KEY_PATH}")

# # 3. Cài đặt các tool bổ trợ trên WSL2
# echo "📦 Kiểm tra và cài đặt công cụ hệ thống (qemu-utils, genisoimage)..."
# sudo apt-get update -y && sudo apt-get install -y qemu-utils genisoimage

# 4. Tự động sinh file cấu hình Cloud-init (User-data / Meta-data)
echo "📝 Tự động quét và tạo file cấu hình Cloud-init theo số lượng node..."
# Dọn dẹp thư mục cũ để tránh cấu hình rác nếu bạn có giảm số lượng node
rm -rf "${CLOUD_INIT_DIR}"/*
rm -rf "${ISO_OUT_DIR}"/*
mkdir -p "${ISO_OUT_DIR}"

# Hàm phụ để ghi nội dung user-data dùng chung nhằm tránh lặp code
generate_user_data() {
    local hostname=$1
    local ip_address=$2
    cat <<EOF > "${CLOUD_INIT_DIR}/${hostname}/user-data"
#cloud-config
users:
  - name: ${VM_USERNAME}
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    lock_passwd: false
    plain_text_passwd: '${VM_PASSWORD}'
    ssh_authorized_keys:
      - ${SSH_KEY_CONTENT}

packages:
  - qemu-guest-agent
  - curl
  - net-tools
  - apt-transport-https
  - ca-certificates

# Ghi cấu hình mạng trực tiếp vào thư mục của Netplan
write_files:
  - path: /etc/netplan/50-cloud-init.yaml
    defer: true
    content: |
      network:
        version: 2
        ethernets:
          eth0:
            dhcp4: false
            addresses:
              - ${ip_address}/${NETMASK}
            routes:
              - to: default
                via: ${GATEWAY_IP}
            nameservers:
              addresses: [${DNS_SERVERS}]

runcmd:
  - systemctl enable --now qemu-guest-agent
  - netplan apply
EOF
}

# HÀM TẠO ANSIBLE INVENTORY (gọi 1 lần sau các vòng lặp sinh cloud-init)
generate_ansible_inventory() {
    local inventory_file="${PROJECT_ROOT}/ansible/k3scluster.ini"
    
    # Tạo thư mục ansible
    mkdir -p "$(dirname "${inventory_file}")"
    
    # Ghi section master
    echo "[k3s_master]" > "${inventory_file}"
    for ((i=1; i<=MASTER_COUNT; i++)); do
        local node_name="${MASTER_PREFIX}${i}"
        local node_ip="${SUBNET_BASE}.$((MASTER_START_IP + i - 1))"
        echo "${node_name} ansible_host=${node_ip} ansible_user=${VM_USERNAME}" >> "${inventory_file}"
    done
    
    # Ghi section worker
    echo "" >> "${inventory_file}"
    echo "[k3s_workers]" >> "${inventory_file}"
    for ((i=1; i<=WORKER_COUNT; i++)); do
        local node_name="${WORKER_PREFIX}${i}"
        local node_ip="${SUBNET_BASE}.$((WORKER_START_IP + i - 1))"
        echo "${node_name} ansible_host=${node_ip} ansible_user=${VM_USERNAME}" >> "${inventory_file}"
    done
    
    # Ghi children và vars
    echo "" >> "${inventory_file}"
    echo "[k3s_cluster:children]" >> "${inventory_file}"
    echo "k3s_master" >> "${inventory_file}"
    echo "k3s_workers" >> "${inventory_file}"
    
    echo "" >> "${inventory_file}"
    echo "[k3s_cluster:vars]" >> "${inventory_file}"
    echo "ansible_ssh_private_key_file=${SSH_PRIVATE_KEY_PATH:-~/.ssh/id_rsa}" >> "${inventory_file}"
    echo "ansible_ssh_common_args='-o StrictHostKeyChecking=no'" >> "${inventory_file}"
    
    echo "   ✅ Đã tạo ansible inventory: ${inventory_file}"
}

# --- SINH CẤU HÌNH CLOUD-INIT CHO CÁC NODE MASTER ---
for ((i=1; i<=MASTER_COUNT; i++)); do
    NODE_NAME="${MASTER_PREFIX}${i}"
    NODE_IP="${SUBNET_BASE}.$((MASTER_START_IP + i - 1))"
    echo "   -> Tạo cấu hình động cho Master: ${NODE_NAME} (${NODE_IP})"
    
    mkdir -p "${CLOUD_INIT_DIR}/${NODE_NAME}"
    echo "instance-id: ${NODE_NAME}" > "${CLOUD_INIT_DIR}/${NODE_NAME}/meta-data"
    echo "local-hostname: ${NODE_NAME}" >> "${CLOUD_INIT_DIR}/${NODE_NAME}/meta-data"
    
    generate_user_data "${NODE_NAME}" "${NODE_IP}"
done

# --- SINH CẤU HÌNH CLOUD-INIT CHO CÁC NODE WORKER ---
for ((i=1; i<=WORKER_COUNT; i++)); do
    NODE_NAME="${WORKER_PREFIX}${i}"
    NODE_IP="${SUBNET_BASE}.$((WORKER_START_IP + i - 1))"
    echo "   -> Tạo cấu hình động cho Worker: ${NODE_NAME} (${NODE_IP})"
    
    mkdir -p "${CLOUD_INIT_DIR}/${NODE_NAME}"
    echo "instance-id: ${NODE_NAME}" > "${CLOUD_INIT_DIR}/${NODE_NAME}/meta-data"
    echo "local-hostname: ${NODE_NAME}" >> "${CLOUD_INIT_DIR}/${NODE_NAME}/meta-data"
    
    generate_user_data "${NODE_NAME}" "${NODE_IP}"
done

# 🆕 GỌI HÀM TẠO INVENTORY SAU KHI ĐÃ CÓ TẤT CẢ THÔNG TIN NODE
echo "📝 Tạo Ansible inventory file..."
generate_ansible_inventory

# 5. Tải và convert Ubuntu Cloud Image sang VHDX trực tiếp vào ổ Windows
echo "📁 Khởi tạo các thư mục lưu trữ trên Windows Host..."
mkdir -p "${WIN_IMAGE_DIR}" "${WIN_VM_DIR}" "${WIN_VM_DISK_DIR}"

RAW_IMG_PATH="${WIN_IMAGE_DIR}/ubuntu-${UBUNTU_VERSION}-server-cloudimg-amd64.img"

if [ ! -f "${RAW_IMG_PATH}" ]; then
    echo "📥 [5/6] Đang tải bản gốc Ubuntu Cloud Image từ trang chủ..."
    wget -O "${RAW_IMG_PATH}" "${IMAGE_URL}"
else
    echo "✅ Đã tìm thấy bản cache Cloud Image. Bỏ qua bước tải."
fi
# Nếu tìm thấy file đĩa cứng .vhdx đã có thì không convert lại nữa, tránh mất thời gian
if [ ! -f "${WIN_IMAGE_DIR}/${BASE_IMAGE_NAME}" ]; then
  echo "🔄 [6/6] Convert đĩa cứng sang VHDX gửi sang Windows..."
  qemu-img convert -f qcow2 -O vhdx "${RAW_IMG_PATH}" "${WIN_IMAGE_DIR}/${BASE_IMAGE_NAME}"
  echo "   ✅ Đã đẩy thành công đĩa gốc: ${WIN_IMAGE_DIR}/${BASE_IMAGE_NAME}"
else
  echo "✅ Đã tìm thấy đĩa cứng VHDX sẵn có. Bỏ qua bước convert."
fi

# 6. Đóng gói ISO tự động cho tất cả các thư mục vừa được sinh ra
for NODE_DIR in "${CLOUD_INIT_DIR}"/*; do
    NODE=$(basename "${NODE_DIR}")
    
    genisoimage -output "${ISO_OUT_DIR}/${NODE}-seed.iso" \
                -volid cidata \
                -joliet -rock \
                "${CLOUD_INIT_DIR}/${NODE}/user-data" \
                "${CLOUD_INIT_DIR}/${NODE}/meta-data" 2>/dev/null
                
    cp "${ISO_OUT_DIR}/${NODE}-seed.iso" "${WIN_IMAGE_DIR}/"
    echo "✅ Đã đóng gói và lưu file iso cloud init thành công: ${WIN_IMAGE_DIR}/${NODE}-seed.iso"
done

# 7. Chuyển đổi file config.env sang định dạng Ansible vars sử dụng cho giai đoạn 2
# Sửa nội dung bên trong config.env từ dạng KEY=VALUE sang định dạng YAML (KEY: "VALUE")
# Lưu lại vào file config/config.yml để Ansible đọc trực tiếp
bash ./scripts/convertenvyml.sh

echo "========================================================="
echo "🎉 HOÀN THÀNH GIAI ĐOẠN 1: TÀI NGUYÊN SẴN SÀNG ĐỂ PROVISION!"
echo "========================================================="