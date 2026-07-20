#!/bin/bash

# Đường dẫn file nguồn và file đích
ENV_FILE="./config/config.env"
YAML_FILE="./config/config.yml"

# Kiểm tra nếu file .env không tồn tại
if [ ! -f "$ENV_FILE" ]; then
    echo "❌ Lỗi: Không tìm thấy file $ENV_FILE"
    exit 1
fi

# Tạo thư mục đích nếu chưa có
mkdir -p "$(dirname "$YAML_FILE")"

# Làm rỗng file YAML trước khi ghi mới
> "$YAML_FILE"

# Sử dụng chính Bash để source file .env nhằm giải mã các biến phụ thuộc (như ${SUBNET_BASE})
# Sử dụng subshell để tránh làm ảnh hưởng đến môi trường hiện tại của terminal
(
    # Nạp file .env
    source "$ENV_FILE"
    
    # Đọc lại từng dòng của file gốc để giữ nguyên thứ tự và các dòng comment
    while IFS= read -r line || [ -n "$line" ]; do
        # Xóa các dòng có chứa "PASSWORD" và "SSH" và "USERNAME" 
        if [[ "$line" =~ PASSWORD|SSH|USERNAME ]]; then
            continue
        fi

        # Nếu là dòng trống hoặc chỉ có khoảng trắng -> Giữ nguyên
        if [[ -z "${line// }" ]]; then
            echo "" >> "$YAML_FILE"
            continue
        fi

        # Nếu là dòng comment (#) -> Giữ nguyên định dạng YAML comment
        if [[ "$line" =~ ^[[:space:]]*# ]]; then
            echo "$line" >> "$YAML_FILE"
            continue
        fi

        # Nếu là dòng chứa biến (KEY=VALUE)
        if [[ "$line" =~ ^([^=]+)=(.*)$ ]]; then
            # Lấy tên biến (bỏ khoảng trắng thừa)
            var_name=$(echo "${BASH_REMATCH[1]}" | xargs)
            
            # Lấy giá trị thực tế của biến đã được Bash giải mã (evaluate)
            var_value="${!var_name}"
            # Thay thế các text nào có chứa "/mnt/d" bằng "D:/"
            var_value="${var_value//\/mnt\/d/D:}"
            # Ghi vào file YAML theo định dạng KEY: "VALUE"
            echo "${var_name}: \"${var_value}\"" >> "$YAML_FILE"
        fi
    done < "$ENV_FILE"
)

# 🆕 XÓA CÁC DÒNG TRẮNG THỪA Ở CUỐI FILE
# Cách 1: Dùng sed - xóa tất cả dòng trống ở cuối file
sed -i -e :a -e '/^\n*$/{$d;N;};/\n$/ba' "$YAML_FILE"

echo "✨ Đã chuyển đổi thành công từ $ENV_FILE sang $YAML_FILE!"