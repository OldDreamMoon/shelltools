#!/bin/bash

# ==============================================================================
# Full-featured script to manage a gost HTTP proxy on Debian 12.
#
# Features:
# - Install: Installs and configures the gost service.
# - Uninstall: Provides a clean uninstallation method.
# - Check: Checks if gost is already installed and provides interactive options.
# - Uses a fixed, reliable URL for the gost binary.
# - Generates random credentials.
# - Sets up and manages a systemd service.
# - Outputs a standard, ready-to-use proxy string.
# ==============================================================================

# --- Configuration ---
PORT="25099"
GOST_URL="https://github.com/go-gost/gost/releases/download/v3.2.6/gost_3.2.6_linux_amd64.tar.gz"
GOST_SERVICE_FILE="/etc/systemd/system/gost.service"
GOST_BINARY_PATH="/usr/local/bin/gost"

# --- Script Functions ---

# Function to print colored messages
print_msg() {
    local color=$1
    local message=$2
    case "$color" in
        "green") echo -e "\e[32m${message}\e[0m" ;;
        "red") echo -e "\e[31m${message}\e[0m" ;;
        "yellow") echo -e "\e[33m${message}\e[0m" ;;
        "blue") echo -e "\e[34m${message}\e[0m" ;;
        *) echo "${message}" ;;
    esac
}

# Function to check if running as root
check_root() {
    if [ "$(id -u)" -ne 0 ]; then
        print_msg "red" "错误：此脚本必须以 root 用户身份运行。"
        exit 1
    fi
}

# Function to generate a random string
generate_random_string() {
    tr -dc 'a-zA-Z' < /dev/urandom | fold -w 8 | head -n 1
}

# Function to perform a clean uninstallation
uninstall_gost() {
    print_msg "yellow" "正在卸载 gost..."
    
    # Stop and disable the service if it exists
    if systemctl list-unit-files | grep -q 'gost.service'; then
        print_msg "blue" "正在停止并禁用 gost 服务..."
        systemctl stop gost
        systemctl disable gost
    fi
    
    # Remove the service file
    if [ -f "$GOST_SERVICE_FILE" ]; then
        print_msg "blue" "正在删除 systemd 服务文件..."
        rm -f "$GOST_SERVICE_FILE"
        systemctl daemon-reload
    fi
    
    # Remove the binary
    if [ -f "$GOST_BINARY_PATH" ]; then
        print_msg "blue" "正在删除 gost 可执行文件..."
        rm -f "$GOST_BINARY_PATH"
    fi
    
    print_msg "green" "gost 已成功卸载。"
}

# Function to perform the installation
install_gost() {
    print_msg "blue" "开始安装和配置 gost..."

    # 1. Install dependencies
    print_msg "yellow" "正在安装依赖 (wget, tar, curl)..."
    apt-get update > /dev/null
    apt-get install -y wget tar curl > /dev/null
    if [ $? -ne 0 ]; then
        print_msg "red" "依赖安装失败。"
        exit 1
    fi

    # 2. Download and install gost
    print_msg "yellow" "正在下载并安装 gost..."
    TMP_DIR=$(mktemp -d)
    wget -q -O "${TMP_DIR}/gost.tar.gz" "${GOST_URL}"
    if [ $? -ne 0 ]; then
        print_msg "red" "gost 下载失败。请检查 URL 或网络。"
        rm -rf "${TMP_DIR}"
        exit 1
    fi
    
    tar -xzf "${TMP_DIR}/gost.tar.gz" -C "${TMP_DIR}"
    GOST_EXEC=$(find "${TMP_DIR}" -type f -name "gost")
    if [ -z "$GOST_EXEC" ]; then
        print_msg "red" "在存档中未找到 gost 可执行文件。"
        rm -rf "${TMP_DIR}"
        exit 1
    fi
    mv "${GOST_EXEC}" "$GOST_BINARY_PATH"
    chmod +x "$GOST_BINARY_PATH"
    rm -rf "${TMP_DIR}"
    print_msg "green" "gost 安装成功！版本：$($GOST_BINARY_PATH -V)"

    # 3. Generate credentials and create service
    USERNAME=$(generate_random_string)
    PASSWORD=$(generate_random_string)
    
    print_msg "yellow" "正在创建 systemd 服务..."
    cat > "$GOST_SERVICE_FILE" << EOF
[Unit]
Description=gost HTTP Proxy Service
After=network.target
Wants=network.target

[Service]
Type=simple
ExecStart=${GOST_BINARY_PATH} -L "http://${USERNAME}:${PASSWORD}@:${PORT}"
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF

    # 4. Start and enable service
    print_msg "yellow" "正在启动并设置开机自启..."
    systemctl daemon-reload
    systemctl enable gost.service > /dev/null 2>&1
    systemctl restart gost.service

    if ! systemctl is-active --quiet gost.service; then
        print_msg "red" "gost 服务启动失败。请运行 'journalctl -u gost' 查看日志。"
        exit 1
    fi

    # 5. Display final configuration
    SERVER_IP=$(curl -s -4 ip.sb || wget -qO- -4 ip.sb)
    if [ -z "$SERVER_IP" ]; then
        SERVER_IP="<你的服务器IP>"
    fi

    PROXY_STRING="http://${USERNAME}:${PASSWORD}@${SERVER_IP}:${PORT}"
    
    echo
    print_msg "green" "=================================================="
    print_msg "green" "         HTTP 代理配置完成！"
    print_msg "green" "=================================================="
    echo
    print_msg "blue" "详细信息如下："
    echo "  服务器 (Server IP):   ${SERVER_IP}"
    echo "  端口 (Port):          ${PORT}"
    echo "  用户名 (Username):    ${USERNAME}"
    echo "  密码 (Password):      ${PASSWORD}"
    echo
    print_msg "yellow" "=================================================="
    print_msg "yellow" "      复制下面的标准 HTTP 代理链接"
    print_msg "yellow" "=================================================="
    echo
    echo "  ${PROXY_STRING}"
    echo
    print_msg "yellow" "=================================================="
    echo
}

# --- Main Execution ---

check_root

# Handle command-line arguments
if [ "$1" == "uninstall" ]; then
    uninstall_gost
    exit 0
fi

# Check if gost is already installed
if command -v gost &> /dev/null; then
    print_msg "yellow" "检测到 gost 已经安装。"
    echo "您想做什么？"
    echo "  1) 重新安装 (Reinstall)"
    echo "  2) 卸载 (Uninstall)"
    echo "  3) 退出 (Exit)"
    read -p "请输入选项 [1-3]: " choice

    case $choice in
        1)
            print_msg "blue" "将执行重新安装..."
            uninstall_gost
            install_gost
            ;;
        2)
            uninstall_gost
            ;;
        3)
            print_msg "blue" "操作已取消。"
            exit 0
            ;;
        *)
            print_msg "red" "无效选项，退出。"
            exit 1
            ;;
    esac
else
    # If not installed, proceed with installation
    install_gost
fi

exit 0
